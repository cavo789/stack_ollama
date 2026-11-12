#!/bin/bash
# .devcontainer/scripts/interactive.sh
#
# Purpose: Dynamic interactive shell for the local-ai-stack devcontainer.
# This script uses annotations to build a real-time cheatsheet.

# Set by devcontainer.json; the fallback keeps the script usable if sourced by hand.
OLLAMA_HOST="${OLLAMA_HOST:-http://host.docker.internal:11434}"
# Open WebUI's port is published on the HOST, not this container. "localhost"
# here would mean the devcontainer itself, which has nothing on :4000.
WEBUI_HOST="${WEBUI_HOST:-http://host.docker.internal:4000}"

# --- INTERNAL HELPERS (no @cmd annotation: hidden from the cheatsheet) ---

function _require_ollama() {
    local state
    state=$(docker inspect -f '{{.State.Running}}' ollama 2>/dev/null) || true

    if [[ "${state}" != "true" ]]; then
        printf "❌ Container 'ollama' is not running.\n" >&2
        printf "   Start the stack with: ./start.sh\n" >&2
        return 1
    fi
}

function _require_webui() {
    local state
    state=$(docker inspect -f '{{.State.Running}}' open-webui 2>/dev/null) || true

    if [[ "${state}" != "true" ]]; then
        printf "❌ Container 'open-webui' is not running.\n" >&2
        printf "   Start the stack with: ./start.sh\n" >&2
        return 1
    fi
}

# Prints "<GPU name>|<total VRAM in MiB>", or fails silently. This devcontainer
# has no nvidia-smi of its own: the ollama container is the one with the GPU,
# so the card can only be detected while the stack is up.
function _gpu_info() {
    local state csv
    state=$(docker inspect -f '{{.State.Running}}' ollama 2>/dev/null) || true
    [[ "${state}" == "true" ]] || return 1

    # `welcome` runs on every new shell: never let a stuck daemon block it.
    csv=$(timeout 3 docker exec ollama nvidia-smi \
        --query-gpu=name,memory.total \
        --format=csv,noheader,nounits 2>/dev/null | head -n 1) || return 1
    [[ -n "${csv}" ]] || return 1

    # The name itself may contain spaces but never a comma.
    printf "%s|%s\n" "$(printf "%s" "${csv%,*}" | xargs)" "$(printf "%s" "${csv##*,}" | xargs)"
}

# --- COMMAND DEFINITIONS ---

# @cat Ollama
# @cmd list_tags
# @desc List every model the running Ollama instance knows about
function list_tags() {
    local response

    if ! response=$(curl -sS --max-time 10 "${OLLAMA_HOST}/api/tags" 2>&1); then
        printf "❌ Cannot reach Ollama at %s\n" "${OLLAMA_HOST}" >&2
        printf "   %s\n" "${response}" >&2
        printf "   Is the stack up? Start it with: ./start.sh\n" >&2
        return 1
    fi

    if ! command -v jq >/dev/null 2>&1; then
        printf "%s\n" "${response}"
        printf "\n💡 Install jq for a readable table: sudo apt-get install -y jq\n"
        return 0
    fi

    printf "%s\n" "${response}" | jq -r '
        .models
        | sort_by(.name)
        | .[]
        | "\(.name)|\(.size / 1073741824 * 10 | round / 10) GB|\(.modified_at[0:10])"
    ' | awk -F'|' '{ printf "  \033[1;32m%-26s\033[0m %9s   %s\n", $1, $2, $3 }'
}

# @cat Ollama
# @cmd list_loaded
# @desc Show models currently in memory and their real CPU/GPU split
function list_loaded() {
    _require_ollama || return 1

    # No `-it` here: this runs fine without a TTY, and forcing one breaks
    # the function as soon as it is called from a script or a pipe.
    docker exec ollama ollama ps
}

# @cat Ollama
# @cmd vram
# @desc GPU memory, load and loaded models (-f | --follow [secs] = live refresh)
function vram() {
    _require_ollama || return 1

    if [[ "${1:-}" == "-f" ]] || [[ "${1:-}" == "--follow" ]]; then
        local interval="${2:-1}"

        if [[ ! -t 1 ]]; then
            printf "❌ 'vram -f' needs an interactive terminal.\n" >&2
            return 1
        fi
        if [[ ! "${interval}" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
            printf "❌ Invalid interval '%s' (seconds, e.g. vram -f 2)\n" "${interval}" >&2
            return 1
        fi

        # A plain loop rather than `watch`: watch runs `sh -c`, which can't see
        # bash functions. Home the cursor and erase what's left below instead
        # of clearing the whole screen, so the display doesn't flicker.
        printf "\033[2J"
        while true; do
            printf "\033[H"
            printf "  ⏱️  %s — every %ss, Ctrl+C to exit\033[K\n\n" "$(date +%T)" "${interval}"
            _vram_snapshot 2>&1 | sed 's/$/\x1b[K/'
            printf "\033[J"
            sleep "${interval}"
        done
    fi

    _vram_snapshot || return 1
    printf "\n  💡 \033[1;36mTip:\033[0m \033[1;32mvram -f\033[0m | \033[1;32mvram --follow [secs]\033[0m refreshes these values live (Ctrl+C to exit).\n"
}

# One reading of the card: name, VRAM used/total, GPU load, loaded models.
function _vram_snapshot() {
    local csv name used total util

    if ! csv=$(docker exec ollama nvidia-smi \
        --query-gpu=name,memory.used,memory.total,utilization.gpu \
        --format=csv,noheader,nounits 2>&1); then
        printf "❌ nvidia-smi failed inside the ollama container\n" >&2
        printf "   %s\n" "${csv}" >&2
        return 1
    fi

    # Split on commas only: the GPU name contains spaces.
    IFS=',' read -r name used total util <<<"$(head -n 1 <<<"${csv}")"
    name=$(xargs <<<"${name}")
    used=$(xargs <<<"${used}")
    total=$(xargs <<<"${total}")
    util=$(xargs <<<"${util}")

    if [[ ! "${total}" =~ ^[0-9]+$ ]] || ((total <= 0)); then
        printf "❌ Could not parse nvidia-smi output: %s\n" "${csv}" >&2
        return 1
    fi

    local pct=$((used * 100 / total))

    printf "  🖥️  %s\n\n" "${name}"
    printf "  💾 VRAM used    %s %3s%%   %s / %s MiB, %s MiB free\n" \
        "$(_bar "${pct}")" "${pct}" "${used}" "${total}" "$((total - used))"
    printf "                 Memory held by the loaded models (stays high while they're loaded).\n"
    printf "  ⚡ GPU busy     %s %3s%%\n" "$(_bar "${util}")" "${util}"
    printf "                 Share of the last second the GPU spent computing: high while a\n"
    printf "                 model is generating, ~0%% when idle.\n"

    # Same source as list_loaded. `ollama ps` always prints its header, so a
    # single line means nothing is loaded.
    local loaded
    loaded=$(docker exec ollama ollama ps 2>&1)
    printf "\n  📦 Loaded models — SIZE is their share of VRAM used; PROCESSOR should say 100%% GPU\n"
    if [[ $(wc -l <<<"${loaded}") -le 1 ]]; then
        printf "     (none — no model in memory)\n"
    else
        local line
        while IFS= read -r line; do
            printf "     %s\n" "${line}"
        done <<<"${loaded}"

        # The ID column is Ollama's model ID, not a container: `docker rm` on it
        # does nothing useful. `ollama stop` frees the VRAM and keeps the model
        # on disk (the next request reloads it); `ollama rm` would delete it.
        printf "\n  💡 \033[1;36mTip:\033[0m free a model's VRAM (stays on disk, reloads on next use):\n"
        printf "       \033[1;32mdocker exec ollama ollama stop %s\033[0m\n" "$(awk 'NR == 2 { print $1 }' <<<"${loaded}")"
    fi
}

# 20-cell bar for a 0-100 percentage.
function _bar() {
    local pct="${1:-0}" i bar=""
    ((pct > 100)) && pct=100
    for ((i = 0; i < 20; i++)); do
        if ((i < (pct + 2) / 5)); then bar+="█"; else bar+="░"; fi
    done
    printf "%s" "${bar}"
}

# @cat Workspace
# @cmd tips
# @desc Handy commands to run on the HOST: live VRAM/RAM monitoring, logs, spill detection
function tips() {
    printf "\n\033[1;33m── Live monitoring (host terminal, Ctrl+C to exit) ─────────\033[0m\n"
    printf "  \033[1;32m%s\033[0m\n" "watch -n 1 docker exec ollama ollama ps"
    printf "      Models in memory, size and CPU/GPU split. Anything under 100%% GPU is slow.\n"
    printf "  \033[1;32m%s\033[0m\n" "watch -n 1 nvidia-smi"
    printf "      Full GPU view: VRAM used, load, temperature, power.\n"
    printf "  \033[1;32m%s\033[0m\n" "nvidia-smi --query-gpu=memory.used,memory.total,utilization.gpu --format=csv -l 1"
    printf "      Same, one compact line per second — easy to scroll back or redirect to a file.\n"
    printf "  \033[1;32m%s\033[0m\n" "docker stats ollama open-webui"
    printf "      Host RAM and CPU per container. RAM growing on 'ollama' = layers left the GPU.\n"

    printf "\n\033[1;33m── Logs ─────────────────────────────────────────────────────\033[0m\n"
    printf "  \033[1;32m%s\033[0m\n" "docker logs -f --since 1m ollama"
    printf "      Follow Ollama live: model loads, offload decisions (\"offloaded N/M layers\").\n"
    printf "  \033[1;32m%s\033[0m\n" "docker logs -f --since 1m open-webui"
    printf "      Follow Open WebUI live (a stuck prompt shows up here first).\n"

    printf "\n\033[1;33m── WSL2 gotcha: silent paging to host RAM ───────────────────\033[0m\n"
    printf "  Windows Task Manager → Performance → GPU → \033[1mShared GPU memory\033[0m.\n"
    printf "  If it climbs while a model runs, the driver is paging VRAM over PCIe:\n"
    printf "  'ollama ps' may still say 100%% GPU, but tok/s halves. See CLAUDE.md (num_gpu).\n"

    printf "\n  Inside this container: \033[1;32mwatch_loaded\033[0m, \033[1;32mvram\033[0m, \033[1;32mlogs\033[0m do the same without typing.\n\n"
}

# @cat Ollama
# @cmd watch_loaded
# @desc Live view of models in memory and VRAM split, refreshes every 1s (Ctrl+C to exit)
function watch_loaded() {
    _require_ollama || return 1

    # `watch` re-renders the screen every tick; without a real terminal there's
    # nothing to redraw and the loop just spams output.
    if [[ ! -t 0 ]]; then
        printf "❌ 'watch_loaded' needs an interactive terminal.\n" >&2
        return 1
    fi

    if ! command -v watch >/dev/null 2>&1; then
        printf "❌ 'watch' is not installed.\n" >&2
        printf "   Install it with: sudo apt-get install -y procps\n" >&2
        return 1
    fi

    # No `-it` on docker exec: `ollama ps` is a one-shot non-interactive command
    # (same reasoning as list_loaded), watch handles the refresh loop itself.
    watch -n 1 docker exec ollama ollama ps
}

# @cat Ollama
# @cmd logs
# @desc Show the last API calls Ollama received (default 20, e.g. logs 50)
function logs() {
    local count="${1:-20}"

    _require_ollama || return 1

    # Strip the ANSI colours GIN writes, otherwise the output is unreadable
    # once piped. A silent stack here means the request never reached Ollama.
    docker logs --tail 300 ollama 2>&1 |
        grep -E '\[GIN\]' |
        sed 's/\x1b\[[0-9;]*m//g' |
        tail -n "${count}"
}

# @cat Ollama
# @cmd chat
# @desc Open an interactive chat session (chat - chat code-quality - chat <model>)
function chat() {
    local model="${1:-code-fast}"

    _require_ollama || return 1

    # Friendly aliases for the two tiers documented in README.md
    case "${model}" in
        fast) model="code-fast" ;;
        quality) model="code-quality" ;;
    esac

    # Unlike the other helpers, this one genuinely needs a terminal: `-it` below
    # is the point of the command, not an oversight.
    if [[ ! -t 0 ]]; then
        printf "❌ 'chat' needs an interactive terminal.\n" >&2
        return 1
    fi

    local available
    available=$(docker exec ollama ollama list 2>/dev/null | awk 'NR > 1 { print $1 }')

    # `ollama run` PULLS an unknown name straight from the registry, so a single
    # typo can mean gigabytes downloaded. Resolve the name locally first.
    local found=""
    local name
    while read -r name; do
        if [[ "${name}" == "${model}" ]] || [[ "${name}" == "${model}:latest" ]]; then
            found="${name}"
            break
        fi
    done <<<"${available}"

    if [[ -z "${found}" ]]; then
        printf "❌ Model '%s' is not installed.\n" "${model}" >&2
        printf "   Available models:\n" >&2
        printf "%s\n" "${available}" | sed 's/^/     /' >&2
        return 1
    fi

    printf "💬 Chatting with \033[1;32m%s\033[0m — type \033[4m/bye\033[0m to leave.\n" "${found}"
    printf "   First message may take ~6 s while the weights load.\n\n"

    docker exec -it ollama ollama run "${found}"
}

# @cat WebUI
# @cmd webui_logs
# @desc Show the last Open WebUI log lines (default 20, e.g. webui_logs 50)
function webui_logs() {
    local count="${1:-20}"

    _require_webui || return 1

    local raw
    # Strip ANSI colours like the Ollama `logs` function does, for the same reason.
    raw=$(docker logs --tail 300 open-webui 2>&1 | sed 's/\x1b\[[0-9;]*m//g')

    # This is the exact symptom from README's Troubleshooting section: a fresh
    # WEBUI_SECRET_KEY means every existing browser session is now invalid, and
    # the UI just spins instead of saying so.
    if printf "%s\n" "${raw}" | grep -q "Generating WEBUI_SECRET_KEY"; then
        printf "⚠️  A new WEBUI_SECRET_KEY was generated — every browser session just died.\n" >&2
        printf "   Fix: pin WEBUI_SECRET_KEY in .env (see README) so this stops happening.\n\n" >&2
    fi

    printf "%s\n" "${raw}" | tail -n "${count}"
}

# @cat WebUI
# @cmd webui_status
# @desc Check whether Open WebUI is reachable and print its URL
function webui_status() {
    # Checked via host.docker.internal (this container's view of the host), but
    # displayed as localhost (what you actually type in YOUR browser).
    local browser_url="http://localhost:4000/"
    local code

    if ! code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "${WEBUI_HOST}/" 2>&1); then
        printf "❌ Cannot reach Open WebUI at %s\n" "${WEBUI_HOST}" >&2
        printf "   %s\n" "${code}" >&2
        printf "   Is the stack up? Start it with: ./start.sh\n" >&2
        return 1
    fi

    if [[ "${code}" == "200" ]]; then
        printf "  ✅ Open WebUI is up: \033[4m%s\033[0m\n" "${browser_url}"
    else
        printf "  ⚠️  Open WebUI responded with HTTP %s\n" "${code}" >&2
        printf "     Check with: webui_logs\n" >&2
        return 1
    fi
}

# @cat Workspace
# @cmd reset
# @desc Restart the stack: docker compose down, then re-run ./start.sh
function reset() {
    local script_dir repo_root

    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    repo_root=$(cd -- "${script_dir}/../.." && pwd)

    if [[ ! -f "${repo_root}/start.sh" ]]; then
        printf "❌ Could not find start.sh under %s\n" "${repo_root}" >&2
        return 1
    fi

    printf "🔄 Restarting the stack (docker compose down, then ./start.sh)...\n\n"

    (
        cd "${repo_root}" &&
        docker compose down &&
        ./start.sh
    )
}

# @cat Workspace
# @cmd welcome
# @desc Show this dynamic cheatsheet
function welcome() {
    [ -t 1 ] && stty sane 2>/dev/null
    printf "\033[H\033[2J"

    echo -e "\033[1;34m🤖  Local AI Stack — Dev Container\033[0m"

    local gpu gpu_name gpu_mib
    if gpu=$(_gpu_info); then
        IFS='|' read -r gpu_name gpu_mib <<<"${gpu}"
        echo -e "   Ollama + Open WebUI on \033[1m${gpu_name}\033[0m ($(awk -v m="${gpu_mib}" 'BEGIN { printf "%.1f", m / 1024 }') GiB VRAM)"
    else
        echo -e "   Ollama + Open WebUI — GPU not detected (stack down? start it with ./start.sh)"
    fi
    echo -e "   Open WebUI: \033[4mhttp://localhost:4000/\033[0m\n"

    local script_path
    script_path=$(readlink -f "${BASH_SOURCE[0]}")

    awk '
        /^[ \t]*# @cat[ \t]+/ { sub(/^[ \t]*# @cat[ \t]+/, ""); cat = $0; next; }
        /^[ \t]*# @cmd[ \t]+/ { sub(/^[ \t]*# @cmd[ \t]+/, ""); cmd = $0; next; }
        /^[ \t]*# @desc[ \t]+/ {
            sub(/^[ \t]*# @desc[ \t]+/, ""); desc = $0;
            if (cat != "" && cmd != "") { printf "%s|%s|%s\n", cat, cmd, desc; }
        }
    ' "${script_path}" | sort -t'|' -k1,1 -k2,2 | awk -F'|' '
        {
            if ($1 != current_cat) {
                printf "\r\n\033[1;33m── %s ────────────────────────────────\033[0m\r\n", $1;
                current_cat = $1;
            }
            printf "  \033[1;32m%-20s\033[0m %s\r\n", $2, $3;
        }
    '

    echo -e "\n💡 \033[1;36mTip:\033[0m Open WebUI hangs forever on a prompt? Run \033[4mwebui_logs\033[0m — a silent stack means you are logged out, not slow."
    echo -e "💡 \033[1;36mTip:\033[0m Run \033[1;32mtips\033[0m for host-side commands to watch VRAM / RAM live while Ollama works.\n"

    _review_banner
}

# --- MODEL REVIEW REMINDER ---
# benchmarks/history.md is written by /review_modelfiles, newest review first:
# the first "## YYYY-MM-DD" heading is the last review, the first
# "Next review due: YYYY-MM-DD" its due date (the template's placeholders
# don't match the digit patterns).

function _review_history() {
    local script_dir
    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    printf "%s\n" "${script_dir}/../../benchmarks/history.md"
}

# Prints "<last review date> <due date> <days until due, negative when late>".
function _review_dates() {
    local history last due

    history=$(_review_history)
    [[ -f "${history}" ]] || return 1

    last=$(grep -Eom1 '^## [0-9]{4}-[0-9]{2}-[0-9]{2}' "${history}" | awk '{ print $2 }')
    due=$(grep -Eom1 'Next review due: [0-9]{4}-[0-9]{2}-[0-9]{2}' "${history}" | awk '{ print $NF }')
    [[ -n "${last}" ]] && [[ -n "${due}" ]] || return 1

    printf "%s %s %s\n" "${last}" "${due}" \
        "$((($(date -d "${due}" +%s) - $(date -d "$(date +%F)" +%s)) / 86400))"
}

# Shown at the bottom of `welcome`, every time: a quiet line while the review
# isn't due (so the ad hoc option stays visible), a loud block once it is.
function _review_banner() {
    local last due days

    if ! read -r last due days < <(_review_dates); then
        echo -e "🔎 \033[1;36mModel review:\033[0m never run — type \033[4m/review_modelfiles\033[0m in Claude Code.\n"
        return 0
    fi

    if ((days > 0)); then
        echo -e "🔎 \033[1;36mModel review\033[0m  last ${last} · next due ${due} (in ${days} days)"
        echo -e "   Run it any time: \033[4m/review_modelfiles\033[0m in Claude Code · status: \033[1;32mreview_models\033[0m\n"
        return 0
    fi

    local late="today"
    ((days < 0)) && late="$((-days)) days ago"
    echo -e "\033[1;35m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m"
    echo -e "🔔 \033[1;35mMODEL REVIEW DUE\033[0m — was due ${due} (${late}), last one ${last}"
    echo -e "   Type \033[1;4m/review_modelfiles\033[0m in Claude Code: updates Ollama and every"
    echo -e "   compose image, then benchmarks newer models against the current tiers."
    echo -e "\033[1;35m━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━\033[0m\n"
}

# @cat Review
# @cmd review_models
# @desc Model review status + last results; `review_models check` = read-only update check
function review_models() {
    local history last due days script_dir

    history=$(_review_history)
    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

    if [[ "${1:-}" == "check" ]]; then
        # Read-only: reports what is outdated, changes nothing.
        "${script_dir}/../../.claude/scripts/check_updates.sh"
        return
    fi

    printf "\n\033[1;33m── Model review ────────────────────────────────\033[0m\n"
    if read -r last due days < <(_review_dates); then
        printf "  Last review   %s\n" "${last}"
        if ((days > 0)); then
            printf "  Next due      %s (in %s days)\n" "${due}" "${days}"
        else
            printf "  Next due      \033[1;35m%s — due now\033[0m\n" "${due}"
        fi

        # The summary bullets at the top of the newest review section.
        printf "\n  Last review's outcome:\n"
        awk '/^## [0-9]{4}-/ { on = 1; next } on && /^### / { exit } on && /^- / && !/Next review due/ { print }' "${history}" |
            sed -E 's/\*\*//g; s/^/    /'
    else
        printf "  No review recorded yet.\n"
    fi

    printf "\n  Run a full review (any time, ~1 h, needs the GPU):\n"
    printf "    \033[1;4m/review_modelfiles\033[0m in Claude Code\n"
    printf "  Quick read-only check of what's outdated:\n"
    printf "    \033[1;32mreview_models check\033[0m\n"
    printf "  Full report: benchmarks/history.md\n\n"
}

alias ls='ls -alh --color=auto'

# Export functions for subshells
export -f _require_ollama
export -f _require_webui
export -f _gpu_info
export -f tips
export -f list_tags
export -f list_loaded
export -f vram
export -f _vram_snapshot
export -f _bar
export -f watch_loaded
export -f logs
export -f chat
export -f webui_logs
export -f webui_status
export -f reset
export -f welcome
export -f _review_history
export -f _review_dates
export -f _review_banner
export -f review_models

# Display on startup
welcome
