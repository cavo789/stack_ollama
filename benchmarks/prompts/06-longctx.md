Below are three files from a repository. Answer the question at the end using only these files.

=== FILE: CLAUDE.md ===
# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Docker Compose stack running Ollama + Open WebUI, tuned for a single 24 GB GPU (RTX PRO 4000 Blackwell) under WSL2. There is no application source code here — the repo is `compose.yaml`, a startup script, and three `Modelfile`s that build custom model tiers on top of models pulled from the Ollama registry.

## Commands

```bash
./start.sh
```

This is the only command needed for day-to-day work. It:
1. Runs `docker compose up -d --wait` (waits for the `ollama` healthcheck).
2. Rebuilds the three custom models from `modelfiles/` via `docker exec ollama ollama create ...`.
3. Prints `ollama list`.

It is idempotent — rebuilding a model only rewrites its manifest; weight blobs are reused by digest, so re-running is cheap and safe.

No build, lint, or test tooling exists in this repo (no package manager, no CI config). `shellcheck` and `shell-format` are installed in the devcontainer for `start.sh` and `.devcontainer/scripts/interactive.sh`.

### Inside the devcontainer

`.devcontainer/scripts/interactive.sh` is auto-sourced into every interactive shell and defines a small cheatsheet of bash functions (run `welcome` to reprint it):

- `list_tags` — every model Ollama knows about, from `/api/tags`
- `list_loaded` — `ollama ps`, i.e. what's currently in VRAM and its CPU/GPU split
- `vram` — `nvidia-smi` summary from inside the container
- `logs [n]` — last *n* GIN request log lines from the `ollama` container (ANSI stripped)
- `chat [fast|quality|<model>]` — interactive `ollama run` session; resolves local model names first so a typo can't trigger a multi-GB registry pull
- `webui_logs [n]` — last *n* log lines from the `open-webui` container; auto-flags a regenerated `WEBUI_SECRET_KEY` (the #1 documented failure mode — see below)
- `webui_status` — HTTP-checks `http://localhost:4000/` and prints the URL

These call `docker exec ollama ...` against the **host's** Docker daemon (docker-outside-of-docker), not a nested daemon.

## Architecture

### The two-container stack (`compose.yaml`)

- **`ollama`** — serves the models, GPU-reserved via the NVIDIA Container Toolkit (`deploy.resources.reservations.devices`). Key env vars: `OLLAMA_MAX_LOADED_MODELS=3`, `OLLAMA_KEEP_ALIVE=-1` (never unload on idle — this is a single-user dev machine, not shared with other GPU workloads), `OLLAMA_NUM_PARALLEL=1`, `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_KV_CACHE_TYPE=q8_0`. These values are load-bearing — see the VRAM budget below before changing any of them.
- **`open-webui`** — the chat frontend, reached at `http://localhost:4000/`. Talks to `ollama` over the internal `ai_network` bridge (`OLLAMA_BASE_URL=http://ollama:11434`), never via `host.docker.internal`.

### Model tiers (`modelfiles/`)

Three custom models are built from Modelfiles (Dockerfile-like syntax: `FROM`, `SYSTEM`, `PARAMETER`). The tier names (`code-fast`, `code-quality`, `task-tiny`) describe the *role*, not the underlying base model — swap a tier's model by changing only its Modelfile's `FROM` line; the name stays stable.

| File → model | Base | Purpose |
| --- | --- | --- |
| `fast.Modelfile` → `code-fast` | `qwen3-coder:30b` | Default day-to-day model: commit messages, quick review, "how do I…". Non-thinking, low temperature (0.2) for stable output. |
| `quality.Modelfile` → `code-quality` | `qwen3.6:35b-a3b` (MoE) | Architecture / non-obvious bugs / design trade-offs — only when the question needs real reasoning. |
| `task.Modelfile` → `task-tiny` | `qwen2.5-coder:3b` | Never picked manually — Open WebUI uses it for chat titles/tags (`TASK_MODEL` in `compose.yaml`). Small `num_ctx` (4096) on purpose. |

`mxbai-embed-large` (RAG embeddings, `RAG_EMBEDDING_ENGINE=ollama`) is pulled directly, not built from a Modelfile. `nomic-embed-text` was used originally but was dropped: on this machine it produced embeddings with no usable semantic signal (cosine separation between related/unrelated sentence pairs was +0.05, vs +0.49 for `mxbai-embed-large`) — RAG lookups silently returned nothing relevant even though documents indexed without error. `mxbai-embed-large` has a 512-token context, so `EMBEDDING_MODEL_MAX_CHUNK_LENGTH` in `compose.yaml` must stay at or below that or embedding calls fail silently (workspace stays empty, upload still reports success).

### VRAM budget — read before touching env vars or Modelfiles

GPU has 24467 MiB; ~22.4 GiB usable by Ollama. `code-fast` (19 GB) + `task-tiny` (2.3 GB) + `mxbai-embed-large` (0.7 GB) = 22.0 GB, which is why all three can be loaded together (`OLLAMA_MAX_LOADED_MODELS=3`). `code-quality` (27 GB loaded) cannot share the GPU with anything else — selecting it evicts the other models, and that's expected, not a bug to fix.

**Never add `PARAMETER num_gpu` to a Modelfile.** Forcing it makes Ollama report 100% GPU while the driver silently pages the excess to host RAM over PCIe under WSL2 — measured cost is 22.8 tok/s instead of ~49, and the runner wedges in `Stopping...` until the container is restarted. Let Ollama compute the fit itself.

`code-quality` intentionally runs with 2 of 41 layers in system RAM (87% GPU) rather than switching to a smaller dense model that fits 100% on GPU — it was benchmarked head-to-head and the MoE model wins on throughput (49.9 vs 27.6 tok/s) despite the partial offload. Don't "fix" this by shrinking the model or forcing full GPU residency.

### `.env` is required and never committed

`compose.yaml` reads `WEBUI_SECRET_KEY` from `.env` and fails fast (`missing .env`) if absent. This key signs Open WebUI's session JWTs; without a pinned value, every `docker compose down` invalidates browser sessions on restart (symptom: UI hangs forever on a prompt, API calls return 401). Generate it once:

```bash
echo "WEBUI_SECRET_KEY=$(openssl rand -hex 32)" > .env
chmod 600 .env
```

Some Open WebUI settings (`TASK_MODEL`, `RAG_EMBEDDING_ENGINE`, `RAG_EMBEDDING_MODEL`) are `PersistentConfig`: once changed through the admin UI they're stored in `webui.db` and the env var in `compose.yaml` is ignored from then on. Keep those settings in `compose.yaml` only — don't change them through the UI.

### Devcontainer host-Docker binding

`.devcontainer/devcontainer.json` mounts the workspace at its literal host path (`workspaceMount` = `${localWorkspaceFolder}` on both sides), not the default `/workspaces/<name>`. This is required because `docker compose` inside the container drives the **host** Docker daemon (docker-outside-of-docker), and that daemon resolves `compose.yaml`'s relative bind mount (`./modelfiles`) against the host filesystem. Do not change this mount to the default target — it will silently break the `./modelfiles` bind mount and `ollama create` will fail on a missing file.

=== FILE: compose.yaml ===
name: local-ai-stack

services:
  ollama:
    image: ollama/ollama:latest
    container_name: ollama
    # TTY ensures the container handles OS signals (like SIGTERM) properly
    tty: true
    restart: unless-stopped
    networks:
      - ai_network
    ports:
      - "11434:11434"
    volumes:
      - ollama_data:/root/.ollama
      - ./modelfiles:/modelfiles:ro

    # Critical: Modern strict GPU reservation for NVIDIA Container Toolkit
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: 1
              # Explicitly request GPU, compute, and utility capabilities
              capabilities: [gpu, compute, utility]

    healthcheck:
      test: ["CMD", "ollama", "list"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 20s

    # Blocks privilege escalation via setuid/setgid binaries inside the
    # container. No functional impact: Ollama never needs to gain privileges.
    security_opt:
      - no-new-privileges:true

    # Default json-file driver has no cap otherwise; a long-running container
    # would otherwise grow its log file forever.
    logging:
      driver: json-file
      options:
        max-size: "10m"
        max-file: "3"

    environment:
      # Restrict concurrent requests to prevent VRAM context fragmentation
      - OLLAMA_NUM_PARALLEL=1
      # 3 = chat model (19 GB) + task-tiny (2.3 GB) + embedder (0.7 GB) = 22.0 GB
      # of the 22.4 GiB Ollama can use. It still refuses a model that won't fit.
      # Embedder is mxbai-embed-large (669 MB) - nomic-embed-text (274 MB) was
      # dropped: it produced embeddings with no usable semantic signal on this
      # machine (cosine separation +0.05 vs +0.49 for mxbai-embed-large).
      - OLLAMA_MAX_LOADED_MODELS=3
      # -1 = never unload on idle. Dev machine, not shared with other GPU
      # workloads; reload cost (5-7 s for 18-20 GB) outweighs freeing idle VRAM.
      - OLLAMA_KEEP_ALIVE=-1
      - OLLAMA_FLASH_ATTENTION=1
      - OLLAMA_KV_CACHE_TYPE=q8_0

  open-webui:
    image: ghcr.io/open-webui/open-webui:main
    container_name: open-webui
    restart: unless-stopped
    networks:
      - ai_network
    ports:
      - "4000:8080"
    volumes:
      - open-webui_data:/app/backend/data

    # Same hardening and log cap as the ollama service.
    security_opt:
      - no-new-privileges:true

    logging:
      driver: json-file
      options:
        max-size: "10m"
        max-file: "3"

    # Mirrors the /health endpoint upstream's own image healthcheck uses.
    # Longer start_period than ollama: Open WebUI runs DB migrations on boot.
    healthcheck:
      test: ["CMD", "curl", "--fail", "-s", "http://localhost:8080/health"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 30s

    environment:
      # Leverage Docker's internal DNS (ai_network) rather than host.docker.internal
      - OLLAMA_BASE_URL=http://ollama:11434
      - WEBUI_SECRET_KEY=${WEBUI_SECRET_KEY:?missing .env}
      - TASK_MODEL=task-tiny
      # RAG embeddings on GPU via Ollama instead of MiniLM on CPU
      - RAG_EMBEDDING_ENGINE=ollama
      - RAG_EMBEDDING_MODEL=mxbai-embed-large
    depends_on:
      ollama:
        condition: service_healthy

  anythingllm:
    image: mintplexlabs/anythingllm
    container_name: anythingllm
    restart: unless-stopped
    networks:
      - ai_network
    ports:
      # Host port moved off 3001 - that's Docusaurus's default static-build port.
      - "3200:3001"

    # Needed for the Puppeteer/Chromium sandbox AnythingLLM's link-scraping
    # agent skill uses. Unlike ollama/open-webui, this widens the container's
    # attack surface — drop it if you never enable that agent skill.
    cap_add:
      - SYS_ADMIN

    security_opt:
      - no-new-privileges:true

    logging:
      driver: json-file
      options:
        max-size: "10m"
        max-file: "3"

    # /api/ping is AnythingLLM's own documented healthcheck endpoint.
    healthcheck:
      test: ["CMD", "curl", "--fail", "-s", "http://localhost:3001/api/ping"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 30s

    environment:
      - STORAGE_DIR=/app/server/storage
      - LLM_PROVIDER=ollama
      # Docker DNS on ai_network, same pattern as open-webui's OLLAMA_BASE_URL.
      - OLLAMA_BASE_PATH=http://ollama:11434
      # code-fast is already resident (see VRAM budget) - no extra pull, no eviction.
      - OLLAMA_MODEL_PREF=code-fast
      # Matches num_ctx in modelfiles/fast.Modelfile.
      - OLLAMA_MODEL_TOKEN_LIMIT=16384
      - EMBEDDING_ENGINE=ollama
      - EMBEDDING_BASE_PATH=http://ollama:11434
      - EMBEDDING_MODEL_PREF=mxbai-embed-large
      # mxbai-embed-large has a 512-token context. Above that, every embedding
      # call fails ("input length exceeds the context length") and workspaces
      # stay silently empty - the upload itself reports success.
      - EMBEDDING_MODEL_MAX_CHUNK_LENGTH=400
      # Default is 1 - one HTTP call per chunk. 16 took 248-document indexing
      # from a crawl to ~1m34s.
      - OLLAMA_EMBEDDING_BATCH_SIZE=16
      - VECTOR_DB=lancedb
      # Pinned so JWTs and encrypted provider-key storage survive restarts -
      # same failure mode as an unpinned WEBUI_SECRET_KEY.
      - JWT_SECRET=${ANYTHINGLLM_JWT_SECRET:?missing .env}
    volumes:
      - anythingllm_storage:/app/server/storage
    depends_on:
      ollama:
        condition: service_healthy

volumes:
  anythingllm_storage:
  ollama_data:
  open-webui_data:

networks:
  # Isolate the AI stack from the host network for better security
  ai_network:
    driver: bridge

=== FILE: .devcontainer/scripts/interactive.sh ===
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
# @desc Show GPU memory usage and load on the card
function vram() {
    _require_ollama || return 1

    local csv used total util

    if ! csv=$(docker exec ollama nvidia-smi \
        --query-gpu=memory.used,memory.total,utilization.gpu \
        --format=csv,noheader,nounits 2>&1); then
        printf "❌ nvidia-smi failed inside the ollama container\n" >&2
        printf "   %s\n" "${csv}" >&2
        return 1
    fi

    IFS=', ' read -r used total util <<<"${csv}"

    if [[ -z "${total}" ]] || [[ "${total}" -le 0 ]]; then
        printf "❌ Could not parse nvidia-smi output: %s\n" "${csv}" >&2
        return 1
    fi

    printf "  🎛️  VRAM %s / %s MiB (%s%%)   GPU load %s%%\n" \
        "${used}" "${total}" "$((used * 100 / total))" "${util}"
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
    echo -e "   Ollama + Open WebUI on a single 24 GB GPU"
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

    echo -e "\n💡 \033[1;36mTip:\033[0m Open WebUI hangs forever on a prompt? Run \033[4mwebui_logs\033[0m — a silent stack means you are logged out, not slow.\n"
}

alias ls='ls -alh --color=auto'

# Export functions for subshells
export -f _require_ollama
export -f _require_webui
export -f list_tags
export -f list_loaded
export -f vram
export -f watch_loaded
export -f logs
export -f chat
export -f webui_logs
export -f webui_status
export -f reset
export -f welcome

# Display on startup
welcome

=== QUESTION ===
1. List every environment variable set on the `ollama` service, with its value.
2. Which host port does AnythingLLM listen on, and why was it moved?
3. Which shell function protects against a typo triggering a multi-GB registry pull, and how does it do it?
Answer as three short numbered sections.
