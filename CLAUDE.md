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
