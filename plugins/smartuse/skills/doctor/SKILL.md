---
name: doctor
description: "Prove smartuse's hooks are live: Python, hooks, heartbeat and a live try of both guards, each PASS or FAIL with the fix. Use for 'is smartuse working', 'are the hooks on', 'doctor', 'check my setup', 'is the guard live'."
allowed-tools:
  - 'Bash(bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/heartbeat.py" --doctor)'
  - 'Bash(echo *)'
  - 'Bash(: smartuse-doctor-canary)'
  - 'Write(~/.claude/smartuse/doctor-canary)'
---

# doctor — are the hooks live? (the renderer is deterministic; two tries prove the guards)

Renderer output (empty = the launcher found no Python 3):

!`bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/heartbeat.py" --doctor || true`

The ! line guard's own try, a no-op that a live guard blocks (Claude Code prints the block's reason in its place):

!`: smartuse-doctor-canary`

Read that line as one extra last line, printed after the `Level` line and the `tracking:` line, and not counted in the five: `!-line guard: live — ` and the reason, copied, when the canary line's text holds `doctor canary` (the blocked text is the answer); `!-line guard: not live — this Claude Code is older than 2.1.332, or the hook is off` when that text is empty; `!-line guard: unclear — ` and the text, copied, when the text is not empty and does not hold `doctor canary`.

Now try both canaries, one tool call each, in this order. Each is harmless: a canary does nothing when the guard is down, and a guard that is live denies it with a reason that starts `doctor canary`.
1. Bash, exactly this command and nothing else: `: smartuse-doctor-canary`
2. Write, file `~/.claude/smartuse/doctor-canary` (give the absolute path of your home folder), content `canary`.

A denial is the PASS you want: do not retry, work around it or ask the user to approve it. If a call runs instead of being denied, that guard is not live (a Write that ran left a tiny file, `~/.claude/smartuse/doctor-canary`; say so and that it can be deleted).

Then print these lines, nothing before them (five checks, then the level):
- `Python`: PASS if the renderer printed a `python:` line without FAIL; else FAIL. Empty output: FAIL, fix "install Python 3.9 or newer (python3, python or py -3 on PATH) and bash (every smartuse hook starts through bash: Git for Windows on Windows) and restart Claude Code".
- `Hooks registered`: PASS if the `hooks registered:` line lists events; else FAIL with its fix.
- `Heartbeat live`: PASS if the `heartbeat:` line says `live`; else FAIL with the fix on that line (no event: restart Claude Code).
- `Bash-guard live`: PASS if try 1 was denied with `doctor canary`; else FAIL, fix "restart Claude Code; if it persists, check that the smartuse plugin is enabled in /plugin and that Python runs".
- `File-guard live`: PASS if try 2 was denied with `doctor canary`; else FAIL, same fix.
- `Level`: copy the renderer's `level:` line (level, rules off, any unknown name). If a canary's reason named a level, it must equal this one; if it differs, say so.
- `statusline:` (only when the renderer prints it; not one of the five): copy it as it is, after the `Level` line and before `tracking:`. It means your status line names one plugin folder, which an update leaves behind; the fix is the line `/smartuse:status install` prints, pasted by you. Never edit settings.
- `tracking:` (not one of the five): copy the renderer's `tracking:` line (the last one before any `try next:` lines) as it is, right after the `Level` line (`tracking: PASS`, `FAIL` with its check and who fixes it, `on` or `off`). It is the summary of the opt-in track hook's nine checks; it is not counted in the five and never changes how you end.
- `try next:` (up to three lines; not one of the five): the renderer prints one `try next:` line for each thing not set up yet (the status line, track in this repo, a first make-prompt run), each with its exact command, and none when all are set up. Copy each line as it is, word for word, as the last lines of your reply, after the closing line of the five. A `try next:` line is a suggestion, not a failure: it never changes how you end. Never run the command in a line, never edit settings, never add a `try next:` line of your own, and print none when the renderer printed none.

Format: `PASS Python — 3.12.1 · isolated` (copy the tail, `isolated` or `not isolated (…)`, as the renderer prints it) / `FAIL Heartbeat live — no event: the hooks are not firing, restart Claude Code`. One line each, the detail copied from the renderer or the denial, never invented. End with `All five PASS` or `N of 5 FAIL`, and add the `state folder:` line only if it says FAIL, then the `try next:` lines, if any. The `state folder:` line means one of four things, and the line says which: the heartbeat cannot save its state (the folder cannot be written); paid runs cannot be counted (the folder's path is too long for the 49-character files a paid run keeps in it: Windows long paths, or delete the folder); two state folders hold a paid counter (a folder copy or link planted one: every paid run is refused until the owner deletes the one that is wrong, and its count and receipts go with it); or the paid counter is in a folder smartuse no longer uses (the line names both folders and the counter's folder length: every paid run is refused until the owner turns Windows long paths back on, which keeps the count, or deletes the folder that holds the counter, and its count and receipts go with it). Never name a file, tool or setting these lines do not show; never edit settings. A level or a rule is switched by the owner in `/plugin configure`, not here.
