---
name: status
description: "Show whether Claude is working, waiting, stopped or stalled, in one line from the heartbeat hook; `install` adds it to the status line. Use for 'are you still working', 'is it stuck', 'status'."
argument-hint: "[install]"
allowed-tools:
  - 'Bash(bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/heartbeat.py" --line *)'
  - 'Bash(echo *)'
---

# status — the heartbeat (deterministic, 0 model tokens to compute)

!`bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/heartbeat.py" --line ${CLAUDE_SESSION_ID} || true`

Plugin root (absolute): !`echo "${CLAUDE_PLUGIN_ROOT}"`

Print the heartbeat line above verbatim as your first line — that one line, unchanged; run nothing else to add to it (no `--json`, no second line). Then, in ≤ 3 lines, explain only the state words it contains, from this legend; never name an agent, a tool or a step the line does not show:
- `working · thinking 0s · 0 calls this turn` = a turn is running and no tool has run in it yet. Typed in this session, `/smartuse:status` always shows this: it runs inside your own new turn, and the prompt that started it is the latest activity (it ends the wait on you), so the line is this turn, not the work before it.
- `working · <tool> running 4s` / `working · last <tool> 4s · N calls this turn` = Claude is inside a turn, using tools; `working · waiting on agent: <type> 2m10s` = a subagent is running (`, N more` = several).
- `waiting on you · 4m12s` = the turn ended and nothing happens until you type (`no prompt yet` = a new session); `· api error: rate_limit` or `· interrupted: stop` at the end = the turn ended on an API error or an Esc, not a normal stop; `waiting on you: permission prompt` = an approval is pending; `NEEDS YOU: …` = run-plan wrote a question into routing.json — answer it.
- `STOPPED · handed off 20:41 (builder) — nothing will wake this session` = the wait gate saw work handed to another session while nothing is armed to wake this one: it is stopped, not waiting, so tell whoever should wake it or ask for a watcher (`hooks/watch.py`); `waiting on builder · watcher armed 20:41` = work was handed off and a watcher or a check-in will wake this session.
- `stalled? no activity 6m10s` = a working state with no hook event for 5 minutes (`SMARTUSE_STALL_MIN` changes it): a long think and a hung tool look the same from outside — you decide whether to interrupt.
- `· squeezed 2× (last 14:02)` = Claude Code compacted this conversation twice (the last at 14:02); after each squeeze the recall hook told Claude the summary is not a source and which files to open again.
- `· 2 unfiled` = this repo tracks; 2 of your messages are kept and not filed yet; `/smartuse:track` lists them.
- `· step 2/5 build·opus "…"` = the run-plan step running now; `· loop block 1/6` = the until-done gate's block count; `session ended` = the session closed; `no activity recorded` = the hooks have not fired for this repo yet (restart Claude Code after installing the plugin).

Then say it plainly, in one or two lines: the live answer — while Claude works, or after it stopped — is the status line (`/smartuse:status install`), or this command run from a plain shell, not from Claude: `bash "<plugin root>/hooks/py.sh" "<plugin root>/hooks/heartbeat.py" --line` (write it out with the plugin root printed above). The line above is this session's own (the command is given this session's id); a plain shell run has no id and shows the last session that wrote in the repo.

Data: `~/.claude/smartuse/projects/<key>/status.json` (`<key>` is derived from the repo's full path), written by the heartbeat hook on every event (0 tokens, one Python start per event: ~55 ms on Linux, more on Windows, where a start can take seconds; `py.sh` probes for an interpreter once and remembers it; since 0.6.1 the tool-event handlers run in the background, so Claude never waits on them). `· N rules off` at the end means guard rules were switched off in `/plugin configure`; `/smartuse:doctor` prints the level. Since 1.0.5 each session also has its own file, `status-<first 12 characters of its id>.json`, beside `status.json` (which the last session to write still owns, for older readers); files not written for 7 days are removed at the next session start.

## install — only when `$ARGUMENTS` contains `install`

Print exactly this snippet. It names no plugin folder: `~/.claude/smartuse/statusline.sh` is a small fixed launcher that the heartbeat hook writes at every session start and that finds the current plugin folder each time it runs (no folder found: an empty line, exit 0), so `claude plugin update` needs no change here. `py.sh` then runs the hook with `python3`, else `python`, else `py -3` — on a stock Windows install `python3` is only the Microsoft Store stub:

```json
{"statusLine": {"type": "command", "command": "bash ~/.claude/smartuse/statusline.sh", "padding": 2, "refreshInterval": 5}}
```

The launcher exists once a session has started with plugin 1.0.5 or newer: if `~/.claude/smartuse/statusline.sh` is not there yet, say so and tell the user to restart Claude Code once first. A status line that still names a plugin folder (`.../smartuse/<version>/hooks/heartbeat.py`) is the old form: `/smartuse:doctor` warns about it, and the user replaces it with the line above. This skill only prints the line; it never edits the user's settings by itself.

Say what it shows (`[Opus] ctx 34% · $1.23 · working · last Bash 4s · 3 calls this turn`; `refreshInterval` re-renders every 5 s, so the counters move without new events) and then tell the user to paste the `statusLine` key into their own Claude Code user settings file (`~/.claude/settings.json`, replacing an old `statusLine` there) and restart Claude Code. Never edit that file yourself. The subagent rows in the UI (`subagentStatusLine`: `step 2 build·opus · general-purpose · 1m15s · 12.3k tok`) ship with the plugin's own settings.json and need no install; Claude Code 2.1.346 marks `subagentStatusLine` deprecated in favor of mods, so a later Claude Code may stop showing them.

Without `install` in `$ARGUMENTS`: add one line — "`/smartuse:status install` prints the status-line snippet."
