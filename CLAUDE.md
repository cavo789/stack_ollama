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

No build, lint, or test tooling exists in this repo (no package manager, no CI config). `shellcheck` and `shell-format` are installed in the devcontainer for every `*.sh` file.

### Periodic model review (`/review_modelfiles`, every ~6 weeks)

The model landscape moves fast; `/review_modelfiles` (`.claude/skills/review_modelfiles/SKILL.md`) re-answers "are the tiers still the best models that fit in VRAM?". The deterministic parts are scripts in `.claude/scripts/`, usable on their own:

- `check_updates.sh` — read-only: Ollama version vs latest release, every compose service image vs its registry digest, base models republished upstream. Exit 1 if anything is stale.
- `update_stack.sh [--dry-run]` — pulls every service in `compose.yaml` that has a newer image (the list is read from `docker compose config`, so a new service is picked up automatically), after tagging rollback images and backing up small named volumes.
- `check_fit.sh name:tag…` — would a registry model fit the GPU? Reads the manifest only, downloads nothing.
- `bench.sh [--tier fast|quality] [--think on|off|LEVEL] [--ctx N] [--only GLOB] model…` — each model alone on the GPU, fixed seeds, the frozen prompts in `benchmarks/prompts/`; measures GPU %, tok/s, and saves answers to `benchmarks/runs/<date>_ollama-<version>/` (git-ignored).
- `bench_openai.py LABEL URL MODEL EFFORT TOP_K` — the same prompts on any OpenAI-compatible server, to compare another engine with Ollama.
- `grade.sh <run dir>…` — mechanical scoring (5 points per prompt) against `benchmarks/prompts/RUBRICS.md`.

`benchmarks/history.md` is the loop's memory: every review appends its numbers, decisions and rejected candidates, plus a `Next review due:` date that the devcontainer's `welcome` turns into a reminder. **Never edit the existing prompts** in `benchmarks/prompts/` — it breaks comparison with past reviews; add a new numbered prompt instead.

### Other engines (Strata, Basalt)

Tested on 2026-12-31, decision: stay on Ollama. Numbers, reasons, pitfalls and the exact steps to redo it are in `benchmarks/engines.md`: read it before testing another engine.

### Ideas for using the GPU (`benchmarks/experiments.md`)

Register of what was tried, kept or set aside with the local models. **Before proposing or building any new use of Ollama, read it and answer its five questions**; afterwards add the result, including failures. The user wants simple things with proven value, never machinery to keep the GPU busy: "nothing worth doing here" is a valid answer.

### Inside the devcontainer

`.devcontainer/scripts/interactive.sh` is auto-sourced into every interactive shell and defines a small cheatsheet of bash functions (run `welcome` to reprint it):

- `list_tags` — every model Ollama knows about, from `/api/tags`
- `list_loaded` — `ollama ps`, i.e. what's currently in VRAM and its CPU/GPU split
- `vram [-f|--follow [secs]]` — GPU name, VRAM used and GPU busy (from `nvidia-smi` inside the container) plus the loaded models (`ollama ps`) and the `ollama stop <model>` command to free their VRAM; `-f`/`--follow` refreshes it in place every second (or every *secs*) until Ctrl+C, and a plain `vram` ends with a tip pointing to it (the devcontainer has no `nvidia-smi` of its own; `welcome` detects the card the same way and falls back to "GPU not detected" when the stack is down)
- `tips` — copy-paste commands to run on the **host**: `watch -n 1 docker exec ollama ollama ps`, `nvidia-smi`, `docker stats`, live logs, and the WSL2 "Shared GPU memory" check
- `logs [n]` — last *n* GIN request log lines from the `ollama` container (ANSI stripped)
- `chat [fast|quality|<model>]` — interactive `ollama run` session; resolves local model names first so a typo can't trigger a multi-GB registry pull
- `webui_logs [n]` — last *n* log lines from the `open-webui` container; auto-flags a regenerated `WEBUI_SECRET_KEY` (the #1 documented failure mode — see below)
- `webui_status` — HTTP-checks `http://localhost:4000/` and prints the URL
- `review_models [check]` — last model review, next due date and its outcome (from `benchmarks/history.md`); `check` runs the read-only `check_updates.sh`. `welcome` always ends with a one-line review status that turns into a loud banner once the review is due.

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
| `quality.Modelfile` → `code-quality` | `muse-glimmer-1.5:30b-q4_K` (bundled draft model for speculative decoding; requires Ollama ≥ 0.40.25) | Architecture / non-obvious bugs / design trade-offs — only when the question needs real reasoning. Thinking model (default effort `xhigh`; API callers can send `"think"`: `false`/`low`/`medium`/`high`), `num_ctx` 32768. |
| `task.Modelfile` → `task-tiny` | `qwen2.5-coder:3b` | Never picked manually — Open WebUI uses it for chat titles/tags (`TASK_MODEL` in `compose.yaml`). Small `num_ctx` (4096) on purpose — which also means it silently truncates anything longer (a 5k-token blog post loses its beginning, instruction included). Don't point other tools at it for long inputs. |

**The `code-fast` tier must be a natively non-thinking model.** A Modelfile cannot turn thinking off (`PARAMETER think` doesn't exist — Ollama rejects it), so a thinking model in that slot would think in Open WebUI and AnythingLLM, which don't send `think: false` by default. Callers that control the API can send `"think": false` themselves (e.g. scripts): `code-quality` then answers in seconds.

`mxbai-embed-large` (RAG embeddings, `RAG_EMBEDDING_ENGINE=ollama`) is pulled directly, not built from a Modelfile. `nomic-embed-text` was used originally but was dropped: on this machine it produced embeddings with no usable semantic signal (cosine separation between related/unrelated sentence pairs was +0.05, vs +0.49 for `mxbai-embed-large`) — RAG lookups silently returned nothing relevant even though documents indexed without error. `mxbai-embed-large` has a 512-token context, so `EMBEDDING_MODEL_MAX_CHUNK_LENGTH` in `compose.yaml` must stay at or below that or embedding calls fail silently (workspace stays empty, upload still reports success).

### VRAM budget — read before touching env vars or Modelfiles

GPU has 24467 MiB; ~22.4 GiB usable by Ollama. `code-fast` (18 GB loaded) + `task-tiny` (2.3 GB) + `mxbai-embed-large` (0.6 GB) = 20.9 GB, which is why all three can be loaded together (`OLLAMA_MAX_LOADED_MODELS=3`). `code-quality` (19.7k MiB used on the card when loaded alone at 32k context, desktop included) also fits alongside `task-tiny` and the embedder (measured 23030 of 24467 MiB, all 100% GPU: little room left, re-measure before raising `num_ctx`); it can't share the GPU with `code-fast`, so switching between the two evicts one — expected, not a bug.

**Never add `PARAMETER num_gpu` to a Modelfile.** Forcing it makes Ollama report 100% GPU while the driver silently pages the excess to host RAM over PCIe under WSL2 — measured cost is 22.8 tok/s instead of ~49, and the runner wedges in `Stopping...` until the container is restarted. Let Ollama compute the fit itself.

`ollama ps` and `/api/ps` under-report the size of some new architectures (2.6 GB for `code-quality`, which really uses about 19 GiB). Trust `nvidia-smi` / `vram_mib` in `summary.json`.

Every tier now runs 100% on GPU. The previous `code-quality` (`qwen3.6:35b-a3b`) ran with 2 of 41 layers in system RAM on Ollama 0.18.2; that ended with the 0.34.3 update plus a republished, smaller build of the model — see `benchmarks/history.md` (2026-09-23) for the numbers. If a future candidate only fits partially, it has to beat a fully-resident one on measured speed *and* score to be worth it.

### `.env` is required and never committed

`compose.yaml` reads `WEBUI_SECRET_KEY` from `.env` and fails fast (`missing .env`) if absent. This key signs Open WebUI's session JWTs; without a pinned value, every `docker compose down` invalidates browser sessions on restart (symptom: UI hangs forever on a prompt, API calls return 401). Generate it once:

```bash
echo "WEBUI_SECRET_KEY=$(openssl rand -hex 32)" > .env
chmod 600 .env
```

Some Open WebUI settings (`TASK_MODEL`, `RAG_EMBEDDING_ENGINE`, `RAG_EMBEDDING_MODEL`) are `PersistentConfig`: once changed through the admin UI they're stored in `webui.db` and the env var in `compose.yaml` is ignored from then on. Keep those settings in `compose.yaml` only — don't change them through the UI.

### Devcontainer host-Docker binding

`.devcontainer/devcontainer.json` mounts the workspace at its literal host path (`workspaceMount` = `${localWorkspaceFolder}` on both sides), not the default `/workspaces/<name>`. This is required because `docker compose` inside the container drives the **host** Docker daemon (docker-outside-of-docker), and that daemon resolves `compose.yaml`'s relative bind mount (`./modelfiles`) against the host filesystem. Do not change this mount to the default target — it will silently break the `./modelfiles` bind mount and `ollama create` will fail on a missing file.
