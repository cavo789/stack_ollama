# Model review history

One section per `/review_modelfiles` run, **newest first**. This file is the
memory of the review loop: what was measured, what changed and how, what it
gained — and just as important, what was rejected and why, so the next review
doesn't redo it.

How the numbers are produced (all on this machine: RTX PRO 4000 Blackwell
24 GB, WSL2, 47 GB RAM):

- `.claude/scripts/bench.sh` — each model alone on the GPU, q8_0 KV cache,
  warm-up outside the numbers, fixed seeds, the frozen prompts in `prompts/`.
  `04-code` runs on 3 seeds (/39) because one sample is too noisy.
- `.claude/scripts/grade.sh` — mechanical scoring, 5 points per prompt,
  against `prompts/RUBRICS.md`. `design~` is a keyword heuristic; Claude's
  own reading overrides it and the overrides are listed per review.
- `GPU %` is `ollama ps`'s split at load → after the last prompt. Anything
  under 100 means layers in system RAM.
- Raw answers live in `runs/<date>_ollama-<version>/` (git-ignored, local only).

---

## 2026-09-23 — first review

- **Ollama 0.18.2 → 0.34.3** (the `:latest` image had not been pulled for 188 days)
- **Open WebUI** image 180 days old → current · **AnythingLLM** 47 days old → current
- **code-quality: `qwen3.6:35b-a3b` → `qwen3.8:27b-mtp-q4_K_M`**, `num_ctx` 16384 → 32768
- code-fast, task-tiny, mxbai-embed-large: unchanged
- Base model `qwen3.6:35b-a3b` had been republished upstream (23 → 22 GB); re-pulled before benchmarking
- Tooling created: `.claude/scripts/`, `benchmarks/`, `/review_modelfiles`
- **Next review due: 2026-11-04**

### What changed and how

1. **Updated the whole stack first.** `update_stack.sh` tagged rollback images
   (`ollama/ollama:rollback-0.18.2`, `…:rollback-20260923` for the other two),
   copied Open WebUI's data volume to `local-ai-stack_open-webui_data_backup-20260923`,
   pulled, restarted. Open WebUI ran its DB migrations cleanly; sessions survived.
2. **The update alone removed the RAM spill.** Same `qwen3.6:35b-a3b` model:
   on 0.18.2 it loaded at 25.2 GB, 87 % GPU, 48.5 tok/s; on 0.34.3 (with the
   republished build) 20.5 GB, **100 % GPU, 150 tok/s** — 3× faster, no config change.
3. **Then replaced the model anyway.** Four candidates were benchmarked
   (below). `qwen3.8:27b-mtp` ties the others on our suite but is far ahead on
   published coding benchmarks (SWE-bench Pro 61.7 vs 49.5 for qwen3.6-35B-A3B,
   LiveCodeBench v6 90.3), thinks 3× less, and is small enough to share the
   GPU with task-tiny and the embedder. It **requires Ollama ≥ 0.32.12** — it
   could not have run before the update.
4. **Context 16k → 32k** for code-quality: +0.7 GB, still 100 % GPU with
   task-tiny + embedder loaded (22.9 of 24.4 GiB used).

### Gains

`code-quality`, before vs after — prompts 01–06, seed 42 only, so both runs
cover exactly the same work:

| | Before (0.18.2, qwen3.6:35b-a3b) | After (0.34.3, qwen3.8:27b-mtp) | Change |
|---|---|---|---|
| Loaded size | 25.2 GB | 16.2 GB (at 2× the context) | **−9 GB** |
| GPU residency | 87 % (2 of 41 layers in RAM) | 100 % | **no RAM spill** |
| Can share GPU with task-tiny + embedder | no — evicts them | yes | RAG/titles stay loaded |
| Total time, prompts 01–06 | 437 s | 122 s | **3.6× faster** |
| Tokens generated (mostly thinking) | 21 574 | 6 371 | 3.4× fewer |
| Generation speed | 48.5 tok/s | 58 tok/s | +20 % |
| Hard code test (`04-code`, seed 42) | 3/13 | 13/13 | |
| Hard code test, 3 seeds | — | 38/39 | |
| Context window | 16 384 | 32 768 | 2× |

`code-fast` — same model, Ollama update only:

| | 0.18.2 | 0.34.3 | Change |
|---|---|---|---|
| Generation | 131.9 tok/s | 140.8 tok/s | +7 % |
| Prefill (6k-token prompt) | 2 599 tok/s | 3 149 tok/s | +21 % |
| Loaded size | 18.2 GB | 18.0 GB | |

Disk:

| | Before | After |
|---|---|---|
| Base models behind the 4 tiers | 43.6 GB (qwen3-coder 18 + qwen3.6 23 + qwen2.5-coder 1.9 + mxbai 0.7) | 37.6 GB (qwen3.8 17 replaces qwen3.6) — once `qwen3.6:35b-a3b` is removed |
| Ollama image | 6.01 GB | 5.46 GB |

### Full results (grade.sh)

| Model | Ollama | Size GB | GPU % | gen tok/s | prefill tok/s | tokens | wall s | commit | bug | design~ | code | review | longctx | questions-fr | **total** |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| code-fast | 0.18.2 | 18.2 | 100→100 | 131.9 | 2599 | 1665 | 16 | 4 | 4 | 5 | 4 (12/13) | 4 | 5 | – | **26**/30 |
| code-quality (qwen3.6) | 0.18.2 | 25.2 | 87→87 | 48.5 | 1486 | 21574 | 437 | 4 | 4 | 5 | 1 (3/13) | 5 | 5 | – | **24**/30 |
| code-fast | 0.34.3 | 18 | 100→100 | 140.8 | 3149 | 3586 | 28 | 4 | 4 | 5 | 3 (31/39) | 4 | 5 | 5 | **30**/35 |
| code-quality (qwen3.6) | 0.34.3 | 20.5 | 100→100 | 150.4 | 2471 | 48336 | 312 | 5 | 5 | 5 | 3 (28/39) | 5 | 5 | 5 | **33**/35 |
| code-quality (qwen3.6), think off | 0.34.3 | 20.5 | 100→100 | 160.6 | 2522 | 5603 | 41 | 5 | 5 | 4 | 4 (38/39) | 4 | 5 | 5 | **32**/35 |
| **code-quality (qwen3.8, built, ctx 32k)** | 0.34.3 | 16.2 | 100→100 | 58 | 1028 | 14235 | 261 | 4 | 5 | 4 | 4 (38/39) | 5 | 5 | 5 | **32**/35 |
| qwen3.8:27b-mtp, quality | 0.34.3 | 16.1 | 100→100 | 56.9 | 1003 | 14235 | 253 | 4 | 5 | 4 | 4 (38/39) | 5 | 5 | 5 | **32**/35 |
| qwen3.8:27b-mtp, quality, think off | 0.34.3 | 16.1 | 100→100 | 59.9 | 1029 | 4183 | 85 | 5 | 4 | 3 | 4 (35/39) | 5 | 5 | 5 | **31**/35 |
| laguna-xs-2.1, quality | 0.34.3 | 18.9 | 100→100 | 114.4 | 2625 | 25275 | 216 | 5 | 4 | 5 | 4 (38/39) | 5 | 5 | 5 | **33**/35 |
| laguna-xs-2.1, fast, think off | 0.34.3 | 18.9 | 100→100 | 152.3 | 2776 | 3717 | 28 | 4 | 4 | 5 | 4 (35/39) | 5 | 5 | 5 | **32**/35 |
| north-mini-code-1.0, quality | 0.34.3 | 17.6 | 100→100 | 116.8 | 3103 | 38279 | 333 | 4 | 2 | 5 | 3 (24/39) | 4 | 5 | 5 | **28**/35 |
| north-mini-code-1.0, fast, think off | 0.34.3 | 17.6 | 100→100 | 144.2 | 3198 | 3874 | 32 | 2 | 4 | 3 | 2 (22/39) | 1 | 5 | 5 | **22**/35 |
| task-tiny | 0.34.3 | 2.3 | 100→100 | 174.5 | 9169 | 3154 | 17 | 3 | 0 | 1 | 2 (18/39) | 1 | 5 | 0 | **12**/35 |

The 0.18.2 rows predate prompt 07 and the 3-seed code test (`/30`, `N/13`).
The built code-quality row matches the raw candidate token for token: the
Modelfile changes nothing but SYSTEM and context.

**Design overrides** (Claude's reading of `03-design` vs the keyword score):
code-fast **2** (generic, no downside of a shared store, ends with a
hallucinated "Commit message" line — system-prompt leak) · qwen3.6 **4**
(solid, misses latency/SPOF of the store) · qwen3.8 **4** (the most concrete
answer, but 317 words for a 250 limit) · laguna **5** (complete, 228 words).
With overrides the top is a tie: laguna 33, qwen3.6 32, qwen3.8 32.

### Decisions

- **code-quality → qwen3.8:27b-mtp-q4_K_M.** Our suite can't separate the
  top three (ceiling), so the tie-breakers were: public coding benchmarks
  (clearly ahead), footprint (17 GB, measured to coexist with task-tiny + embedder;
  laguna would sit at the edge at 21.8 GB — untested — and qwen3.6 exceeds the budget),
  and reasoning efficiency (14k tokens vs 25k laguna / 48k qwen3.6).
  Cost: slower per token (58 vs 114–150 tok/s), visible on long streamed answers.
- **code-fast: kept (qwen3-coder:30b).** laguna with thinking off scored 32 vs 30,
  but a Modelfile **cannot disable thinking** (`PARAMETER think` is rejected), and
  Open WebUI / AnythingLLM don't send `think: false` by default — laguna would think in both.
  The fast tier must be natively non-thinking; no newer non-thinking coder turned up in this review.
- **task-tiny: kept.** Fine for its job (titles/tags, ~50 tokens). No ≤ 3 GB
  candidate with a clear gain. See the truncation warning below.
- **mxbai-embed-large: kept.** Changing the embedder means re-indexing every
  AnythingLLM workspace; worth a look next time (newer embedders exist).

### Rejected candidates

- `laguna-xs-2.1` (33B-A3B MoE, 18.9 GB) — best score with overrides (33) and
  fastest thinker (216 s), but public benchmarks below both Qwens (SWE-bench Pro
  47.6) and 2.7 GB more VRAM than qwen3.8, so it can't coexist as comfortably.
  Strongest runner-up: re-check next review (removed locally, re-pull needed).
- `north-mini-code-1.0` (30B-A3B MoE) — 24/39 and 22/39 on code (one seed 0/13), weakest review answers.
- `nemotron-3.5-lightning:30b-a3b` — 23.7 GB of weights, spills to RAM (check_fit).
- `glm-5.3-flash`, `qwen3.8-flash-next` — cloud-only / MLX-only, no GGUF weights.

### Use-case notes

**`questions` script of the Docusaurus blog** (8–12 questions per post; mirrored
by prompt `07-questions-fr`, a real 5.2k-token post):

| Setup | Time | Result |
|---|---|---|
| Before: code-quality (qwen3.6, thinking) on 0.18.2, as reported | 120–150 s | FR questions |
| code-quality (qwen3.6, thinking) on 0.34.3 | 15 s | 10 good FR questions |
| code-quality now (qwen3.8, thinking) | 27 s | 12 good FR questions |
| code-quality now, `"think": false` | 13 s | 12 good FR questions |
| **code-fast** | **4 s** | 12 good FR questions, slightly more generic |
| task-tiny, `num_ctx 4096` (current EN setup) | 2 s | **wrong task**: the post was cut to 2 050 of 5 217 tokens, instruction included — it wrote a summary |

Recommendation: use `code-fast` for both languages. It's already resident (no
model swap), non-thinking, has a 16k context, and writes correct French. If
you want code-quality's depth, send `"think": false` in the API call. Stop
using task-tiny for posts: its 4k context silently truncates long ones.

### Cleanup (done, after checking nothing referenced them)

Checked first: no reference in `compose.yaml`, `modelfiles/`, Open WebUI's
config tables or AnythingLLM's database (only old chat history and model
catalogues mention these names).

| Removed | Freed |
|---|---|
| Models `qwen3.6:35b-a3b`, `laguna-xs-2.1`, `north-mini-code-1.0`, `all-minilm` | 57 GiB (Ollama store 93 → 36 GiB) |
| Rollback images `ollama:rollback-0.18.2`, `open-webui:rollback-20260923`, `anythingllm:rollback-20260923` | 14 GB |
| Volume `local-ai-stack_open-webui_data_backup-20260923` | 1 GB |

**~72 GB freed in total.** Going back is still possible for the images
(`ollama/ollama:0.18.2` etc. are version tags on the registry) but no longer
for Open WebUI's pre-migration database. laguna-xs-2.1 has to be re-pulled
(20 GB) if the next review wants to re-check it.

### Method changes during this review

- The first grader was too literal: it required the word `ceil` (qwen3.8 used
  the equally correct `intdiv($total + $perPage - 1, $perPage)`), counted code
  blocks as verbosity, missed "`grep` exits 1" because of backticks, and gave
  4/5 to questions written in English. All fixed in `grade.sh` + `RUBRICS.md`.
- `04-code` moved from 1 to 3 seeds after the same model scored 12/13, 6/13
  and 13/13 on three runs. Answers are not bit-identical run to run on GPU.
- A warm-up request was added: the first request after a load cost 22 s.

<!--
Template for the next section (copy above the previous review):

## YYYY-MM-DD — <one-line summary>

- Ollama X → Y · images updated: … · base models republished: …
- Tier changes: …
- **Next review due: YYYY-MM-DD**

### What changed and how
### Gains            (before vs after, same prompts/seeds — say which)
### Full results (grade.sh)
Design overrides: …
### Decisions        (per tier, with the reason)
### Rejected candidates
### Use-case notes   (anything measured for a real workflow)
### Cleanup
### Method changes during this review
-->
