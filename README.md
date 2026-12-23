# Local AI Stack

Ollama + Open WebUI, tuned for a single 24 GB GPU (RTX PRO 4000 Blackwell).

## Quick start

```bash
./start.sh
```

Then open http://localhost:4000/.

`start.sh` brings the stack up, waits for Ollama to pass its healthcheck, and rebuilds the three custom models from `modelfiles/`. It is idempotent: rebuilding only rewrites manifests, weight blobs are reused by digest.

## Which model I use

| Model | Base model (`FROM`) | What I use it for | Typical latency |
| --- | --- | --- | --- |
| code-fast | `qwen3-coder:30b` | Commit messages, quick code review, regex, renaming, "how do I…", anything where I already know what I want | 0.3 – 6 s |
| code-quality | `muse-glimmer-1.5:30b-q4_K` | Architecture decisions, non-obvious bugs, design trade-offs — when I need the model to actually reason | 10 s – 3 min |
| task-tiny | `qwen2.5-coder:3b` | I never pick it myself: Open WebUI uses it to generate chat titles and tags. | instant |
| mxbai-embed-large | `mxbai-embed-large` (pulled directly, no Modelfile) | I never pick it myself: used for RAG document embeddings. | — |

The base models are the `FROM` lines in `modelfiles/`; this table is kept in sync by `/review_modelfiles`.

**Last model review: 2026-12-23** · next due: 2027-02-03 (details in [`benchmarks/history.md`](benchmarks/history.md)).

### My rule of thumb: `code-fast` by default.

I switch to `code-quality` only when the question genuinely needs thinking. `code-fast` answers most of my day-to-day
questions before I finish reading them; code-quality reasons first, which costs 10 s – 3 min depending on the question.

In my scripts that call the API, I choose the reasoning effort per request. With `"think": false` (same result as `"low"`),
`code-quality` answers in a few seconds and still scored 39/39 on the hardest code test. For a hard question, I leave
`think` out: the model then uses its default, `xhigh`, which is slower but reasons in depth (see `benchmarks/history.md`).

## Measured performance

All numbers measured on this machine (Ollama 0.40.25), warm, with `.claude/scripts/bench.sh`. Full tables and history: [`benchmarks/history.md`](benchmarks/history.md).

| Task | Model | Result |
| --- | --- | --- |
| One-line commit message | `code-fast` | 0.2 s, ~148 tok/s |
| 12 French questions from a 5k-token blog post | `code-fast` | 4 s |
| Code review of a PHP function (with reasoning) | `code-quality` | 38 s, ~76 tok/s |
| Same review, `"think": false` | `code-quality` | 7 s |
| Hard Bash function from spec (with reasoning) | `code-quality` | 82 – 181 s |
| Same function, `"think": false` | `code-quality` | 13 – 17 s |

Cold start adds 4 – 10 s while the weights are read from disk. With **OLLAMA_KEEP_ALIVE=-1**, models are never unloaded on idle, so this only happens once per container start.

> Trade-off: `-1` keeps `code-fast` + `task-tiny` + `mxbai-embed-large` permanently resident (~21 GB of the 22.4 GB budget). Fine on a single-user dev machine, but leaves almost no VRAM for anything else GPU-related — under WSL2 the GPU is shared with the Windows host, not partitioned, so other CUDA workloads (another container, NVENC encoding, local training/inference) will contend for the same pool while the stack is running.

## VRAM budget

The GPU has 24467 MiB; the desktop takes ~500 MiB, leaving Ollama 22.4 GiB.

| Loaded together | Size |
| --- | --- |
| code-fast | 18 GB |
| task-tiny | 2.3 GB |
| mxbai-embed-large | 0.6 GB |
| Total | **20.9 GB** |

**OLLAMA_MAX_LOADED_MODELS=3** lets those three coexist, so a RAG query never evicts the chat model. `code-quality` (about 19 GB of VRAM at its 32k context) also coexists with task-tiny and the embedder, but not with code-fast — Ollama evicts code-fast when I select it. That is expected.

Every model runs 100% on the GPU (`ollama ps` → `PROCESSOR 100% GPU`). For `code-quality`, the `SIZE` column is wrong (2.6 GB): use `vram` for the real figure. Before the 2026-09-23 review, code-quality ran 13%/87% CPU/GPU; see the history for how that went away.

## Never add `num_gpu`

Forcing `PARAMETER num_gpu 999` makes Ollama report a triumphant `100% GPU` while the driver silently pages the excess to host RAM over PCIe under WSL2. Measured cost (on the previous code-quality model): **22.8 tok/s** instead of 49, and the runner wedges in `Stopping...` until the container is restarted. Let Ollama compute the fit.

## Changing a model

I edit the relevant file in `modelfiles/`, then run `./start.sh`. To swap the base model of a tier, I change only its `FROM` line — the `code-fast` / `code-quality` names describe the role, not the underlying model, so they stay accurate.

### Is there a better model now? (`/review_modelfiles`)

Every ~6 weeks, I run `/review_modelfiles` in Claude Code. It updates Ollama, looks for newer registry models that fit the GPU **without spilling into system RAM**, benchmarks them against the current tiers on this machine, and proposes `FROM` changes. The steps are plain scripts I can also run by hand:

```bash
.claude/scripts/check_updates.sh                 # Ollama/images/base models outdated? (read-only)
.claude/scripts/update_stack.sh                  # pull every compose service with a newer image
.claude/scripts/check_fit.sh qwen3.8:27b         # fits the GPU? (no download)
.claude/scripts/bench.sh --tier fast --think off <model>   # measure on this GPU
.claude/scripts/grade.sh benchmarks/runs/<run>   # score the answers (5 pts per prompt)
```

Results and decisions are kept in [`benchmarks/history.md`](benchmarks/history.md); the dev container's `welcome` reminds me when the next review is due.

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
| `review_models [check]` | When the last model review ran, when the next is due, what it changed; `check` lists what is outdated (read-only) |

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
  quality.Modelfile     # -> code-quality  (from muse-glimmer-1.5:30b-q4_K)
  task.Modelfile        # -> task-tiny     (from qwen2.5-coder:3b)
.claude/scripts/         # model review: check_updates, check_fit, bench, grade
benchmarks/              # frozen prompts + rubrics, history.md (review log)
.devcontainer/           # VS Code dev container + shell cheatsheet (welcome, chat, webui_logs, ...)
```
