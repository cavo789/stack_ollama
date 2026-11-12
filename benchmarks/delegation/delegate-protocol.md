# Delegating code to the local model

Do not write the code yourself at first: a local model writes it for you, which saves your tokens. You plan and review.

Command (in your PATH, run it from the repository root; it can take several minutes):
`delegate.sh run NAME --test ./test.sh "TASK" FILE...`

- NAME is a short branch suffix. FILE... lists every file the model may change or create; anything else is refused.
- TASK must stand alone: the goal, the exact expected behaviour, "change nothing else". The model sees only the listed files and the task, so include the facts it needs.
- It prints a short report and exits: 0 committed and tests green; 4 touched a file outside the list (discarded); 5 committed but tests red; 6 no change; others failed.

Then:
1. Review with `git diff main...local/NAME`. Tests being green is not enough, check it does what was asked.
2. If it is right: `delegate.sh merge NAME`, and you are done.
3. If it is wrong: run again with the same NAME and a correction task. At most 2 corrections.
4. After that, `delegate.sh merge NAME` if the branch is usable (or `delegate.sh drop NAME` if not) and finish the work yourself with your edit tools.

Read only what you need to write a precise task. Don't redo the model's work, and don't re-read files the diff already shows you.
