---
name: track
description: Show the messages the track hook kept and nobody has filed yet, word for word, with their ids (M-0001), how many short replies (g, go, ok, yes, continue, a slash command) it set aside, and the result of the record's nine checks. Use when the user asks "what is unfiled", "what did you capture", "show the inbox", "what have I told you that is not recorded", "is the record healthy", "check the tracking", or types /smartuse:track. Only a repo whose adapter has a `track:` line keeps messages; elsewhere it says track is off.
allowed-tools:
  - 'Bash(bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/track.py" --list)'
  - 'Bash(bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/track.py" --check)'
---

# track — the owner's messages the hook kept (deterministic, 0 model tokens to compute)

!`bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/track.py" --list || true`

!`bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/track.py" --check || true`

Print the tool's output as it is: every line, unchanged, the owner's words never shortened, reworded or summarized. Then explain in ≤ 6 lines, only from this legend:
- `track: N unfiled` = N messages the owner sent that no one has filed. `M-0007 <text>` is one of them, the owner's own words (a second line of a message is indented two spaces). The id is the message's number in the inbox, in the state folder `~/.claude/smartuse/projects/<key>/inbox.jsonl`, outside the repo.
- `ack: N` = N messages set aside by rule because they need no filing: a slash command, or exactly one of `g`, `go`, `ok`, `yes`, `continue`. They are not shown.
- `… N more unfiled not shown (cut at 9,000 characters)` = the list was cut; the rest are in the inbox.
- Filing is done by the session: it ends a reply with `Filed:` lines, the hook writes them into the record files (IDEAS.md, DECISIONS.md, TASKS.md in the track folder) and renders the owner's page (PROGRESS.md). "Unfiled" means "kept, no `Filed:` line has named it yet"; never say a message was recorded, planned or done because it is listed, and never edit the record files or the page by hand (the hook writes them).
- The second block is `track check: N of 9 PASS`, one line per check. `PASS` / `FAIL`, the number, what it checks and, for a fail, who can fix it: "the session can fix it" (checks 4, 5 and 8: an `Update:` line or the handoff card) or "only the owner can fix it" (a line that does not parse, a record file edited by hand). `last Stop: N ms` is this hook's own time on the last Stop; read it against the slowest other smartuse Stop hook, it should not be the longer by over 150 ms.

When a tool prints `track: off …`: quote that line, then say in one line that tracking is switched on by one line `track:` (a folder, default `docs/track`) in this repo's `.claude/smartuse.local.md`, which only the owner edits; never edit that file yourself. When it prints `track: 0 unfiled`: say there is nothing to file.
