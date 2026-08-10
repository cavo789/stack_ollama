# Local AI Stack

Ollama + Open WebUI, tuned for a single 24 GB GPU (RTX PRO 4000 Blackwell).

## Quick start

```bash
./start.sh
```

Then open http://localhost:4000/.

`start.sh` brings the stack up, waits for Ollama to pass its healthcheck, and rebuilds the three custom models from `modelfiles/`. It is idempotent: rebuilding only rewrites manifests, weight blobs are reused by digest.

## Which model to use

| Model | Use it for | Typical latency |
| --- | --- | --- |
| code-fast | Commit messages, quick code review, regex, renaming, "how do I…", anything where you already know what you want | 0.2 – 1 s |
| code-quality | Architecture decisions, non-obvious bugs, design trade-offs, anything that needs the model to actually reason | 60 – 90 s |
| task-tiny | Never pick this manually. Open WebUI uses it to generate chat titles and tags. | instant |
| mxbai-embed-large | Never pick this manually. Used for RAG document embeddings. | — |

### Rule of thumb: default to `code-fast`.

Switch to `code-quality` only when the question genuinely needs thinking. `code-fast` answers most day-to-day questions
before you finish reading them; code-quality will spend a minute reasoning about a one-line function if you let it.

## Measured performance

All numbers measured on this machine, warm (model already loaded).

| Task | Model | Result |
| --- | --- | --- |
| One-line commit message | `code-fast` | 0.20 s, 150 tok/s |
| "Who are you?" | `code-fast` | 0.75 s, 143 tok/s |
| Full code review of a function | `code-quality` | ~80 s, 49.9 tok/s |

Cold start adds 5 – 7 s while the weights are read from disk. With **OLLAMA_KEEP_ALIVE=-1**, models are never unloaded on idle, so this only happens once per container start.

> Trade-off: `-1` keeps `code-fast` + `task-tiny` + `mxbai-embed-large` permanently resident (~22.0 GB of the 22.4 GB budget). Fine on a single-user dev machine, but leaves almost no VRAM for anything else GPU-related — under WSL2 the GPU is shared with the Windows host, not partitioned, so other CUDA workloads (another container, NVENC encoding, local training/inference) will contend for the same pool while the stack is running.

## VRAM budget

The GPU has 24467 MiB; the desktop takes ~500 MiB, leaving Ollama 22.4 GiB.

| Loaded together | Size |
| --- | --- |
| code-fast | 19 GB |
| task-tiny | 2.3 GB |
| mxbai-embed-large | 0.7 GB |
| Total | **22.0 GB** |

**OLLAMA_MAX_LOADED_MODELS=3** lets those three coexist, so a RAG query never evicts the chat model. code-quality (27 GB loaded) cannot share the GPU with anything — Ollama evicts the others when you select it. That is expected.

## Why code-quality shows 13%/87% CPU/GPU

`qwen3.6:35b-a3b` needs 25.5 GiB in Q4_K_M and only 22.4 GiB are available, so Ollama keeps 2 layers of 41 in system RAM. **This is not a problem to fix.**

The alternative was `qwen3.6:27b` (17 GB, fits 100% on the GPU). It was measured head-to-head on the same prompt and lost:

| | qwen3.6:27b (dense) | code-quality (35B-A3B MoE) |
| GPU residency | 100% | 87% |
| Throughput | 27.6 tok/s | **49.9 tok/s** |
| Generation time | 92 s | **80 s** |

A Mixture-of-Experts model activates ~3B of its 36B parameters per token, which buys far more than the two CPU layers cost. Reducing `num_ctx` does not help — the weights are what overflow, not the KV cache.

## Never add `num_gpu`

Forcing `PARAMETER num_gpu 999` makes Ollama report a triumphant `100% GPU` while the driver silently pages the excess to host RAM over PCIe under WSL2. Measured cost: **22.8 tok/s** instead of 49, and the runner wedges in `Stopping...` until the container is restarted. Let Ollama compute the fit.

## Changing a model

Edit the relevant file in `modelfiles/`, then run `./start.sh`. To swap the base model of a tier, change only its `FROM` line — the `code-fast` / `code-quality` names describe the role, not the underlying model, so they stay accurate.

## Working inside the dev container

Opening this repo in the dev container (`.devcontainer/`) sources a small shell cheatsheet — run `welcome` any time to reprint it.

| Command | What it does |
| --- | --- |
| `list_tags` | Every model Ollama knows about, from `/api/tags` |
| `list_loaded` | What's currently in VRAM and its CPU/GPU split (`ollama ps`) |
| `watch_loaded` | Same as above, live-refreshing every 1s (Ctrl+C to exit) |
| `vram` | GPU memory usage and utilization (`nvidia-smi`) |
| `chat [fast\|quality\|<model>]` | Interactive `ollama run` session; resolves the name locally first so a typo can't trigger a multi-GB pull |
| `logs [n]` | Last *n* Ollama API request lines |
| `webui_status` | Checks Open WebUI is reachable and prints its URL |
| `webui_logs [n]` | Last *n* Open WebUI log lines; auto-flags a regenerated `WEBUI_SECRET_KEY` |

## First run: create `.env`

The stack will not start without it. `compose.yaml` reads `WEBUI_SECRET_KEY` from a `.env` file sitting next to it, and fails fast with `missing .env` if the
variable is absent.

```bash
echo "WEBUI_SECRET_KEY=$(openssl rand -hex 32)" > .env
chmod 600 .env
```

Open WebUI signs its session tokens (JWT) with this key. When it is not set, a new random key is generated **every time the container is recreated** — so every `docker compose down` invalidates the token stored in your browser. The symptom is misleading: the interface does not say you are logged out, it just spins forever on your prompt while every API call returns `401` and Ollama never receives anything.

Pinning the key once makes sessions survive any number of restarts.

- Generate it **once**. Changing the value logs everyone out one final time.
- Never commit it — add `.env` to your `.gitignore`.
- Keep the value out of `compose.yaml` itself, so the file stays safe to copy, paste and publish.


## Troubleshooting

**Open WebUI hangs forever on a prompt, Ollama shows nothing loaded.**

You are logged out, not slow — see [First run: create `.env`](#first-run-create-env). In the dev container, run `webui_logs`; it flags this automatically. Otherwise: `docker logs open-webui | head -3` — if it says `Generating WEBUI_SECRET_KEY`, a new key was created and your browser token is dead.

**Reading `ollama ps`.**

`SIZE` is the loaded footprint (weights + KV cache + buffers), always larger than the disk size in `ollama list`. `PROCESSOR` is the honest split — trust it over
any assumption. In the dev container, `watch_loaded` gives a live-refreshing view instead of re-running `list_loaded` by hand.

** Open WebUI settings that ignore `compose.yaml`.

`TASK_MODEL`, `RAG_EMBEDDING_ENGINE` and `RAG_EMBEDDING_MODEL` are *PersistentConfig*: once changed through the admin UI they are stored in `webui.db` and the environment variable is ignored from then on. Keep them in `compose.yaml` only.

## Files

```bash
compose.yaml            # the stack
.env                    # WEBUI_SECRET_KEY (not versioned)
start.sh                # up + rebuild models
modelfiles/
  fast.Modelfile        # -> code-fast     (from qwen3-coder:30b)
  quality.Modelfile     # -> code-quality  (from qwen3.6:35b-a3b)
  task.Modelfile        # -> task-tiny     (from qwen2.5-coder:3b)
.devcontainer/           # VS Code dev container + shell cheatsheet (welcome, chat, webui_logs, ...)
```