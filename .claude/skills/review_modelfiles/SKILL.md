---
name: review_modelfiles
description: Periodic (~6 weeks) review of the local AI stack — update every compose service (Ollama first), find newer registry models that fit the 24 GB GPU without spilling to system RAM, benchmark them against the current tiers on this machine, apply the winners, and append a report to benchmarks/history.md. Use when the user runs /review_modelfiles or asks whether the models are still the best choice.
disable-model-invocation: true
---

# Review the model tiers

Goal: the local stack is as current and as strong as this machine allows —
latest images, and for each tier in `modelfiles/` the strongest model that
**fits entirely in VRAM**. Decisions are made on numbers measured here, never
on registry benchmarks alone.

Everything mechanical is scripted in `.claude/scripts/` (the user wants
reproducible results). Your job is the judgement between the scripts:
discovering candidates, reading answers, deciding, and writing the report.

Before starting, read:
- `benchmarks/history.md` — earlier reviews: numbers, decisions, rejected
  candidates and why. Don't re-bench a rejected candidate unless its tag was
  republished or a new version exists.
- The "Model tiers" and "VRAM budget" sections of `CLAUDE.md` — hard rules.

## 1. Update the whole stack (always, no need to ask)

The user wants everything kept as current as possible, Ollama first — new
model architectures need a recent server (e.g. qwen3.8 requires ≥ 0.32.12).

```bash
.claude/scripts/check_updates.sh          # read-only report
.claude/scripts/update_stack.sh           # pulls EVERY compose service with a newer image
```

`update_stack.sh` reads the service list from `docker compose config`, so any
service added to `compose.yaml` since the last review is included. It tags
`<image>:rollback-<date>` and backs up small named volumes first. After it,
check Open WebUI still has its sessions (`webui_logs` must not show
`Generating WEBUI_SECRET_KEY`) and every service is healthy.

If a base model was republished upstream (`check_updates.sh` says so):
`docker exec ollama ollama pull <base>`, then `./start.sh`.

## 2. Baseline the current tiers on the updated stack

```bash
.claude/scripts/bench.sh code-fast
.claude/scripts/bench.sh --ctx 32768 code-quality   # use the tier's real num_ctx
```

Compare with the last rows for each tier in `benchmarks/history.md`. A speed
regression larger than ~10 % after an update is a finding on its own — report
it (and name the rollback tag). Runs are folder-separated by Ollama version.

## 3. Discover candidates

WebFetch `https://ollama.com/search?c=tools&o=newest` and
`https://ollama.com/search?q=coder&o=newest`, then the library page (and
`/tags`) of anything new since the last review. Keep models that are:

- code-capable, with published coding benchmarks (SWE-bench, LiveCodeBench, Terminal-Bench),
- available as GGUF weights (skip `:cloud`, and `mlx` / `nvfp4` / `mxfp8` MLX tags),
- newer or stronger than what the tier runs now.

Look at `-mtp` tags (multi-token prediction — measured +40 % tok/s on a dense
27B) and `-coding` variants too. Check `ollama show <model>` for a `requires`
line: some models need a newer Ollama than the one running.

## 4. Shortlist by fit (no download)

```bash
.claude/scripts/check_fit.sh <name:tag>...
```

- **code-fast**: `✅ fits` with room for task-tiny + embedder (loaded ≤ ~19.5 GiB),
  AND **natively non-thinking**. A Modelfile cannot disable thinking
  (`PARAMETER think` is rejected), and Open WebUI / AnythingLLM don't send
  `think: false` — a thinking model in this slot would be slow everywhere.
- **code-quality**: `✅ fits` preferred; `⚠️ borderline` only if it could win by
  a wide margin. Ideally also coexists with task-tiny + embedder.
- **task-tiny**: only if something clearly better exists at ≤ 3 GiB.

Pull without asking if the total is under ~80 GB (check `df -h` first); ask otherwise:
`docker exec ollama ollama pull <name:tag>`.

## 5. Benchmark the candidates

```bash
.claude/scripts/bench.sh --tier fast --think off <candidate>   # fast-tier candidate
.claude/scripts/bench.sh --tier quality <candidate>            # quality-tier candidate
```

`--think off` errors on models without thinking: re-run without it. One model
at a time (each needs the whole GPU); run in the background and poll the run
folder, not a piped log (sed buffers). Expect 1–6 min per model.

Before deciding on code-quality, also measure co-residency and context: load
the candidate at the intended `num_ctx` plus `task-tiny` and
`mxbai-embed-large`, then `ollama ps` — all three must say `100% GPU`.

## 6. Grade

```bash
.claude/scripts/grade.sh benchmarks/runs/<date>_ollama-<version>
```

Then **read** the answers yourself (`benchmarks/runs/…/<model>/*.md`):
- `03-design` is keyword-scored only (`design~`): give your own /5 per
  `benchmarks/prompts/RUBRICS.md`.
- Skim the others for grader misfires (a correct answer phrased unexpectedly,
  a regex hit on the wrong sentence). If the grader is wrong, fix `grade.sh`
  and the rubric — never the frozen prompts — and note it in the report.

Answers aren't bit-identical run to run (GPU float order); a 1–2 point gap on
/35 is noise. `04-code` over 3 seeds (/39) is the most discriminating column.

## 7. Decide, per tier

A candidate replaces a tier only if **all** hold:

1. `GPU %` is 100 → 100.
2. Score (after your design override) is higher, or equal with clearly better
   speed / VRAM / co-residency.
3. Speed stays usable: `code-fast` ≥ ~60 tok/s; `code-quality` total wall time
   not more than ~1.5× today's **unless the answers are clearly better** — the
   user prefers a better answer a bit later over a poor one quickly (2026-12-23).
4. When our suite can't separate the top candidates (ceiling), use the
   published benchmarks as the tie-breaker and say so.

The user delegated this: apply the winners without asking, they review the
diff before committing. Never commit yourself.

## 8. Apply

- Change the `FROM` line and, if the new model card recommends different
  sampling, the `PARAMETER`s (or remove overrides and inherit the registry
  defaults — check with `ollama show <model> --parameters`). Comment why.
  Tier names never change. Never add `PARAMETER num_gpu`.
- Rename the baseline run folder first (e.g. `code-quality-<old base>__ctx32768`):
  the built tier has the same name and would overwrite it.
- `./start.sh`, then bench the **built** tier at its real `--ctx`: its numbers
  should match the raw candidate's.
- Update `CLAUDE.md` (tier table, VRAM budget), `README.md` (latency, measured
  performance, VRAM table), and size comments in `compose.yaml`.
- Keep the real model names in `README.md` in sync with the `FROM` lines of
  `modelfiles/` (`grep -H '^FROM' modelfiles/*.Modelfile`): the
  "Base model (`FROM`)" column of the "Which model I use" table and the
  `(from …)` comments in the "Files" section. Do this check at every review,
  even when no tier changed — the README must never name a stale base model.
- Update the `Last model review: … · next due: …` line in `README.md` (under the
  "Which model I use" table) at every review, with the same two dates as the new
  `history.md` section.

## 9. Report (always, even when nothing changes)

Add a new section at the top of `benchmarks/history.md` (newest first),
following the structure of the previous one: versions before → after, what
changed and how, gains table (speed, VRAM, disk, score), the full grade.sh
table, design overrides, per-tier decisions, rejected candidates with the
reason, use-case notes, cleanup, and `Next review due:` = today + 42 days.
Keep the heading as `## YYYY-MM-DD — …` and the due line as
`Next review due: YYYY-MM-DD`: the devcontainer banner and `review_models`
parse exactly those two patterns from the first (newest) section.

Then offer to delete rejected candidates and superseded bases
(`docker exec ollama ollama rm <name:tag>`), rollback images and volume
backups from the *previous* review. List sizes. Don't delete without a yes.
