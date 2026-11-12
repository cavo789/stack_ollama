# Delegation benchmark

Question: does having a local Ollama model write the code, with Claude only planning and reviewing, save Claude tokens without losing quality?

Run with `.claude/scripts/bench_delegation.sh`. Results go to `benchmarks/runs/delegation_<date>/`, conclusions to `results.md`.

Predictions written before the first run:

| Task | Type | Prediction |
|---|---|---|
| 01-small-fix | one-line bug | delegation costs more |
| 02-mechanical | same edit across 7 files | delegation saves |
| 03-feature | new module from a precise spec | delegation saves the most, if the first attempt is right |
| 04-tests | output-heavy test writing | delegation saves |
| 05-hard-bug | root-cause analysis across modules | delegation costs more, Claude does the thinking anyway |

Do not edit `fixture/` or `tasks/` once results exist, it breaks comparison. Add a new numbered task instead.
