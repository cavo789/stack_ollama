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

## 2026-12-30 — Ollama 0.40.26, tiers unchanged

- **Ollama 0.40.25 → 0.40.26** · AnythingLLM image updated · Open WebUI already current · no base model republished
- Tier changes: **none** — code-fast, code-quality, task-tiny, mxbai-embed-large all kept
- Candidates benchmarked: **none** (one shortlisted, abandoned by the user, see Rejected)
- **Next review due: 2027-02-10**

### What changed and how

1. **Updated the stack**, one week after the last review. Rollback images
   `ollama/ollama:rollback-20261230` and `mintplexlabs/anythingllm:rollback-20261230`,
   volume backup `local-ai-stack_anythingllm_storage_backup-20261230`. All three
   services healthy, no `Generating WEBUI_SECRET_KEY`.
2. **0.40.26 announces more reliable tool calling with Muse Glimmer** (release notes),
   i.e. for `code-quality`. Not tested here: the suite has no tool-calling prompt.
3. **code-quality is also used for EN→FR translation** (stated by the user): a
   candidate for this tier must handle French well, not only code.

### Gains (Ollama update only — same models, prompts and seeds)

| | 0.40.25 | 0.40.26 |
|---|---|---|
| code-fast generation | 147.8 tok/s | 158 tok/s (+7 %) |
| code-quality generation (ctx 32k) | 75.3 tok/s | 76.5 tok/s |
| code-quality total wall | 593 s | 550 s (fewer tokens: 41.2k vs 43.8k) |
| code-quality VRAM, alone | 19 686 MiB | 19 888 MiB |
| code-quality + task-tiny + embedder | 22 913 – 23 030 MiB | 23 069 MiB, all 100 % GPU |

No regression. A model download ran during part of the code-quality baseline, so
its speed may be slightly underestimated.

### Full results (grade.sh)

| Model | Ollama | Size GB | GPU % | gen tok/s | prefill tok/s | tokens | wall s | commit | bug | design~ | code | review | longctx | questions-fr | **total** |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| code-fast | 0.40.26 | 18 | 100→100 | 158 | 4392 | 3760 | 27 | 4 | 4 | 5 | 2 (23/39) | 4 | 5 | 5 | **29**/35 |
| code-quality (ctx 32k) | 0.40.26 | 2.6 | 100→100 | 76.5 | 1384 | 41245 | 550 | 4 | 5 | 5 | 5 (39/39) | 5 | 5 | 5 | **34**/35 |

**Design overrides:** code-fast **2** (same answer, word for word, as on 2026-12-23) ·
code-quality **5** (agrees with the keyword score). With overrides: **code-quality 34**,
code-fast 26. The extra point for code-quality vs last week is within noise.

**Translation check** (EN→FR, `"think": false`, temperature 0, ctx 32k, one run): the
full blog post in 63 s and a short idiomatic text in 7 s, with every heading, URL,
inline code, code block and admonition kept. The French reads well, with a few
calques ("rapide et sale", "ne reviendra pas vous mordre"). Watch out:
in-page anchors (`#the-result`) are kept as is while the headings are translated,
so they no longer match and must be fixed by hand.

### Decisions

- **code-quality, code-fast: kept.** Nothing new to compare them with; no new
  non-thinking coder for code-fast.
- **task-tiny, mxbai-embed-large: kept.** Not benchmarked.

### Rejected candidates

- `batiai/nemotron-cascade-3:iq4` (community build of NVIDIA Nemotron-Labs-Cascade-3
  30B-A3B; 16.7 GiB, fits per `check_fit.sh`; NVIDIA reports SWE-bench Verified 75.7) —
  **never benchmarked**. Download stopped by the user because French isn't a
  documented language: the build lists only Korean and English, and a search of
  NVIDIA's card found no mention of French. Reconsider if a build with documented
  French support appears.
- `brnpistone/muse-glimmer-1.5-30b-agentcoder-q4-k-m` — despite its name, fine-tuned on
  ~400 evidence-QA conversations, not on code; 19.4 GiB vs 16.2 for the base.
- `qwen4:35b-a3b` — still 34.4 GiB. `mistral-5-nano` (95B), `mistral-5-flash` (422B) — too large.
- `medgemma2`, `molmoweb2`, `molmo3`, `clef-2`, `d3.1-nano`, `nemotron-3.5-decision` —
  medical, vision or decision models, no coding benchmark.
- `inkling-2-small` — cloud-only. Other community uploads in the coder search
  (`godcoder-*`, `SG16-Brain`…) — no published benchmark.

Only the first page of each registry listing was read.

### Cleanup

Partial download of `nemotron-cascade-3` removed (asked by the user). Also removed, approved
by the user: images `*:rollback-20261223` (ollama, open-webui, anythingllm) and volumes
`local-ai-stack_open-webui_data_backup-20261223` (1.1 GB) and
`local-ai-stack_anythingllm_storage_backup-20261223` (0.5 GB).

Kept until the next review: the `20261230` rollback images and volume backup listed above.
Open WebUI has none, since its image didn't change in this review.

### Method changes during this review

- `check_fit.sh` accepts community models (`user/name:tag`); it used to look for
  everything under `library/` and answered "not on the registry".

---

## 2026-12-23 — Ollama 0.40.25, code-quality → muse-glimmer-1.5

- **Ollama 0.40.21 → 0.40.25** · Open WebUI and AnythingLLM images updated · no base model republished
- **code-quality: `qwen3.8:27b-mtp-q4_K_M` → `muse-glimmer-1.5:30b-q4_K`**, `num_ctx` still 32768
- code-fast, task-tiny, mxbai-embed-large: unchanged
- Candidates benchmarked: `muse-glimmer-1.5:30b-q4_K`, `inkling-2-mini:26b-a5b-iq4_NL`
- **Next review due: 2027-02-03**

### What changed and how

1. **Updated the whole stack** (this review ran early, 18 days after the last one).
   Rollback images `*:rollback-20261223` and volume backups `*_backup-20261223`
   created; all three services healthy, no `Generating WEBUI_SECRET_KEY`.
   The update itself changed nothing measurable (see Gains).
2. **code-quality now runs Meta's Muse Glimmer 1.5** (registry page updated
   2026-12-19; requires Ollama ≥ 0.40.25, so it needed today's update). It ships
   with its own draft model for speculative decoding: ~76 tok/s.
3. **Selection rule changed by the user:** quality counts more than speed unless
   a model is clearly too slow. Rule 3 in `SKILL.md` was updated accordingly.
4. **Usage:** mostly CLI functions (`ai-*`) and VS Code, rarely Open WebUI. API
   callers can set `think` per request, so a slow default effort is less of a problem.

### Gains

`code-quality`, before vs after — both on 0.40.25, same prompts and seeds, ctx 32k:

| | Before (qwen3.8:27b-mtp) | After, default effort (xhigh) | After, `"think": false` |
|---|---|---|---|
| Score with design overrides | 32/35 | **33/35** | **33/35** |
| Hard code test, 3 seeds | 31/39 | **39/39** | **39/39** |
| Total time, 01–07 | 256 s | 585 s (**2.3× slower**) | 83 s (3× faster) |
| Tokens | 17 728 | 43 791 | 5 713 |
| Generation speed | 73.3 tok/s | 76.3 tok/s | 79.7 tok/s |
| VRAM used on the card, alone | 19 090 MiB | 19 686 MiB | 19 763 MiB |
| With task-tiny + embedder | 22 548 MiB (0.40.21) | 22 913 – 23 030 MiB, all 100 % GPU | – |
| Disk | 17 GB | 19 GB | – |

Ollama update only: code-fast 145.8 → 147.8 tok/s, qwen3.8 72.5 → 73.3 tok/s,
same token counts and scores.

### Full results (grade.sh)

| Model | Ollama | Size GB | GPU % | gen tok/s | prefill tok/s | tokens | wall s | commit | bug | design~ | code | review | longctx | questions-fr | **total** |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| code-fast | 0.40.25 | 18 | 100→100 | 147.8 | 4337 | 3760 | 29 | 4 | 4 | 5 | 2 (23/39) | 4 | 5 | 5 | **29**/35 |
| code-quality before (qwen3.8, ctx 32k) | 0.40.25 | 15.8 | 100→100 | 73.3 | 1150 | 17728 | 256 | 5 | 5 | 2 | 3 (31/39) | 5 | 5 | 5 | **30**/35 |
| **code-quality (muse-glimmer, built, ctx 32k)** | 0.40.25 | 2.6 | 100→100 | 75.3 | 1309 | 43791 | 593 | 4 | 4 | 5 | 5 (39/39) | 5 | 5 | 5 | **33**/35 |
| inkling-2-mini_26b-a5b-iq4_NL, quality, ctx 32k | 0.40.25 | 1.6 | 100→100 | 91.1 | 1878 | 42970 | 481 | 5 | 5 | 4 | 5 (39/39) | 4 | 5 | 5 | **33**/35 |
| muse-glimmer-1.5_30b-q4_K, quality, ctx 32k | 0.40.25 | 2.6 | 100→100 | 76.3 | 1337 | 43791 | 585 | 4 | 4 | 5 | 5 (39/39) | 5 | 5 | 5 | **33**/35 |
| muse-glimmer-1.5_30b-q4_K, quality, think-low (ctx 32k) | 0.40.25 | 2.6 | 100→100 | 78.8 | 1325 | 5713 | 83 | 5 | 4 | 5 | 5 (39/39) | 4 | 5 | 5 | **33**/35 |
| muse-glimmer-1.5_30b-q4_K, quality, think-medium (ctx 32k) | 0.40.25 | 2.6 | 100→100 | 78.8 | 1328 | 11823 | 161 | 4 | 5 | 5 | 3 (29/39) | 5 | 5 | 5 | **32**/35 |
| muse-glimmer-1.5_30b-q4_K, quality, think-off (ctx 32k) | 0.40.25 | 2.6 | 100→100 | 79.7 | 1275 | 5713 | 83 | 5 | 4 | 5 | 5 (39/39) | 4 | 5 | 5 | **33**/35 |

`Size GB` is wrong for muse-glimmer and inkling (Ollama under-reports them):
use the VRAM figures above; inkling used 20 429 MiB alone.

**Design overrides** (Claude's reading of `03-design`): qwen3.8 **4** (concrete,
but 278 words for a 250 limit) · code-fast **2** (same answer, word for word, as on
2026-12-05: override carried over) · muse-glimmer **5**
(complete, 141 words) · inkling **4** (complete, 288 words).
With overrides: **muse-glimmer 33**, inkling 33, qwen3.8 32, code-fast 26.

**How solid is this?** The totals are within noise (1 point). The case rests on
`04-code` (39/39 at both default effort and `think: false`, vs 38 then 31 for
qwen3.8: this review and the previous one produced the same answers, so they
count as one measurement) and on published benchmarks. It isn't infallible: at `medium`, seed 43
wrote `$c1[i]` instead of `${c1[i]}` and scored 3/13 (a real bug, not a grader
misfire). In `02-bug` it also wrongly says `lastpipe` is interactive-only.

The built tier gives word-for-word the same answers as the raw model (593 s vs 585 s):
the Modelfile changes nothing but SYSTEM and context.

### Decisions

- **code-quality → muse-glimmer-1.5:30b-q4_K.** Best code score, 100 % GPU,
  coexists with task-tiny + embedder. Tie-breaker over inkling, which scored the
  same: published benchmarks (DeepSWE 74.1 on its model card, vs 42.2 noted for
  qwen3.8 last review) and 743 MiB less VRAM. Accepted cost: 2.3× the total time
  at default effort, up to 3 min on the hardest prompt.
- **code-fast: kept (qwen3-coder:30b).** Every new coder in the registry thinks
  by default. Worth considering later: muse-glimmer with `"think": false` beats it
  on code (39/39 vs 23/39) but takes 83 s instead of 29 s for the suite, and any
  caller that forgets `think: false` would get a slow xhigh answer.
- **task-tiny, mxbai-embed-large: kept.** Not benchmarked. `lfm3:1.7b` (1.0–1.7 GiB)
  is a possible task-tiny candidate for next time.

### Rejected candidates

- `inkling-2-mini:26b-a5b-iq4_NL` — registry page updated 2026-12-15. Went from
  3/39 to **39/39** on code since the last review, so its earlier rejection no
  longer holds on quality. Strong runner-up: 33/35, 481 s, 91 tok/s. Not chosen
  because it uses 20.4k MiB alone, which would leave almost nothing once
  task-tiny + embedder are loaded (co-residency not measured).
- `qwen4:35b-a3b-q4_K_M` — still 34.4 GiB of weights, no smaller tag. Not re-pulled.
- `flint-1.1` (22.5 GiB), `mistral-5-nano` (49.4 GiB) — spill to RAM (check_fit).
- `mimo-v2.6:9b`, `bonsai-2:27b-q2_0` — fit, not benchmarked: a 9B and a 2-bit
  quant, unlikely to beat the 30B class.
- `glm-5.4`, `ergo`, `hy4`, `inkling-2-small`, `kimi-k3.1-pro`, `minimax-m3.1-flash`,
  `beam`, `muse-spark-open` — cloud-only. `ripple-preview` (65B dense) — too large.

### Use-case notes

Thinking effort for `code-quality`, per API request:

| `think` | Suite total | Code | Score | Use |
|---|---|---|---|---|
| `false` | 83 s | 39/39 | 33/35 | everyday `ai-*` calls |
| `"low"` | 83 s | 39/39 | 33/35 | same answers as `false`, word for word |
| `"medium"` | 161 s | 29/39 | 32/35 | no measured benefit |
| omitted (`xhigh`) | 585 s | 39/39 | 33/35 | architecture, hard bugs |

On muse-glimmer, `false` doesn't switch reasoning off: it behaves like `"low"` and
still returns a few hundred characters of thinking. `code-fast` ignores `think`.

The `ai-*` zsh functions (`~/.zsh/fns/_ollama.zsh`) sent no `think`, so they would
have run at `xhigh`. They now default to `false`, with `OLLAMA_THINK` to raise it,
and fall back to `code-fast` instead of the raw `qwen3-coder:30b`.

`"high"` was not measured. A Modelfile still can't set it: `PARAMETER think` and
`PARAMETER reasoning_effort` are both rejected on 0.40.25. Open WebUI accepts a
per-model `think` parameter.

### Cleanup (done, approved by the user)

Checked first: nothing references them, and everything in the old volume backups
still exists in the live Open WebUI and AnythingLLM data.

| Removed | Freed |
|---|---|
| Models `qwen3.8:27b-mtp-q4_K_M` (17 GB), `inkling-2-mini:26b-a5b-iq4_NL` (19 GB) | 36 GB |
| Images `*:rollback-20261205` (ollama, open-webui, anythingllm) | 13.3 GB |
| Volumes `local-ai-stack_open-webui_data_backup-20261205`, `local-ai-stack_anythingllm_storage_backup-20261205` | 1.6 GB |

Kept until the next review: images `*:rollback-20261223` and volumes
`*_backup-20261223`. Going back to qwen3.8 means re-pulling it (17 GB).

### Method changes during this review

- `bench.sh --think` also accepts a level (`low|medium|high|xhigh|max`).
- When a tier changes the same day, its baseline folder must be renamed before
  benching the built tier, which has the same name (added to `SKILL.md`).
- `python3` added to the devcontainer. `README.md` now shows the last review date.

### Addendum 2026-12-30: translation (FR ↔ EN)

Not a full review: no tier changed, the next review date stays the same. Question:
is a dedicated translation model better than `code-quality` for blog posts?
**No: use `code-quality` with `"think": false`.**

One run per text on Ollama 0.40.25, temperature 0, seed 42, `num_ctx` 24576, output cap
14 000 tokens. Three Markdown texts: the full blog post from prompt `07` (EN→FR), and two
short texts full of idioms and DevOps jargon (EN→FR, FR→EN).

| Model | Post, wall s | gen tok/s | Headings kept | Inline code kept | URLs kept | Short texts, wall s | VRAM used |
|---|---|---|---|---|---|---|---|
| **code-quality, `think: false`** | **60** | 91.7 | **16/16** | **32/32** | **11/11** | 19 + 6 | 20 476 MiB |
| code-quality, default effort (xhigh) | 155 | 89.6 | cut off | 29/32 | 11/11 | 46 + 30 | 20 476 MiB |
| translategemma:12b | 93 | 59.2 | 13/16 | 19/32 | 9/11 | 14 + 6 | 10 536 MiB |

- **translategemma:12b silently dropped a whole section** of the post ("More Demos":
  3 headings, 2 images, the host/container port note) and still ended normally
  (`done_reason: stop`). It also translated `:::caution` to `:::attention` (breaks the
  Docusaurus admonition) and a frontmatter tag. Mistranslations: "usines à gaz" →
  "resource hogs", "recette" → "build process".
- **code-quality at default effort hit the 14 000-token cap** and returned a truncated post
  (`done_reason: length`): the thinking uses up the budget. Always send `"think": false`.
- code-quality left code comments in the source language: the prompt asked for unchanged
  code blocks.

**Limits of this test:** small sample, wording judged by Claude's reading, not by
`grade.sh`. translategemma got its official prompt, code-quality a more detailed one
(keep Markdown, slug, tags, code), which favours it. The two short texts and the raw
answers were not kept in the repo.

**Not tested** (downloads stopped by the user: about 1 h per 18 GB model on this connection):

- `Hy-MT3-30B-A3B` (Tencent, Apache 2.0, Q4_K_M 18.2 GiB): should fit alone, not verified.
  Tencent's own TransRubric average: 88.5, vs 75.9 for Gemma 4 31B. Not found in the Ollama
  registry; official GGUF at `hf.co/tencent/Hy-MT3-30B-A3B-GGUF`.
- `Hy-MT3-7B` (Q4_K_M 4.8 GiB): 86.1 on the same scale. The cheapest one to try next.
- `gemma4:31b-it-qat` (19.1 GiB) and `translategemma:27b` (17.7 GiB): fit according to
  `check_fit.sh`.

Cleanup: `translategemma:12b` (8.1 GB) and the partial downloads (8 GB) removed.

---

## 2026-12-05 — Ollama 0.40.21, tiers unchanged, Qwen4-35B-A3B rejected

- **Ollama 0.34.3 → 0.40.21** · Open WebUI and AnythingLLM images updated · no base model republished
- Tier changes: **none** — code-fast, code-quality, task-tiny, mxbai-embed-large all kept
- Candidates benchmarked: `qwen4:35b-a3b-q4_K_M` (asked for by the user), `inkling-2-mini`
- `bench.sh` fixed for Ollama 0.40 (see Method changes)
- **Next review due: 2027-01-16**

### What changed and how

1. **Updated the whole stack.** `update_stack.sh` tagged `ollama/ollama:rollback-20261205`,
   `open-webui:rollback-20261205`, `anythingllm:rollback-20261205`, and backed up
   `local-ai-stack_open-webui_data_backup-20261205` and
   `local-ai-stack_anythingllm_storage_backup-20261205`. All three services
   healthy; no `Generating WEBUI_SECRET_KEY` in the logs (sessions kept).
2. **The update sped up code-quality by 25 %** with no config change (58 → 72.5 tok/s).
   No regression anywhere.
3. **Qwen4-35B-A3B** (released 2 days before this review; a blog post claimed
   "18 GB of VRAM") was pulled and benchmarked. It doesn't fit: see Rejected.

### Gains (Ollama update only — same models, same prompts and seeds)

| | 0.34.3 | 0.40.21 | Change |
|---|---|---|---|
| code-fast generation | 140.8 tok/s | 145.8 tok/s | +4 % |
| code-fast prefill | 3 149 tok/s | 4 179 tok/s | +33 % |
| code-quality generation (ctx 32k) | 58 tok/s | 72.5 tok/s | **+25 %** |
| code-quality prefill | 1 028 tok/s | 1 169 tok/s | +14 % |
| code-quality total wall (01–07, 3 seeds) | 261 s | 258 s | same (more thinking tokens: 17.7k vs 14.2k) |
| code-quality + task-tiny + embedder | 22.9 GiB, all 100 % GPU | 22.0 GiB (22 548 MiB), all 100 % GPU | still coexist |

### Full results (grade.sh)

| Model | Ollama | Size GB | GPU % | gen tok/s | prefill tok/s | tokens | wall s | commit | bug | design~ | code | review | longctx | questions-fr | **total** |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| code-fast | 0.40.21 | 18 | 100→100 | 145.8 | 4179 | 3760 | 29 | 4 | 4 | 5 | 2 (23/39) | 4 | 5 | 5 | **29**/35 |
| code-quality (ctx 32k) | 0.40.21 | 15.7 | 100→100 | 72.5 | 1169 | 17728 | 258 | 5 | 5 | 2 | 3 (31/39) | 5 | 5 | 5 | **30**/35 |
| inkling-2-mini, quality | 0.40.21 | 1.6 ¹ | 100→100 | 80.8 | 1817 | 52297 | 658 | 3 | 5 | 4 | 0 (3/39) | 4 | 5 | 5 | **26**/35 |
| qwen4:35b-a3b-q4_K_M, quality, ctx 32k | 0.40.21 | 33.8 | **61→60** | 78.1 | 2762 | 89554 | **1154** | 4 | 5 | 4 | 2 (23/39) | 4 | 5 | 5 | **29**/35 |

¹ `/api/ps` reports 1.6 GB for inkling-2-mini on 0.40.21, while nvidia-smi
showed 20.6 GB used with it alone: the reported size is wrong for that
architecture. Trust `VRAM used` in `summary.json` for new architectures.

**Design overrides** (Claude's reading of `03-design` vs the keyword score):
code-fast **2** (generic, never names the shared store's downside, ends with a
hallucinated "Commit message" line again) · code-quality **4** (the most
concrete answer: php.ini lines, drain/deploy, Redis replica — but 278 words for
a 250 limit) · qwen4 **4** (complete and 229 words, but no SPOF/replication
for the store) · inkling-2-mini not read (eliminated on code).
With overrides: **code-quality 32**, qwen4 29, code-fast 26, inkling 26.

`04-code` per seed: code-fast 6 / 11 / 6 (was 31/39 last time — same model,
seed noise); code-quality 13 / 6 / 12 — seed 43 has a real bug (returns 1
whenever both versions have a pre-release, without comparing identifiers), not
a grader misfire; qwen4 0 / 13 / 10.

### Decisions

- **code-quality: kept (qwen3.8:27b-mtp-q4_K_M).** Best score (32), 100 % GPU,
  coexists with task-tiny + embedder, and now 25 % faster on 0.40.21.
- **code-fast: kept (qwen3-coder:30b).** No new natively non-thinking coder in
  the registry. Qwen4 and inkling-2-mini both think by default.
- **task-tiny, mxbai-embed-large: kept.** No candidate looked at.

### Rejected candidates

- `qwen4:35b-a3b-q4_K_M` — **doesn't fit, despite the "18 GB" in the blog post.**
  "35B-A3B" counts only the MoE: the GGUF also holds a 20B n-gram embedding
  table and a 2B MTP head, **56.4B parameters, 34.4 GiB of weights at Q4_K_M**
  (requires Ollama ≥ 0.40.21). The 18 GB claim matches the MoE part alone,
  with the n-gram table in system RAM. Measured here at ctx 32k:
  - 61 % GPU, 23.8 GB of VRAM used alone, so it would evict task-tiny + embedder;
  - generation is fine despite the split (78 tok/s, slightly faster than
    qwen3.8): the table in RAM is a lookup, not matmuls, so the "only the part
    in VRAM matters" reasoning holds for speed;
  - but it thinks far more: 89.5k tokens vs 17.7k, **1154 s total vs 258 s (4.5×)**.
    Seed 42 of `04-code` wrote 115 KB of thinking, filled the 32k context and
    returned an empty answer (0/13);
  - score 29 vs 32.
  Fails rules 1 (100 % GPU), 2 (score) and 3 (wall time ≤ 1.5×). Published
  benchmarks are much better than qwen3.8-27B (DeepSWE 61.8 vs 42.2, Terminal
  Bench 4.1 21.2 vs 5.6, NL2Repo 51.7 vs 42.3), so **re-check it next review**:
  a smaller official tag, or a lower thinking level via the API
  (`"think": "low"` — the model accepts false/low/medium/high/xhigh/max; a
  Modelfile can't set it, so Open WebUI would still get `high`).
- `inkling-2-mini` (26B MoE, 5.4B active, IQ4_NL, fits) — 3/39 on code: two
  seeds out of three hit the token cap while thinking (16k tokens, empty answer).
- `flint-1.1` (39.8B MoE) — 22.5 GiB of weights, spills (check_fit).
- `ripple-preview` (65B dense) — too large. `glm-5.4`, `hy4`, `inkling-2-small`,
  `kimi-k3.1-pro`, `minimax-m3.1-flash`, `beam`, `ergo`, `muse-spark-open` — cloud-only.
- `laguna-xs-2.1` — no new version since the 2026-09-23 rejection, not re-benched.

### Cleanup

| Removed | Freed |
|---|---|
| Models `qwen4:35b-a3b-q4_K_M`, `inkling-2-mini` | 55 GB |

Kept until the next review, so this update can still be rolled back:

| Kept | Size |
|---|---|
| Rollback images `*:rollback-20261205` (ollama 5.46, open-webui 4.56, anythingllm 3.28) | 13.3 GB |
| Volumes `local-ai-stack_open-webui_data_backup-20261205` (1.15 GB), `local-ai-stack_anythingllm_storage_backup-20261205` (0.45 GB) | 1.6 GB |

Qwen4 has to be re-pulled (36 GB) if the next review re-checks it. The
previous review's rollback images and volume backup were already removed on
2026-09-23.

### Method changes during this review

- **`bench.sh`: wait for the model in `/api/ps` after the load call.** On
  0.40.21 the load-only `/api/generate` can return before the runner is
  registered: the first baseline printed an empty size and GPU %, VRAM still at
  964 MiB, and crashed in `jq --argjson`. It now polls `/api/ps` (up to 300 s)
  and fails loudly if the model never appears.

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
