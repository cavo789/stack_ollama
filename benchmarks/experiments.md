# What the local GPU is good for: register of experiments

Everything tried, kept or set aside to make good use of the 24 GB card. **Read this before proposing an idea,
and add a line after trying one.** Model choices are in [`history.md`](history.md), other engines in [`engines.md`](engines.md).

## Before proposing an idea

The goal is real value, not a busy GPU. An idle card is not a problem to solve. An idea must pass all five:

1. **Who does this today?** If Claude Code or an existing command already does it in the normal workflow, stop.
2. **Can the answer be checked without redoing the work?** By a script, a schema, or a glance. If Claude has to
   re-verify everything, the local pass costs more than it saves.
3. **What does local bring?** One of: a volume too large or too costly for the paid API, data that must stay here,
   or an instant answer. "It's free" is not enough.
4. **Is the simplest version enough?** One command first. No scheduler, folder or notes before it has proved useful.
5. **Test the value before building.** One real case, compared with the current workflow, in under an hour.

Known constraint: Ollama is out of reach from the work PC when its VPN is on. No idea may depend on that link.

## Kept: in use

"Blog" means the scripts of the `cavo789/blog` repository.

| Use | Model | Why it works |
|---|---|---|
| Commit messages, quick questions, short reviews (`ai-*` functions) | `code-fast` | Instant, read at a glance |
| Blog: questions answered by each article (`questions`), then triage | `code-quality` | About 2,400 questions, too many by hand; output forced by a JSON schema |
| Blog: is each ELI5 text true of its code? (`eli5 judge`) | `code-quality` | 1,600 files; lists suspects only |
| Blog: valid but obsolete snippets (`snippets judge`) | `code-quality` | About 1,000 files; linters can't see this |
| Blog: order the version alerts (`yarn versions:check --judge`) | local model | Facts come from a script, the model only sorts them |
| Blog: name, tag and file images (`library`) | `code-quality` (vision) | About 8 s per image, result visible at once |
| Chat titles and tags in Open WebUI | `task-tiny` | Short, no stakes |
| Document search (RAG) | `mxbai-embed-large` | Embeddings, no generated text to check |

**What they share:** many small, closed questions, an answer a script or a glance can check, and no one else doing the job.

## Tested, good result, not in regular use

| Idea | Result |
|---|---|
| Proofreading spelling and grammar for Claude | 4 planted typos out of 4, no false alarm, about 10 s. Misses wrong facts (180 GB changed to 18 GB). The wording of the instruction matters: 2 of 4 with a vaguer one |
| EN→FR translation of an article, `code-quality` with `"think": false` | 60 s, all headings, links and code kept. The blog uses the Claude API instead: under $0.10 per article |
| Search by meaning in the blog, `bge-m3` | 90 articles indexed in 7 s. Right article first on one query, 4th on another |
| Delegating the same edit across 7 files (aider + `code-fast`) | Claude cost $0.41 → $0.16 and $0.40 → $0.18 on two runs |

## Set aside

| Idea | Date | Why | Look again if |
|---|---|---|---|
| Nightly notes on blog drafts | 2027-01-01 | See below | No |
| Strata or Basalt instead of Ollama | 2026-12-31 | Basalt is 1.6x faster, but speed isn't the limit. Details in `engines.md` | A local coding agent is used for hours a day |
| Basalt for coding in VS Code | 2027-01-01 | Reasoned, not tested. Agent work: Claude Code already does it. Inline completion: needs a small fill-in-the-middle model, none in Basalt's list; `task-tiny` on Ollama can do it. Chat: 1.6x faster on `code-quality` only, and `code-fast` isn't supported | Claude Code can't be used (offline, quota, code that must stay here) and a local agent has to replace it |
| OpenCode LoRA for Qwen4 | 2026-12-31 | 20 to 37 % fewer tokens, but made for OpenCode, which isn't used | OpenCode is adopted |
| Delegating code writing to Ollama | 2026-11-04 | New module $0.32 → $0.53, tests $0.55 → $0.66, hard bug $0.38 → $0.67 (one run each): Claude rereads it all. Small fix: no difference | A much stronger local coder exists |
| Log summaries, edge-case ideas, unit tests | 2026-11 | Wrong count stated with confidence; 0 useful idea out of 24; 60 invented failures out of 100 tests | No for logs: `grep` is exact |
| Checking that FR translations match the original | 2026-09 | Refused by the author (blog TODO 0134) | The author asks |
| Difficulty badge on articles | 2026-09 | Readers don't compare articles, and every new one would need it (TODO 0136, second refusal) | No |
| Merge request review by Ollama in CI | 2026-12-28 | Refused; GitLab and Ollama are never reachable together | The network constraint is gone |
| `task-tiny` on long texts | 2026-09-23 | Silently cuts the start of the text beyond 4k tokens | No |

### Nightly notes on blog drafts: what went wrong

A script had `code-quality` read drafts at night and write notes for Claude: where a beginner gets stuck, facts to
check, links to add. It worked, and was removed the next day.

- **Duplicate:** the author already has Claude review every article before publishing, and that review covers the same points.
- **Worse than that review:** on a test draft it flagged two real errors but missed the clearest one, a command option
  that doesn't exist. Running the command finds it at once.
- **No saving shown:** Claude had to re-verify every note. This was never measured before building.
- **Lesson:** questions 1, 2 and 5 above would have stopped it in five minutes. The code is in commit `16e8bb2`.

## Not tested yet

The private idea list is `.todos/ideas.md` (git-ignored, this machine only). Run an idea through the five questions first;
its section 7, work done while sleeping, has the same weakness as the nightly notes.
