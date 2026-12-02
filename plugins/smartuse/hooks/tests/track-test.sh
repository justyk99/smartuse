#!/usr/bin/env bash
# Self-contained test for hooks/track.py: automated progress tracking, phase P1 "capture" (docs/plans/auto-tracking.md). Opt-in per repo (a `track:` line in
# the adapter .claude/smartuse.local.md); UserPromptSubmit appends the owner's message word for word to inbox.jsonl in the state folder, Stop is the second
# net (one pass over the transcript, including a message typed mid-turn), `--list` prints the unfiled rows for /smartuse:track. P1 prints nothing to Claude's
# context and writes nothing inside the repo. Every transcript, event and text is SYNTHETIC ("yk" dummy text); no real path, name or message.
# Unit cases (one Python process, track.py loaded as a module: no launcher start per case; the Python side is track-drive.py, the auto-ack and skip table is
# cases-track.txt): ids under two racing writers (1,000 rounds, no gap, no twin) and never below the highest M- id of the inbox or the record files · the
# auto-ack table (g go ok yes continue, slash commands, the asked-decision exception) and the skip table (injected text, task notification, agent message,
# agent_id) · the row word for word · the `track:` value checked as `handoff:` is (a drive, `..`, a network path, a link: off) · off without the line (no file, no
# folder) · the worktree key equals the main checkout's, a spoofed .git file keeps its own · a long Windows path · fit_key equal to recall.py's · the Stop pass
# (user rows, a mid-turn queue-operation message, isMeta / hook / peer / task / sidechain rows skipped, dedupe against the hook's own rows, the cursor, the 256 KB
# first pass, the time budget) · --list (word for word, cut at 9,000) · stdlib only, no subprocess, Python 3.9 grammar.
# Integration (the real launcher, `bash -p py.sh track.py`): events and a synthetic transcript with a user row, a mid-turn message, a hook row, a peer row; the
# inbox gets exactly the two human messages; nothing is printed; the repo is unchanged; `--list`; a repo without the line makes nothing; garbage stdin is silent.
# Pins: hooks.json (22 commands, track on UserPromptSubmit and Stop), the skill, all.sh.
# One temp dir under ${TMPDIR:-/tmp}/smartuse-track.XXXXXX, the only thing removed on exit; temp HOME and USERPROFILE. Every PASS / FAIL line is one check; exit 1 on failure.
set -u
H="$(cd "$(dirname "$0")/.." && pwd)"; HOOK="$H/track.py"; T="$H/tests"; ROOT="$(cd "$H/.." && pwd)"
D=$(mktemp -d "${TMPDIR:-/tmp}/smartuse-track.XXXXXX") && [ -d "$D" ] || { echo "FAIL could not create a temp dir under ${TMPDIR:-/tmp}"; exit 1; }
trap 'case "$D" in */smartuse-track.*) rm -rf "$D" 2>/dev/null;; esac' EXIT   # removes this run's own dir and nothing else
export HOME="$D/home"; export USERPROFILE="$HOME"; mkdir -p "$HOME/.claude/smartuse"   # ~/.claude/smartuse exists, so py.sh remembers the interpreter: one start per call
unset CLAUDE_PROJECT_DIR
py() { bash "$H/py.sh" "$@"; }   # the plugin's launcher: python3, else python, else py -3 (on stock Windows python3 is only the Store stub)
wp() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }   # a path as the interpreter must see it (cygpath -m -> C:/Users/...); elsewhere unchanged
key() { py -c "import re,sys,pathlib; print(re.sub(r'[^A-Za-z0-9._-]','-',str(pathlib.Path(sys.argv[1]).resolve())).lstrip('-'))" "$1"; }   # the hooks' state-dir rule for a short path
fail=0
ok() { echo "PASS $1"; }
ko() { echo "FAIL $1"; fail=1; }
skip() { echo "SKIP $1"; }
[ "$(py -c 'print("ok")' </dev/null 2>/dev/null)" = ok ] || { echo "FAIL no python 3 (python3, python or py -3) through $H/py.sh"; exit 1; }

# the Python side, in one start: PASS / FAIL / SKIP lines, passed through
runpart() { # $1 = the mode, then its arguments -> prints the lines; sets fail on a FAIL line or a non-zero exit
  local out rc=0
  out=$(py "$T/track-drive.py" "$@" </dev/null 2>"$D/part.err") || rc=$?
  [ -n "$out" ] && printf '%s\n' "$out" | tr -d '\r'
  if printf '%s\n' "$out" | grep -q '^FAIL '; then fail=1; fi
  if [ "$rc" != 0 ] && ! printf '%s\n' "$out" | grep -q '^FAIL '; then echo "FAIL track-drive.py $1 exited $rc: $(head -c 400 "$D/part.err" | tr '\n' ' ')"; fail=1; fi
}

# ===== 1. unit cases (the whole of track.py's functions, in this one process)
runpart unit "$(wp "$HOOK")" "$(wp "$T/cases-track.txt")" "$(wp "$D/unit")"

# ===== 2. integration through the real launcher: bash -p py.sh track.py, the event on stdin
runpart mk "$(wp "$D")" >/dev/null
PW=$(wp "$D/proj"); PW2=$(wp "$D/proj2"); PW0=$(wp "$D/proj0")
SD="$HOME/.claude/smartuse/projects/$(key "$PW")"; SD2="$HOME/.claude/smartuse/projects/$(key "$PW2")"; SD0="$HOME/.claude/smartuse/projects/$(key "$PW0")"
fire() { # $1 = an event file -> OUT RC ERR (stdout, exit code, stderr of the launcher's hook start)
  OUT=$(bash -p "$H/py.sh" "$HOOK" < "$D/ev/$1" 2>"$D/err"; echo "rc=$?"); RC=${OUT##*rc=}; OUT=${OUT%rc=*}; ERR=$(cat "$D/err")
}
listing() { # $1 = a folder -> its tree, one line per file with its size, in one line
  (cd "$1" 2>/dev/null && find . -type f -exec wc -c {} + 2>/dev/null | sort | tr '\n' ' ')
}
silent() { [ "$RC" = 0 ] && [ -z "$OUT" ] && [ -z "$ERR" ]; }
inbox() { py "$T/track-drive.py" inbox "$(wp "$1")" </dev/null | tr -d '\r'; }

# a repo with no track: line: nothing is made, in the repo or in the home folder
HB=$(listing "$HOME"); PB=$(listing "$D/proj0")
fire ups-0.json; A1=$OUT; R1=$RC; fire stop-0.json
silent && [ "$A1" = "" ] && [ "$R1" = 0 ] && [ "$(listing "$HOME")" = "$HB" ] && [ "$(listing "$D/proj0")" = "$PB" ] && [ ! -e "$SD0" ] \
  && ok "no track: line (an adapter with other keys): a prompt and a Stop print nothing and make no file in the repo or under the home folder" \
  || ko "no track: line: out '$OUT' err '$ERR' rc $RC; home before '$HB' after '$(listing "$HOME")'; repo before '$PB' after '$(listing "$D/proj0")'"
fire ups-0b.json
silent && [ ! -e "$HOME/.claude/smartuse/projects" ] && ok "a project folder that does not exist: silent, nothing made" || ko "missing project folder: out '$OUT' err '$ERR' rc $RC"

PB=$(listing "$D/proj"); PB2=$(listing "$D/proj2")
bad=""
for e in ups-idea ups-g ups-q ups-slash ups-task ups-agent ups-sub; do fire "$e.json"; silent || bad="$bad $e(rc $RC out '$OUT' err '$ERR')"; done
[ -z "$bad" ] && ok "UserPromptSubmit through the launcher prints nothing to Claude's context and exits 0 (a prompt, g, a question, a slash command, a task notification, an agent message, a subagent's event)" || ko "prompt events not silent:$bad"
WANT=$(printf '%s\n' "M-0001|unfiled|p-yk-1|yk idea: export the report as a PDF" "M-0002|ack|p-yk-6|g" "M-0003|unfiled|p-yk-7|yk: what is open?" "M-0004|ack|p-yk-8|/smartuse:track")
[ "$(inbox "$SD")" = "$WANT" ] && ok "the inbox holds the idea and the question unfiled, g and the slash command acked, word for word; the task notification, agent message and subagent event are not in it" || ko "inbox after the prompts: '$(inbox "$SD")'"
fire stop-1.json
WANT2=$(printf '%s\n' "$WANT" "M-0005|unfiled|p-yk-1|yk also: mention the print library")
silent && [ "$(inbox "$SD")" = "$WANT2" ] && ok "Stop reads the transcript: the mid-turn message (queue-operation, no user row) is added once; the typed prompt the hook already took is not doubled; the hook row, peer row, task row, sidechain row and command echo are not taken" || ko "inbox after Stop: out '$OUT' err '$ERR' rc $RC; '$(inbox "$SD")'"
fire stop-1.json; fire stop-sub.json
silent && [ "$(inbox "$SD")" = "$WANT2" ] && ok "a second Stop and a Stop with agent_id add nothing" || ko "inbox after a repeated Stop: '$(inbox "$SD")'"
[ "$(py "$T/track-drive.py" cursor "$(wp "$SD")" </dev/null | tr -d '\r')" = "s-yk1|$(wc -c < "$D/t/main.jsonl" | tr -d ' ')" ] && ok "the Stop pass remembers where it ended (the transcript's size)" || ko "cursor: '$(py "$T/track-drive.py" cursor "$(wp "$SD")" </dev/null | tr -d '\r')'"
fire stop-2.json
WANT3=$(printf '%s\n' "M-0001|unfiled|p-yk-1|yk idea: export the report as a PDF" "M-0002|unfiled|p-yk-1|yk also: mention the print library")
silent && [ "$(inbox "$SD2")" = "$WANT3" ] && ok "a transcript with a user row, a mid-turn queue-operation message, an isMeta hook row and a peer row, through the launcher: the inbox gets exactly the two human messages" || ko "second repo inbox: out '$OUT' err '$ERR' rc $RC; '$(inbox "$SD2")'"
[ "$(listing "$D/proj")" = "$PB" ] && [ "$(listing "$D/proj2")" = "$PB2" ] && [ ! -e "$D/proj/docs" ] && [ ! -e "$D/proj2/docs" ] && ok "nothing new inside either repo (the track folder is not made)" || ko "a repo changed: '$PB' -> '$(listing "$D/proj")'"

# --list through the launcher (the form the skill uses)
LIST=$(CLAUDE_PROJECT_DIR="$PW" bash -p "$H/py.sh" "$HOOK" --list </dev/null 2>"$D/err"; echo "rc=$?"); LRC=${LIST##*rc=}; LIST=${LIST%rc=*}
WANTL=$(printf '%s\n' "track: 3 unfiled" "M-0001 yk idea: export the report as a PDF" "M-0003 yk: what is open?" "M-0005 yk also: mention the print library" "ack: 2")
[ "$LRC" = 0 ] && [ "$(printf '%s' "$LIST" | tr -d '\r')" = "$WANTL" ] && [ ! -s "$D/err" ] && ok "--list through the launcher: the three unfiled rows word for word, id first, then ack: 2" || ko "--list: rc $LRC '$LIST' err '$(cat "$D/err")'"
LIST=$(cd "$D/proj" && bash -p "$H/py.sh" "$HOOK" --list </dev/null 2>/dev/null | tr -d '\r')
[ "$LIST" = "$WANTL" ] && ok "--list with no CLAUDE_PROJECT_DIR reads the working folder" || ko "--list in the working folder: '$LIST'"
LIST=$(CLAUDE_PROJECT_DIR="$PW0" bash -p "$H/py.sh" "$HOOK" --list </dev/null 2>/dev/null | tr -d '\r')
case "$LIST" in "track: off"*) [ "$(printf '%s\n' "$LIST" | wc -l | tr -d ' ')" = 1 ] && ok "--list in a repo with no track: line says it is off, in one line, and makes nothing" || ko "--list off is not one line: '$LIST'";; *) ko "--list off: '$LIST'";; esac
[ ! -e "$SD0" ] || ko "--list made a state folder in a repo with track off"

# stdin that is not an event, and a non-event: silent, exit 0
bad=""
for raw in "" "not json {" "[]" "null" '{"hook_event_name":"SessionStart","cwd":"x"}' '{"hook_event_name":"Stop"}'; do
  OUT=$(printf '%s' "$raw" | CLAUDE_PROJECT_DIR="$PW" bash -p "$H/py.sh" "$HOOK" 2>"$D/err"; echo "rc=$?"); RC=${OUT##*rc=}; OUT=${OUT%rc=*}; ERR=$(cat "$D/err")
  silent || bad="$bad [$raw](rc $RC out '$OUT' err '$ERR')"
done
OUT=$(CLAUDE_PROJECT_DIR="$PW" bash -p "$H/py.sh" "$HOOK" </dev/null 2>"$D/err"; echo "rc=$?"); RC=${OUT##*rc=}; OUT=${OUT%rc=*}; ERR=$(cat "$D/err")
silent || bad="$bad [no stdin](rc $RC out '$OUT' err '$ERR')"
[ -z "$bad" ] && ok "an empty, garbage, list or null stdin, no stdin, an event it does not read, a Stop with no transcript: nothing printed, exit 0" || ko "bad stdin:$bad"
[ "$(inbox "$SD")" = "$WANT2" ] && ok "none of those changed the inbox" || ko "inbox after the garbage: '$(inbox "$SD")'"

# CLAUDE_PROJECT_DIR beats the event's cwd, as in the other hooks
OUT=$(CLAUDE_PROJECT_DIR="$PW2" bash -p "$H/py.sh" "$HOOK" < "$D/ev/ups-q.json" 2>"$D/err"; echo "rc=$?"); RC=${OUT##*rc=}; OUT=${OUT%rc=*}; ERR=$(cat "$D/err")
silent && [ "$(inbox "$SD2" | tail -1)" = "M-0003|unfiled|p-yk-7|yk: what is open?" ] && ok "CLAUDE_PROJECT_DIR beats the event's cwd for the repo and its adapter" || ko "project dir order: out '$OUT' err '$ERR' rc $RC; '$(inbox "$SD2")'"

# ===== 3. the files around the hook
runpart pins "$(wp "$ROOT")"

[ $fail = 0 ] && echo "ALL PASS" || { echo "FAILURES"; exit 1; }
