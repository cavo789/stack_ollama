#!/usr/bin/env bash
# Delegates one precise coding task to the local Ollama model through aider, on
# its own branch and worktree. Whoever calls it (Claude or you) reviews, then
# merges. Prints a short report only: the full aider transcript goes to a log
# file, because every line printed here costs tokens when Claude is the caller.
#
# Usage, from inside the git repository to change:
#   delegate.sh run NAME [--test CMD] [--timeout SECS] "TASK" FILE...
#   delegate.sh merge NAME    merge local/NAME into the current branch, clean up
#   delegate.sh drop NAME     delete local/NAME and its worktree, unmerged
#
# Running `run` again with the same NAME adds a correction on the same branch.
# Each run is a new aider session, so a correction task has to stand on its own.
#
# Exit codes of `run`: 0 committed and tests green · 1 aider failed · 2 usage
# 3 Ollama or the model unavailable · 4 changed a file outside FILE... (discarded)
# 5 committed but tests red · 6 no change · 124 timed out
#
# Environment: DELEGATE_MODEL (code-fast), DELEGATE_CTX (32768), OLLAMA_HOST.
# DELEGATE_CTX is pinned because aider otherwise sends a num_ctx that follows the
# prompt size: Ollama reloads the model on each change (~3 s), and a very large
# value spills to the CPU (96000 measured at 4% CPU / 96% GPU).

set -euo pipefail

MODEL=${DELEGATE_MODEL:-code-fast}
CTX=${DELEGATE_CTX:-32768}
HOST=${OLLAMA_HOST:-http://localhost:11434}
[[ $HOST == http* ]] || HOST="http://$HOST"

usage() {
    sed -n '/^# Usage/,/^#   delegate.sh drop/p' "$0" | sed 's/^# \{0,1\}//' >&2
    exit 2
}

[ $# -ge 2 ] || usage
ACTION=$1
NAME=$2
shift 2
[[ $NAME =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || {
    echo "invalid NAME: $NAME" >&2
    exit 2
}

ROOT=$(git rev-parse --show-toplevel)
BRANCH="local/$NAME"
WT="$(dirname "$ROOT")/.worktrees/$(basename "$ROOT")-$NAME"

case $ACTION in
merge)
    git -C "$ROOT" merge -q --no-ff -m "merge delegated task $NAME" "$BRANCH"
    git -C "$ROOT" worktree remove --force "$WT"
    git -C "$ROOT" branch -q -d "$BRANCH"
    echo "merged $BRANCH"
    exit 0
    ;;
drop)
    git -C "$ROOT" worktree remove --force "$WT"
    git -C "$ROOT" branch -q -D "$BRANCH"
    echo "dropped $BRANCH"
    exit 0
    ;;
run) ;;
*) usage ;;
esac

TEST_CMD=""
TIMEOUT=600
while [ $# -gt 0 ]; do
    case $1 in
    --test)
        TEST_CMD=$2
        shift 2
        ;;
    --timeout)
        TIMEOUT=$2
        shift 2
        ;;
    *) break ;;
    esac
done
[ $# -ge 2 ] || usage
TASK=$1
shift
FILES=("$@")

if ! curl -fsS --max-time 5 "$HOST/api/tags" | jq -e --arg m "$MODEL" \
    'any(.models[]; .name == $m or .name == ($m + ":latest"))' >/dev/null; then
    echo "delegate: Ollama at $HOST is unreachable or has no model $MODEL" >&2
    exit 3
fi

BASE=$(git -C "$ROOT" rev-parse --abbrev-ref HEAD)
COMMON=$(cd "$ROOT" && cd "$(git rev-parse --git-common-dir)" && pwd)
LOGDIR="$COMMON/delegate"
mkdir -p "$LOGDIR" "$COMMON/info"
LOG="$LOGDIR/$NAME.$(date +%H%M%S).log"

# Aider's own files stay out of the commit without touching the repo's .gitignore.
grep -qxF '.aider*' "$COMMON/info/exclude" 2>/dev/null || echo '.aider*' >>"$COMMON/info/exclude"

if [ ! -d "$WT" ]; then
    mkdir -p "$(dirname "$WT")"
    if git -C "$ROOT" show-ref -q --verify "refs/heads/$BRANCH"; then
        git -C "$ROOT" worktree add -q "$WT" "$BRANCH"
    else
        git -C "$ROOT" worktree add -q -b "$BRANCH" "$WT" "$BASE"
    fi
fi
cd "$WT"

SETTINGS="$LOGDIR/model-settings.yml"
cat >"$SETTINGS" <<YML
- name: ollama_chat/$MODEL
  extra_params:
    num_ctx: $CTX
YML

TEST_ARGS=()
[ -z "$TEST_CMD" ] || TEST_ARGS=(--test-cmd "$TEST_CMD" --auto-test)

discard() {
    git reset -q --hard
    git clean -fdq
}

STATUS=0
OLLAMA_API_BASE="$HOST" timeout "$TIMEOUT" aider \
    --model "ollama_chat/$MODEL" --model-settings-file "$SETTINGS" \
    --yes-always --no-auto-commits --no-dirty-commits --no-gitignore \
    --no-suggest-shell-commands --no-detect-urls --no-analytics \
    --no-check-update --no-show-release-notes --no-show-model-warnings \
    --no-pretty --no-stream \
    "${TEST_ARGS[@]}" --message "$TASK" "${FILES[@]}" \
    </dev/null >"$LOG" 2>&1 || STATUS=$?

# Local tokens spent, printed as a report line and read back by the benchmark.
TOKENS=$(grep -oE 'Tokens: [^ ]+ sent, [^ ]+ received' "$LOG" | tail -1 || true)

if [ "$STATUS" -eq 124 ]; then
    discard
    echo "TIMEOUT after ${TIMEOUT}s, changes discarded. Log: $LOG"
    exit 124
elif [ "$STATUS" -ne 0 ]; then
    discard
    echo "AIDER FAILED (exit $STATUS), changes discarded. Log: $LOG"
    tail -5 "$LOG"
    exit 1
fi

git add -A
if git diff --cached --quiet; then
    echo "NO CHANGE produced. Log: $LOG"
    exit 6
fi

OUTSIDE=()
while IFS= read -r changed; do
    allowed=0
    for file in "${FILES[@]}"; do
        [ "$changed" != "$file" ] || allowed=1
    done
    [ "$allowed" -eq 1 ] || OUTSIDE+=("$changed")
done < <(git diff --cached --name-only)
if [ "${#OUTSIDE[@]}" -gt 0 ]; then
    discard
    echo "OUT OF SCOPE, all changes discarded. Not in FILE list: ${OUTSIDE[*]}"
    exit 4
fi

SUBJECT="delegate($MODEL): ${TASK%%$'\n'*}"
git commit -q -m "${SUBJECT:0:72}"
git --no-pager diff --stat "$BASE...HEAD" | tail -8
[ -z "$TOKENS" ] || echo "local model: $TOKENS"

if [ -n "$TEST_CMD" ]; then
    TEST_LOG=$(mktemp)
    if ! bash -c "$TEST_CMD" >"$TEST_LOG" 2>&1; then
        echo "TESTS RED on $BRANCH ($TEST_CMD):"
        tail -15 "$TEST_LOG"
        rm -f "$TEST_LOG"
        exit 5
    fi
    rm -f "$TEST_LOG"
    echo "tests green"
fi
echo "OK: review with: git diff $BASE...$BRANCH"
