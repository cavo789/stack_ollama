#!/usr/bin/env bash
# Benchmarks one or more Ollama models on THIS machine: VRAM fit, GPU/CPU split,
# generation and prefill speed, plus the answers to the frozen prompts in
# benchmarks/prompts/ so grade.sh can score them.
#
# Reproducible protocol: fixed prompts, fixed seeds, each model alone on the
# GPU, warm-up outside the numbers. The ANSWERS are not bit-identical run to
# run (measured: same model, seed and Ollama version gave 6/13 then 13/13 on
# 04-code — GPU float order and prefix-cache state shift sampling), which is
# why the hardest prompt is scored over three seeds.
#
# Usage:
#   .claude/scripts/bench.sh [--tier fast|quality] [--think on|off|LEVEL] [--ctx N] [--only GLOB] MODEL...
#
#   --tier   Send that tier's SYSTEM prompt (read from modelfiles/<tier>.Modelfile).
#            Use it for raw registry candidates so they're judged under the same
#            instructions as the tier they'd replace. Omit it for the built tiers
#            (code-fast, code-quality): they already carry their own SYSTEM.
#   --think  Force thinking on/off, or a level (low|medium|high|xhigh|max) for
#            models that have them. Omitted = the model's default. Only pass it
#            to models that support thinking, Ollama rejects it otherwise.
#   --ctx    num_ctx to load with (default 16384, same as the tier Modelfiles).
#   --only   Run only the prompts whose id matches this glob (e.g. "07-*"), and
#            merge into the existing run folder. For a prompt added mid-review.
#
# Each model is benchmarked ALONE: everything else is unloaded first, so the
# numbers show the model's own fit, not contention with task-tiny/embedder.
# Results land in benchmarks/runs/<date>_ollama-<version>/<model>/ (git-ignored).

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
PROMPTS_DIR="${REPO_DIR}/benchmarks/prompts"
RUNS_DIR="${REPO_DIR}/benchmarks/runs"
OLLAMA_HOST="${OLLAMA_HOST:-http://host.docker.internal:11434}"

tier=""
think=""
ctx=16384
only="*"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --tier) tier="$2"; shift 2 ;;
        --think) think="$2"; shift 2 ;;
        --ctx) ctx="$2"; shift 2 ;;
        --only) only="$2"; shift 2 ;;
        -h | --help) sed -n '2,29p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) printf "❌ Unknown option: %s\n" "$1" >&2; exit 2 ;;
        *) break ;;
    esac
done

if [[ $# -eq 0 ]]; then
    printf "❌ No model given. See: %s --help\n" "$0" >&2
    exit 2
fi

system_prompt=""
if [[ -n "${tier}" ]]; then
    modelfile="${REPO_DIR}/modelfiles/${tier}.Modelfile"
    [[ -f "${modelfile}" ]] || { printf "❌ No such tier: %s\n" "${modelfile}" >&2; exit 2; }
    # Text between SYSTEM """ and the closing """ (single- or multi-line).
    system_prompt=$(awk '
        /^SYSTEM """/ { on = 1; sub(/^SYSTEM """/, "") }
        on && /"""/   { sub(/""".*/, ""); print; exit }
        on            { print }
    ' "${modelfile}")
fi

api() {
    local path="$1" body="$2"
    curl -sS --fail-with-body --max-time 1800 "${OLLAMA_HOST}${path}" -d "${body}"
}

unload_all() {
    local name
    for name in $(curl -sS "${OLLAMA_HOST}/api/ps" | jq -r '.models[].name'); do
        api /api/generate "$(jq -nc --arg m "${name}" '{model: $m, keep_alive: 0}')" >/dev/null
    done

    # Unloading is asynchronous: wait until VRAM is actually released.
    for _ in $(seq 1 60); do
        [[ $(curl -sS "${OLLAMA_HOST}/api/ps" | jq '.models | length') -eq 0 ]] && return 0
        sleep 1
    done
    printf "⚠️  Models still loaded after 60 s, numbers may be skewed.\n" >&2
}

# First fenced code block of a markdown answer (```bash, ```sh, or bare ```).
extract_code() {
    awk '
        /^[ \t]*```/ && !on { on = 1; next }
        /^[ \t]*```/ && on  { exit }
        on                  { print }
    ' "$1"
}

# Seeds for the 04-code prompt (see the loop below for why it gets several).
CODE_SEEDS=(42 43 44)

# {think: …} fragment for a request body, from --think.
think_json() {
    case "${think}" in
        on) echo '{"think": true}' ;;
        off) echo '{"think": false}' ;;
        low | medium | high | xhigh | max) printf '{"think": "%s"}\n' "${think}" ;;
        *) echo '{}' ;;
    esac
}

# ask PROMPT_FILE ID SEED — one /api/chat call; saves ID.md, ID.thinking.md, ID.json.
ask() {
    local prompt_file="$1" id="$2" seed="$3" body resp

    body=$(jq -nc \
        --arg m "${model}" \
        --arg sys "${system_prompt}" \
        --rawfile user "${prompt_file}" \
        --argjson ctx "${ctx}" \
        --argjson seed "${seed}" \
        --argjson think "$(think_json)" '
        {
            model: $m,
            stream: false,
            keep_alive: "30m",
            options: {num_ctx: $ctx, seed: $seed},
            messages: ((if $sys != "" then [{role: "system", content: $sys}] else [] end)
                       + [{role: "user", content: $user}])
        } + $think
    ')

    if ! resp=$(api /api/chat "${body}"); then
        printf "   %-18s ❌ %s\n" "${id}" "${resp}"
        return 1
    fi

    jq -r '.message.content' <<<"${resp}" >"${out}/${id}.md"
    jq -r '.message.thinking // empty' <<<"${resp}" >"${out}/${id}.thinking.md"
    # Server-side total_duration: exact, unlike whole-second wall clock arithmetic.
    jq -c '{
        prompt_tokens: .prompt_eval_count,
        prompt_s: (.prompt_eval_duration / 1e9),
        gen_tokens: .eval_count,
        gen_s: (.eval_duration / 1e9),
        wall_s: (.total_duration / 1e9 * 10 | round / 10)
    }' <<<"${resp}" >"${out}/${id}.json"
}

# report ID EXTRA — one progress line from ID.json.
report() {
    jq -r --arg id "$1" --arg extra "$2" \
        '"   \($id | . + (" " * ([18 - length, 1] | max))) \(.gen_tokens) tok in \(.wall_s)s — \(.gen_tokens / .gen_s | floor) tok/s gen, \(.prompt_tokens / .prompt_s | floor) tok/s prefill\($extra)"' \
        "${out}/$1.json"
}

run_date=$(date +%F)
# A non-default context gets its own folder: it is a different configuration.
ctx_suffix=""
[[ "${ctx}" -ne 16384 ]] && ctx_suffix="__ctx${ctx}"
ollama_version=$(curl -sS "${OLLAMA_HOST}/api/version" | jq -r .version)

for model in "$@"; do
    if ! curl -sS "${OLLAMA_HOST}/api/tags" | jq -e --arg m "${model}" \
        '.models[] | select(.name == $m or .name == ($m + ":latest"))' >/dev/null; then
        printf "❌ %s is not installed. Pull it first: docker exec ollama ollama pull %s\n" "${model}" "${model}" >&2
        continue
    fi

    out="${RUNS_DIR}/${run_date}_ollama-${ollama_version}/${model//[:\/]/_}${tier:+__${tier}}${think:+__think-${think}}${ctx_suffix}"
    mkdir -p "${out}"
    printf "\n🔬 \033[1;32m%s\033[0m  (ctx %s%s%s)\n" "${model}" "${ctx}" "${tier:+, tier ${tier}}" "${think:+, think ${think}}"

    unload_all

    options=$(jq -nc --argjson ctx "${ctx}" '{num_ctx: $ctx, seed: 42}')

    # Empty prompt = load only. keep_alive long enough to cover every prompt below.
    # Timed by the wall clock: a load-only call reports no load_duration.
    load_start=$(date +%s)
    api /api/generate "$(jq -nc --arg m "${model}" --argjson o "${options}" \
        '{model: $m, prompt: "", keep_alive: "30m", options: $o}')" >/dev/null
    # Since Ollama 0.40 the load-only call can return before the runner has
    # registered in /api/ps (empty size, VRAM still idle): wait for it, so the
    # split below is measured on the loaded model, not on nothing.
    ps=""
    for _ in $(seq 1 300); do
        ps=$(curl -sS "${OLLAMA_HOST}/api/ps" | jq -c --arg m "${model}" \
            '.models[] | select((.name == $m or .name == ($m + ":latest")) and .size > 0)')
        [[ -n "${ps}" ]] && break
        sleep 1
    done
    load_s=$(($(date +%s) - load_start))
    [[ -n "${ps}" ]] || {
        echo "   ❌ ${model} never appeared in /api/ps — load failed?" >&2
        return 1
    }
    size_gb=$(jq -r '.size / 1073741824 * 10 | round / 10' <<<"${ps}")
    gpu_pct=$(jq -r 'if .size > 0 then (.size_vram * 100 / .size | floor) else 0 end' <<<"${ps}")
    vram_mib=$(docker exec ollama nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | tr -d ' ')
    printf "   loaded in %ss — %s GB, %s%% GPU, VRAM used %s MiB\n" "${load_s}" "${size_gb}" "${gpu_pct}" "${vram_mib}"

    # The first real request after a load pays one-off setup (measured: 22 s and
    # 10 tok/s prefill on a 27-token answer). Burn it here, outside the numbers.
    api /api/generate "$(jq -nc --arg m "${model}" --argjson o "${options}" --argjson think "$(think_json)" \
        '{model: $m, prompt: "Say OK.", stream: false, keep_alive: "30m", options: ($o + {num_predict: 8})} + $think')" \
        >/dev/null || true

    for prompt_file in "${PROMPTS_DIR}"/[0-9][0-9]-*.md; do
        id=$(basename "${prompt_file}" .md)
        # shellcheck disable=SC2053 # glob match on purpose
        [[ "${id}" == ${only} ]] || continue

        if [[ "${id}" != "04-code" ]]; then
            ask "${prompt_file}" "${id}" 42 && report "${id}" ""
            continue
        fi

        # One sample of a hard task is too noisy to rank models on (same model,
        # same seed: 12/13 on one Ollama version, 6/13 on the next). Score the
        # code prompt over CODE_SEEDS and sum the passes.
        passed=0
        total=0
        for seed in "${CODE_SEEDS[@]}"; do
            sid="${id}"
            [[ "${seed}" -ne 42 ]] && sid="${id}.seed${seed}"
            ask "${prompt_file}" "${sid}" "${seed}" || continue
            extract_code "${out}/${sid}.md" >"${out}/${sid}.sh"
            score=$("${PROMPTS_DIR}/04-code.test.sh" "${out}/${sid}.sh")
            passed=$((passed + ${score%/*}))
            total=$((total + ${score#*/}))
            report "${sid}" "  tests ${score}"
        done
        echo "${passed}/${total}" >"${out}/04-code.score"
    done

    # Re-read the split AFTER the long-context prompt: a model that grew past
    # VRAM mid-run would show it here, not at load time.
    gpu_pct_end=$(curl -sS "${OLLAMA_HOST}/api/ps" | jq -r --arg m "${model}" \
        '.models[] | select(.name == $m or .name == ($m + ":latest")) | (.size_vram * 100 / .size | floor)')

    jq -s \
        --arg model "${model}" --arg tier "${tier}" --arg think "${think}" \
        --arg ollama "${ollama_version}" --arg date "${run_date}" \
        --argjson ctx "${ctx}" --argjson load_s "${load_s}" --argjson size_gb "${size_gb}" \
        --argjson gpu_pct "${gpu_pct}" --argjson gpu_pct_end "${gpu_pct_end:-0}" \
        --argjson vram_mib "${vram_mib}" \
        --arg code "$(cat "${out}/04-code.score" 2>/dev/null || echo n/a)" '
        {
            date: $date, ollama: $ollama, model: $model, tier: $tier, think: $think,
            ctx: $ctx, load_s: $load_s, size_gb: $size_gb,
            gpu_pct: $gpu_pct, gpu_pct_end: $gpu_pct_end, vram_mib: $vram_mib,
            gen_tps: ((map(.gen_tokens) | add) / (map(.gen_s) | add) * 10 | round / 10),
            # Prefill speed of the longest prompt: short ones are dominated by overhead.
            prefill_tps: (max_by(.prompt_tokens) | .prompt_tokens / .prompt_s | floor),
            gen_tokens_total: (map(.gen_tokens) | add),
            wall_s_total: (map(.wall_s) | add | round),
            code_tests: $code
        }' "${out}"/[0-9][0-9]-*.json >"${out}/summary.json"

    jq -r '"   ⇒ \(.gen_tps) tok/s gen, \(.prefill_tps) tok/s prefill, \(.gen_tokens_total) tokens / \(.wall_s_total)s total, code \(.code_tests), GPU \(.gpu_pct)%→\(.gpu_pct_end)%"' "${out}/summary.json"
done

unload_all

printf "\n📁 Answers and summaries: %s\n" "${RUNS_DIR}/${run_date}_ollama-${ollama_version}/"
printf "   Next: %s/grade.sh %s\n" "${SCRIPT_DIR}" "${RUNS_DIR}/${run_date}_ollama-${ollama_version}"
