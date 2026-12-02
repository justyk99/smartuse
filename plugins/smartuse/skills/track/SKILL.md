---
name: track
description: Show the messages the track hook kept and nobody has filed yet, word for word, with their ids (M-0001), and how many short replies (g, go, ok, yes, continue, a slash command) it set aside. Use when the user asks "what is unfiled", "what did you capture", "show the inbox", "what have I told you that is not recorded", or types /smartuse:track. Only a repo whose adapter has a `track:` line keeps messages; elsewhere it says track is off.
allowed-tools:
  - 'Bash(bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/track.py" --list)'
---

# track — the owner's messages the hook kept (deterministic, 0 model tokens to compute)

!`bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/track.py" --list || true`

Print the tool's output as it is: every line, unchanged, the owner's words never shortened, reworded or summarized. Then explain in ≤ 4 lines, only from this legend:
- `track: N unfiled` = N messages the owner sent that no one has filed. `M-0007 <text>` is one of them, the owner's own words (a second line of a message is indented two spaces). The id is the message's number in the inbox, in the state folder `~/.claude/smartuse/projects/<key>/inbox.jsonl`, outside the repo.
- `ack: N` = N messages set aside by rule because they need no filing: a slash command, or exactly one of `g`, `go`, `ok`, `yes`, `continue`. They are not shown.
- `… N more unfiled not shown (cut at 9,000 characters)` = the list was cut; the rest are in the inbox.
- This release only captures. Nothing files these messages yet, so "unfiled" means "kept, not yet in a record"; never say a message was recorded, planned or done because it is listed.

When the tool prints `track: off …`: quote that line, then say in one line that tracking is switched on by one line `track:` (a folder, default `docs/track`) in this repo's `.claude/smartuse.local.md`, which only the owner edits; never edit that file yourself. When it prints `track: 0 unfiled`: say there is nothing to file.
