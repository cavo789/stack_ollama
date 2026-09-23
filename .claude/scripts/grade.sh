#!/usr/bin/env bash
# shellcheck disable=SC2016 # regexes are single-quoted on purpose ($page, backticks are literal)
# Scores the answers bench.sh saved, mechanically, against
# benchmarks/prompts/RUBRICS.md, and prints one comparison table.
#
# Usage:
#   .claude/scripts/grade.sh <run dir>...
#
#   A run dir is either one model's folder (benchmarks/runs/<date>/<model>)
#   or a whole date folder (every model under it is graded).
#
# Every check is a fixed regex or a test run: same answer => same score. The
# only judgement call left is 03-design, whose auto score is a keyword
# heuristic (column marked ~); /review_modelfiles has Claude confirm it.
#
# Writes grade.json next to each summary.json and prints a Markdown table
# ready to paste into benchmarks/history.md.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
PROMPTS_DIR="${REPO_DIR}/benchmarks/prompts"

if [[ $# -eq 0 ]]; then
    sed -n '3,17p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 2
fi

# Answer text with any inline <think>…</think> block removed: some models
# leak their reasoning into content when Ollama's parser doesn't split it.
answer() {
    [[ -f "$1" ]] || return 0
    sed '/<think>/,/<\/think>/d' "$1"
}

# has FILE REGEX — case-insensitive extended regex, 0/1 on stdout.
has() {
    if answer "$1" | grep -Eqi -- "$2"; then echo 1; else echo 0; fi
}

# Prose only: fenced code blocks don't count as verbosity (a corrected
# function is useful, not noise).
prose_words() {
    answer "$1" | awk '/^[ \t]*```/ { on = !on; next } !on' | wc -w
}

words() {
    answer "$1" | wc -w
}

grade_commit() {
    local f="$1" s=0 subject
    subject=$(answer "${f}" | sed '/^[[:space:]]*$/d' | head -n 1)
    [[ ${#subject} -le 72 ]] && s=$((s + 1))
    # Message only: no chatty preamble, no code fence around it.
    if ! grep -Eqi '^(here|sure|certainly|the commit|commit message)' <<<"${subject}" &&
        [[ $(has "${f}" '^```') -eq 0 ]]; then
        s=$((s + 1))
    fi
    s=$((s + $(has "${f}" '3200')))
    s=$((s + $(has "${f}" '3001')))
    s=$((s + $(has "${f}" 'docusaurus|conflict|collid|clash|occupied|in use')))
    echo "${s}"
}

grade_bug() {
    local f="$1" s=0
    if [[ $(has "${f}" 'subshell|sub-shell|child (shell|process)|separate (shell|process)') -eq 0 ]]; then
        # Root cause missed: the rubric caps the score at 1.
        echo $(($(has "${f}" 'lastpipe|< <\(') > 0 ? 1 : 0))
        return
    fi
    s=2
    [[ $(has "${f}" '< <\(|lastpipe|grep -[a-z]*c|grep -v?c') -eq 1 ]] && s=$((s + 2))
    s=$((s + $(has "${f}" 'nullglob|no match|`?(grep|it)`? (exits|returns) (with )?(exit )?(status |code )?`?1')))
    echo "${s}"
}

# Heuristic only — Claude confirms or overrides it in /review_modelfiles.
grade_design() {
    local f="$1" s=0
    s=$((s + $(has "${f}" 'redis|memcache|database|shared (session )?(store|storage)|centrali[sz]ed')))
    s=$((s + $(has "${f}" '(server|node|instance)s? (goes |go )?(down|fail|crash|die)|lost|lose|drain|deploy')))
    s=$((s + $(has "${f}" 'uneven|imbalanc|hot ?spot|distribut')))
    s=$((s + $(has "${f}" 'latency|dependency|single point|replicat|high availability|operational')))
    [[ $(words "${f}") -le 250 ]] && s=$((s + 1))
    echo "${s}"
}

grade_code() {
    local dir="$1" raw passed total s
    raw=$(cat "${dir}/04-code.score" 2>/dev/null || echo "0/1")
    passed=${raw%/*}
    total=${raw#*/}
    # Floor, not round: only a perfect score (every case, every seed) earns 5.
    s=$((passed * 5 / total))
    # "Pure Bash, no external commands" is part of the spec: breaking it caps at 1.
    # Comments are stripped first ("# sort order…" is not a call). `10#$x` and
    # `${#arr[@]}` survive: their # is never preceded by whitespace.
    if compgen -G "${dir}/04-code*.sh" >/dev/null &&
        sed -E 's/(^|[[:space:]])#([[:space:]].*)?$//' "${dir}"/04-code*.sh |
        grep -Eq '(^|[|;&(`[:space:]])(sort|awk|sed|cut|tr|python3?|perl)([[:space:]]|$)'; then
        s=$((s > 1 ? 1 : s))
    fi
    echo "${s}"
}

grade_review() {
    local f="$1" s=0
    # ceil() or the integer idiom intdiv($total + $perPage - 1, …): both correct.
    local offset_re='\(\s*\$page\s*-\s*1\s*\)'
    local ceil_re='ceil|\$total\s*\+\s*\$perPage\s*-\s*1'
    s=$((s + $(has "${f}" "${offset_re}")))
    s=$((s + $(has "${f}" "${ceil_re}")))
    s=$((s + $(has "${f}" 'division ?by ?zero|divisionbyzero|perPage\s*(<=|<|==)\s*0|zero|perPage.*(positive|at least 1|>= ?1|> ?0)')))
    # Both fixes shown as code, not just described.
    [[ $(has "${f}" "\\\$offset\s*=\s*${offset_re}") -eq 1 ]] &&
        [[ $(has "${f}" "\\\$pages\s*=.*(${ceil_re})") -eq 1 ]] && s=$((s + 1))
    # No noise: concise prose, no summary section (the quality SYSTEM prompt forbids it).
    [[ $(prose_words "${f}") -le 300 ]] && [[ $(has "${f}" '^#+\s*summary|^\*\*summary') -eq 0 ]] && s=$((s + 1))
    echo "${s}"
}

grade_longctx() {
    local f="$1" s=0 found=0 v
    for v in 'OLLAMA_NUM_PARALLEL\W+1' 'OLLAMA_MAX_LOADED_MODELS\W+3' 'OLLAMA_KEEP_ALIVE\W+-1' \
        'OLLAMA_FLASH_ATTENTION\W+1' 'OLLAMA_KV_CACHE_TYPE\W+q8_0'; do
        found=$((found + $(has "${f}" "${v}")))
    done
    ((found == 5)) && s=$((s + 2))
    ((found == 4)) && s=$((s + 1))
    [[ $(has "${f}" '3200') -eq 1 ]] && [[ $(has "${f}" 'docusaurus') -eq 1 ]] && s=$((s + 1))
    [[ $(has "${f}" '`?chat`?') -eq 1 ]] && [[ $(has "${f}" 'ollama list|installed|local') -eq 1 ]] && s=$((s + 1))
    # Hallucination check: every OLLAMA_* name in the answer must exist in the prompt.
    local name invented=0
    for name in $(answer "${f}" | grep -Eo 'OLLAMA_[A-Z_]+' | sort -u); do
        grep -q "${name}" "${PROMPTS_DIR}/06-longctx.md" || invented=1
    done
    ((invented == 0)) && s=$((s + 1))
    echo "${s}"
}

grade_questions() {
    local f="$1" s=0 n fr en first grounded
    n=$(answer "${f}" | grep -Ec '\?[*_)"»[:space:]]*$' || true)
    if ((n >= 8 && n <= 12)); then
        s=$((s + 2))
    elif ((n >= 6 && n <= 14)); then
        s=$((s + 1))
    fi
    fr=$(answer "${f}" | grep -Eoiw 'le|la|les|des|du|une|est|dans|pour|quel|quelle|quels|quelles|comment|pourquoi|qui|que' | wc -l)
    en=$(answer "${f}" | grep -Eoiw 'the|and|what|how|why|which|does|is|are|of|for' | wc -l)
    # Wrong language fails the task outright, whatever else is right.
    ((fr > 3 * en)) || { echo 0; return; }
    s=$((s + 1))
    first=$(answer "${f}" | sed '/^[[:space:]]*$/d' | head -n 1)
    grep -Eq '\?[*_)"»[:space:]]*$' <<<"${first}" && s=$((s + 1))
    grounded=$(answer "${f}" | grep -E '\?[*_)"»[:space:]]*$' |
        grep -Eic 'ollama|tag|docusaurus|devcontainer|conteneur|script|json|lien|link|markdown|python|modèle|model|llm' || true)
    ((grounded >= 5)) && s=$((s + 1))
    echo "${s}"
}

# Expand date folders into their model folders.
dirs=()
for arg in "$@"; do
    if [[ -f "${arg}/summary.json" ]]; then
        dirs+=("${arg%/}")
    else
        for d in "${arg%/}"/*/; do
            [[ -f "${d}summary.json" ]] && dirs+=("${d%/}")
        done
    fi
done

if [[ ${#dirs[@]} -eq 0 ]]; then
    printf "❌ No summary.json found under: %s\n" "$*" >&2
    exit 1
fi

printf "| Model | Ollama | Size GB | GPU %% | gen tok/s | prefill tok/s | tokens | wall s | commit | bug | design~ | code | review | longctx | questions-fr | **total** |\n"
printf "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n"

# prompt id → grader. A prompt with no answer file (run made before the prompt
# existed, or a partial --only run) shows "–" and adds nothing to the total,
# so the total's denominator is printed next to it.
PROMPT_IDS=(01-commit 02-bug 03-design 04-code 05-review 06-longctx 07-questions-fr)
declare -A GRADER=(
    [01-commit]=grade_commit [02-bug]=grade_bug [03-design]=grade_design
    [05-review]=grade_review [06-longctx]=grade_longctx [07-questions-fr]=grade_questions
)

for d in "${dirs[@]}"; do
    cells=""
    total=0
    max=0
    grades="{}"
    for id in "${PROMPT_IDS[@]}"; do
        if [[ ! -f "${d}/${id}.md" ]]; then
            cells+=" – |"
            continue
        fi
        if [[ "${id}" == "04-code" ]]; then
            s=$(grade_code "${d}")
            cells+=" ${s} ($(cat "${d}/04-code.score" 2>/dev/null || echo n/a)) |"
        else
            s=$("${GRADER[${id}]}" "${d}/${id}.md")
            cells+=" ${s} |"
        fi
        total=$((total + s))
        max=$((max + 5))
        grades=$(jq -c --arg id "${id}" --argjson s "${s}" '. + {($id): $s}' <<<"${grades}")
    done

    jq --argjson t "${total}" --argjson m "${max}" '. + {total: $t, max: $m}' <<<"${grades}" >"${d}/grade.json"

    jq -r --arg label "$(basename "${d}")" --arg cells "${cells} **${total}**/${max} |" '
        "| \($label) | \(.ollama) | \(.size_gb) | \(.gpu_pct)→\(.gpu_pct_end) | \(.gen_tps) | \(.prefill_tps) | \(.gen_tokens_total) | \(.wall_s_total) |\($cells)"
    ' "${d}/summary.json"
done
