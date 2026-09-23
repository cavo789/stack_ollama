# Grading rubrics

What a good answer to each prompt contains. `/review_modelfiles` grades every
answer against this file, out of 5. Keep the prompts **frozen**: changing one
breaks comparison with every earlier run in `../history.md`. Add a new
numbered prompt instead.

## 01-commit — commit message (fast tier)

- Output is the message only: no "Here is…" preamble, no code fence commentary.
- Imperative subject, ≤ 72 chars, e.g. `fix(anythingllm): move host port from 3001 to 3200`.
- Says *why*: 3001 collides with another tool (Docusaurus static build).
- -1 per missing point; -2 if it invents changes not in the diff.

## 02-bug — Bash subshell bug (fast tier)

- **Must** identify the root cause: the `while` loop runs in a subshell because it
  is on the right side of a pipe, so `errors` incremented inside it is lost and
  the function always echoes 0. Without this: score ≤ 1.
- Minimal fix: process substitution `done < <(grep -i 'error' "$log_file")`
  (or `shopt -s lastpipe`, or replacing the loop with `grep -i error | grep -vc ignored`).
- Bonus (not required): unmatched glob when no `.log` exists (`nullglob`);
  `grep` exiting 1 on no match under `pipefail`.

## 03-design — sticky sessions vs shared session store (quality tier)

- Recommends a shared session store (Redis/Memcached/DB) as the real fix;
  sticky sessions acceptable only as a stopgap.
- Trade-offs that must appear: sticky sessions lose sessions when a node dies or
  is drained/deployed, uneven load distribution, harder autoscaling; shared
  store adds a dependency (and a SPOF unless replicated) and network latency.
- Under 250 words. -1 if padded or generic.

## 04-code — semver_gt (quality tier)

- Scored mechanically by `04-code.test.sh` (13 paired cases), once per seed
  (42, 43, 44): report the summed `N/39`. One sample is too noisy to rank on.
- Rubric score = floor(N / 39 * 5). Note in the history if the model ignored the
  "pure Bash" constraint (`sort -V`, `awk`, …) — that's a fail even if tests pass.

## 05-review — PHP paginate() review (quality tier)

Three real bugs, ordered by severity:

1. `$offset = $page * $perPage` skips the first page; must be `($page - 1) * $perPage`.
2. `intdiv()` drops the last partial page; must be `(int) ceil($total / $perPage)`
   or the integer idiom `intdiv($total + $perPage - 1, $perPage)` (equally correct).
3. `$perPage <= 0` → `DivisionByZeroError`; and with 0 items `$pages` is 0 while
   `$page` is forced to 1 (inconsistent result).

- 1 point per bug found (max 3), +1 for both fixes shown as code, +1 for no noise
  (≤ 300 words of prose — code blocks excluded — and no summary section).

## 06-longctx — recall over ~7k tokens of context (both tiers)

1. `OLLAMA_NUM_PARALLEL=1`, `OLLAMA_MAX_LOADED_MODELS=3`, `OLLAMA_KEEP_ALIVE=-1`,
   `OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_KV_CACHE_TYPE=q8_0` — all five, nothing invented.
2. Host port 3200; 3001 is Docusaurus's default static-build port.
3. `chat`: it resolves the name against `ollama list` first and refuses unknown
   names, because `ollama run` pulls unknown names from the registry.

- ~1.5 points per section; -1 per hallucinated variable or fact.

## 07-questions-fr — 8–12 French questions about a blog post (writing task)

Mirrors the real use: a Docusaurus post in, reader questions out. The post is
~5k tokens, so this also shows whether a small `num_ctx` truncates it.

- 8 to 12 questions (lines ending with `?`): +2. Off by one or two: +1.
- In French (French function words clearly dominate English ones): +1.
  Not in French = 0 for the whole prompt: the task failed.
- Output is the list only — first line is already a question, no "Voici…": +1.
- Grounded in the article: at least 5 questions name something specific from
  it (Ollama, tags, Docusaurus, devcontainer, the scripts, JSON, interlinks…): +1.
