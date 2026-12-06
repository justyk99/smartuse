---
name: ledger
description: "Show the ledger: runs of make-prompt, run-plan and living-docs with minutes, tokens, self-check score and per-step detail. Use for 'how much did that cost', 'show the ledger', 'token usage of the kit'."
argument-hint: "[N | task word | all]"
allowed-tools:
  - 'Bash(bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.py" --view *)'
---

# ledger — the runs, and the steps of each run-plan run (make-prompt · run-plan · living-docs) (deterministic, 0 model tokens to compute)

!`bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.py" --view $ARGUMENTS || true`

The command above has already run: its output is the answer. Never read a file, never run another command to get the ledger.

When the tool printed `ledger: empty …` (no ledger file yet, or no line in it): QUOTE that line verbatim as your first line, then ONE sentence: a row is written by the Stop hook when a make-prompt, run-plan or living-docs run finishes its hand-off, so the first such run creates the first row. Nothing else — no table, no numbers, nothing estimated, no file read.

Otherwise: print the tool's output as it is. The words after the command are `N` (the last N runs; no word means 10), a task word (only the runs of tasks holding it) or `all` (every run). Under the table, each run-plan run shown has its own steps block, the same one `/smartuse:receipts <task>` prints. `steps: not kept (<file name>)` means that run's steps file is not on disk (an older run, or one cleaned away): quote the line, never fill the steps in from another run. `running now` is a run still in progress. `N lines unreadable` means that many ledger lines could not be read and were left out.

Then explain the table in ≤ 5 lines: what one row is (one skill run, tokens summed from the session transcript since the skill was invoked, input = fresh + cache read + cache written), what the medians say, and which row is the outlier if any. The numbers are in the output above; a row is written by the Stop hook when a skill left `~/.claude/smartuse/projects/<key>/pending.json` (`<key>` is derived from the repo's full path). No row for a run means the skill ended without its hand-off step.
