#!/usr/bin/env bash
# Measures whether delegating code-writing to local Ollama saves Claude tokens.
# Each task of benchmarks/delegation/tasks/ runs in two arms, on a fresh copy of
# the fixture, through a real headless Claude Code session:
#   direct    Claude does the work itself
#   delegate  same request, plus the protocol in benchmarks/delegation/delegate-protocol.md
# Tokens come from the JSON report of `claude -p`. Quality comes from checks that
# neither arm can see (tasks/*/accept.sh), so a cheap failure can't count as a win.
#
# Usage:
#   bench_delegation.sh [--reps N] [--only GLOB] [--arms "direct delegate"]
#                       [--model ID] [--budget USD] [--out DIR]
#   bench_delegation.sh --report DIR
#
# --budget is a stop for the whole run, in API-equivalent dollars (default 25).
# Results: benchmarks/runs/delegation_<date>/ (git-ignored). A run can be
# continued: trials that already have a result.json are skipped.
# Needs: aider and python3 on PATH, the stack running with code-fast available.

set -euo pipefail

SCRIPTS=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SCRIPTS/../.." && pwd)
BENCH="$ROOT/benchmarks/delegation"
CLAUDE_BIN=${CLAUDE_BIN:-${CLAUDE_CODE_EXECPATH:-claude}}

REPS=1 ONLY='*' ARMS="direct delegate" MODEL=claude-opus-5-5 BUDGET=25 OUT="" REPORT=""
while [ $# -gt 0 ]; do
    case $1 in
    --reps) REPS=$2; shift 2 ;;
    --only) ONLY=$2; shift 2 ;;
    --arms) ARMS=$2; shift 2 ;;
    --model) MODEL=$2; shift 2 ;;
    --budget) BUDGET=$2; shift 2 ;;
    --out) OUT=$2; shift 2 ;;
    --report) REPORT=$2; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
done

report() {
    local dir=$1
    jq -rs '
      def avg(f): (map(f) | add / length);
      def k: . / 1000 | (. * 10 | round) / 10;
      group_by(.task)[] | . as $t | group_by(.arm)[] |
      [ .[0].task, .[0].arm, length,
        (map(select(.accept | startswith("PASS"))) | length),
        (avg(.input + .cache_write) | k), (avg(.cache_read) | k), (avg(.output) | k),
        (avg(.cost) * 100 | round / 100), (avg(.turns) * 10 | round / 10),
        (avg(.wall_s) | round), (avg(.delegations) * 10 | round / 10), (avg(.local_tokens) | k) ] | @tsv' \
        "$dir/results.jsonl" |
        { printf 'task\tarm\tn\tpass\tin+write_k\tcache_read_k\toutput_k\tcost_$\tturns\twall_s\tdelegations\tlocal_k\n'; cat; } |
        column -t -s $'\t'
}

if [ -n "$REPORT" ]; then
    report "$REPORT"
    exit 0
fi

OUT=${OUT:-$ROOT/benchmarks/runs/delegation_$(date +%Y-%m-%d)}
mkdir -p "$OUT"
touch "$OUT/results.jsonl"

BASE_TOOLS=(Read Edit Write 'Bash(./test.sh*)' 'Bash(git diff*)' 'Bash(git status*)' 'Bash(git log*)'
    'Bash(git show*)' 'Bash(ls*)' 'Bash(cat*)' 'Bash(grep*)' 'Bash(find*)' 'Bash(sed -n*)' 'Bash(head*)' 'Bash(tail*)' 'Bash(wc*)')

spent() { jq -s 'map(.cost) | add // 0' "$OUT/results.jsonl"; }

trial() {
    local task=$1 arm=$2 rep=$3 tdir=$BENCH/tasks/$1
    local dir="$OUT/$task/$arm-$rep"
    [ ! -f "$dir/result.json" ] || return 0
    rm -rf "$dir"
    mkdir -p "$dir"
    cp -r "$BENCH/fixture" "$dir/repo"
    (cd "$dir/repo" && git init -q -b main . && git config user.name bench && git config user.email bench@local &&
        git add -A && git commit -qm 'initial state')

    local args=(--model "$MODEL" --effort medium --output-format json --no-session-persistence
        --strict-mcp-config --setting-sources project --disable-slash-commands
        --disallowedTools Agent Workflow Artifact WebFetch WebSearch
        --max-budget-usd 4 --permission-mode acceptEdits)
    local tools=("${BASE_TOOLS[@]}")
    if [ "$arm" = delegate ]; then
        tools+=('Bash(delegate.sh*)')
        args+=(--append-system-prompt "$(cat "$BENCH/delegate-protocol.md")")
    fi
    args+=(--allowedTools "${tools[@]}")

    local start end rc=0
    start=$(date +%s)
    (cd "$dir/repo" && env -i HOME="$HOME" TERM=dumb TZ=UTC LANG=C.UTF-8 \
        PATH="$HOME/.local/bin:$SCRIPTS:/usr/local/bin:/usr/bin:/bin" \
        OLLAMA_HOST="${OLLAMA_HOST:-http://localhost:11434}" \
        BASH_DEFAULT_TIMEOUT_MS=600000 BASH_MAX_TIMEOUT_MS=900000 \
        timeout 1500 "$CLAUDE_BIN" -p "$(cat "$tdir/prompt.md")" "${args[@]}") \
        </dev/null >"$dir/result.json.tmp" 2>"$dir/stderr.log" || rc=$?
    end=$(date +%s)
    mv "$dir/result.json.tmp" "$dir/result.json"

    local accept
    accept=$(bash "$tdir/accept.sh" "$dir/repo" 2>&1 | tail -4 | tr '\n' ' ' || true)
    [ -n "$accept" ] || accept="FAIL: no accept output"
    # Delegations and local tokens are read from the logs delegate.sh leaves behind.
    local delegations=0 local_tokens=0
    if [ -d "$dir/repo/.git/delegate" ]; then
        delegations=$(find "$dir/repo/.git/delegate" -name '*.log' | wc -l)
        local_tokens=$(find "$dir/repo/.git/delegate" -name '*.log' -exec cat {} + |
            grep -oE 'Tokens: [0-9.k]+ sent, [0-9.k]+ received' |
            awk 'function n(v) { return sub(/k$/, "", v) ? v * 1000 : v + 0 }
                 { t += n($2) + n($5) } END { print int(t + 0) }')
    fi
    jq -c --arg task "$task" --arg arm "$arm" --argjson rep "$rep" --argjson rc "$rc" \
        --argjson wall "$((end - start))" --arg accept "$accept" --argjson d "$delegations" --argjson lt "$local_tokens" '
        { task: $task, arm: $arm, rep: $rep, rc: $rc, wall_s: $wall, accept: $accept, delegations: $d, local_tokens: $lt,
          input: (.usage.input_tokens // 0), cache_write: (.usage.cache_creation_input_tokens // 0),
          cache_read: (.usage.cache_read_input_tokens // 0), output: (.usage.output_tokens // 0),
          cost: (.total_cost_usd // 0), turns: (.num_turns // 0), is_error: (.is_error // false),
          denials: ((.permission_denials // []) | length) }' "$dir/result.json" >>"$OUT/results.jsonl" ||
        jq -nc --arg task "$task" --arg arm "$arm" --argjson rep "$rep" --argjson wall "$((end - start))" \
            '{task:$task,arm:$arm,rep:$rep,rc:1,wall_s:$wall,accept:"FAIL: no JSON from claude",delegations:0,local_tokens:0,input:0,cache_write:0,cache_read:0,output:0,cost:0,turns:0,is_error:true,denials:0}' >>"$OUT/results.jsonl"
    tail -1 "$OUT/results.jsonl" | jq -r '"\(.task) \(.arm)-\(.rep): \(.accept) | $\(.cost*100|round/100) out=\(.output) turns=\(.turns) deleg=\(.delegations) denied=\(.denials) \(.wall_s)s"'
}

for rep in $(seq 1 "$REPS"); do
    for tdir in "$BENCH"/tasks/$ONLY/; do
        task=$(basename "$tdir")
        for arm in $ARMS; do
            if [ "$(jq -n --argjson s "$(spent)" --argjson b "$BUDGET" '$s >= $b')" = true ]; then
                echo "budget of \$$BUDGET reached, stopping"
                report "$OUT"
                exit 3
            fi
            trial "$task" "$arm" "$rep"
        done
    done
done
report "$OUT"
