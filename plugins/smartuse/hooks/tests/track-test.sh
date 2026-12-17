#!/usr/bin/env bash
# Self-contained test for hooks/track.py: automated progress tracking, phases P1 "capture", P2 "filing" and P3 "recall" (docs/plans/auto-tracking.md). Opt-in per repo (a `track:` line in
# the adapter .claude/smartuse.local.md); UserPromptSubmit appends the owner's message word for word to inbox.jsonl in the state folder, Stop is the second
# net (one pass over the transcript, including a message typed mid-turn), `--list` prints the unfiled rows for /smartuse:track. Prompt capture prints nothing and writes nothing inside the repo; at Stop the reply's Filed: / Update: lines are written to the record files in the repo and a message left
# unfiled is blocked (twice per prompt). Every transcript, event and text is SYNTHETIC ("yk" dummy text); no real path, name or message.
# Unit cases (one Python process, track.py loaded as a module: no launcher start per case; the Python side is track-drive.py, the auto-ack and skip table is
# cases-track.txt): ids under two racing writers (1,000 rounds, no gap, no twin) and never below the highest M- id of the inbox or the record files · the
# auto-ack table (g go ok yes continue, slash commands, the asked-decision exception) and the skip table (injected text, task notification, agent message,
# agent_id) · the row word for word · the `track:` value checked as `handoff:` is (a drive, `..`, a network path, a link: off) · off without the line (no file, no
# folder) · the worktree key equals the main checkout's, a spoofed .git file keeps its own · a long Windows path · fit_key equal to recall.py's · the Stop pass
# (user rows, a mid-turn queue-operation message, isMeta / hook / peer / task / sidechain rows skipped, dedupe against the hook's own rows, the cursor, the 256 KB
# first pass, the time budget) · --list (word for word, cut at 9,000) · stdlib only, no subprocess, Python 3.9 grammar.
# Integration (the real launcher, `bash -p py.sh track.py`): events and a synthetic transcript with a user row, a mid-turn message, a hook row, a peer row; the
# inbox gets exactly the two human messages; nothing is printed; the repo is unchanged; `--list`; a repo without the line makes nothing; garbage stdin is silent.
# P2 (filing and the unfiled gate), unit: every grammar line and every refusal of the Filed: / Update: parser (the 106-row table in cases-track.txt) · a repeated line writes once · a
# term of the private list refused and printed nowhere · block twice, then pass (a new prompt, another session, an ack, stop_hook_active) · the reason cut to 6 lines and 1,800
# characters · state moves that need evidence (done, built, accepted, parked) · the record's 300-character line and 200-line cap · links never written through · a worktree
# session's proposals · ids cited and unknown (check B). Integration (the real launcher): the acceptance flow (a reply with no line is continued once, the reply with it passes
# and IDEAS.md holds the I- line) · two Stops at once write each idea once (smoke; the lock is proved in-process) · until-done, wait-gate and track all block on one Stop and the first two give the reasons they give alone.
# P3 (recall), unit: the caps (10 asked decisions, 10 unfiled messages of every session of the project, 5 doing tasks, newest first, the count of the rest; 9,000 characters) · an empty
# record prints one line · scrub on unfiled text · off without `track:` and for an agent_id · all sources · the handoff's first 15 lines at compact only, its path checked as recall.py
# checks it · PreCompact lists the same open ids · nothing is written. Integration (the real launcher): SessionStart (4 sources) and PreCompact in a repo with a full record; recall.py
# and track.py both print at compact, neither cut, the total reported.
# P4 (the view and doctor), unit: a golden render (tests/golden-progress.md and .json) · the hash footer · five blocks, one Details fold, nothing from the left-out list, never raw message text · the archive at 151 lines
# (not at 150) and ids that stay unique and resolve across the files and the archive · each of the nine checks red on a planted fault · the fails a session can fix join the Stop reason once per scope · track.json (the unfiled
# count, the check summary, the Stop's own duration) · --check. Integration (the real launcher): the Stop that files an idea renders the page, a hand edit of the page is rendered back at the next Stop, --check, track.json.
# The doctor line and the status line's `N unfiled` are pinned in heartbeat-test.sh.
# 1.0.3 (the "103" cases in track-drive.py): an id-less `Filed:` line binds to this turn's unfiled messages (0 blocks for a reply that carries it, the extras refused, a repeat at a second Stop a no-op) · an id of an ack row or of an earlier turn refused, naming the right id
# · the reply gist kept at Stop (600 characters a turn, masked, term-checked, shown by --show, searched by --find) · the full Filed grammar at startup and clear only · a message date in the local day.
# 1.0.3 memory (the "104" cases): a parked idea archives by age · a full record file names the oldest open items and the Update: that frees room · the digest warns from 180 lines · the inbox is one file a month, every reader walks all of them, an old inbox.jsonl is split and kept as inbox.jsonl.migrated · find reads 3 months and says so, find --all all · move copies, verifies, leaves <key>.moved.
# 1.0.9 (the "109" cases in track-drive.py, and the --remind block below): a full file takes a new line by moving its oldest closed lines to archive/ (ids never reused, archive first, linked lines last, all-open still refused) · the age of an asked decision in the digest · track.py --remind
# (one additionalContext line, nothing for g, a slash command, injected text, a peer message, a repo with no track: line; no inbox read; the time printed as INFO) · the left-open list (Open: / Update: O-, open.jsonl, shown first at every source, PreCompact, --list, a background task that ended badly) · a peer message with tag attributes is no owner message.
# Pins: hooks.json (25 commands, track on UserPromptSubmit twice (the async capture and the blocking --remind), Stop, SessionStart and PreCompact), the skill, all.sh.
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
blocked() { # $1... = M- ids the block reason must name: a Stop block is one JSON line {"decision":"block","reason":...}, exit 0, nothing on stderr (P2: the unfiled gate)
  [ "$RC" = 0 ] && [ -z "$ERR" ] && [ "$(printf '%s' "$OUT" | grep -c '^{"decision": "block", "reason": ')" = 1 ] && [ "$(printf '%s' "$OUT" | wc -l | tr -d ' ')" -le 1 ] || return 1
  local m; for m in "$@"; do case "$OUT" in *"$m"*) ;; *) return 1;; esac; done; return 0
}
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
# 1.0.9 C: `track.py --remind` (the sync UserPromptSubmit entry): one line of additionalContext for a message that will be filed; nothing for g, a slash command, injected text, a peer message, a subagent's event, a repo with no track: line, garbage; it reads no inbox and writes nothing
fire_remind() { # $1 = an event file -> OUT RC ERR (the launcher's --remind start)
  OUT=$(bash -p "$H/py.sh" "$HOOK" --remind < "$D/ev/$1" 2>"$D/err"; echo "rc=$?"); RC=${OUT##*rc=}; OUT=${OUT%rc=*}; ERR=$(cat "$D/err")
}
PBR=$(listing "$D/proj"); HBR=$(listing "$HOME")
fire_remind ups-idea.json; R_IDEA=$OUT; R_RC=$RC; R_ERR=$ERR
fire_remind ups-q.json; R_Q=$OUT
WANT_R='{"hookSpecificOutput": {"hookEventName": "UserPromptSubmit", "additionalContext": "track: end this reply with one line: Filed: idea|decision asked|task \u2014 <one plain line>, or Filed: none \u2014 ack|question|chat (no id needed)"}}'
[ "$R_RC" = 0 ] && [ -z "$R_ERR" ] && [ "$(printf '%s' "$R_IDEA" | tr -d '\r\n')" = "$WANT_R" ] && [ "$(printf '%s' "$R_Q" | tr -d '\r\n')" = "$WANT_R" ] && [ "$(printf '%s' "$R_IDEA" | wc -l | tr -d ' ')" -le 1 ] \
  && ok "--remind through the launcher: a message that will be filed gets one additionalContext line (Filed: idea|decision asked|task, or Filed: none with ack|question|chat; no id needed), exit 0, nothing on stderr" || ko "--remind idea: rc $R_RC out '$R_IDEA' / '$R_Q' err '$R_ERR'"
bad=""
for e in ups-g ups-slash ups-task ups-agent ups-sub ups-peer ups-0 ups-0b; do fire_remind "$e.json"; silent || bad="$bad $e(rc $RC out '$OUT' err '$ERR')"; done
[ -z "$bad" ] && ok "--remind prints nothing for g, a slash command, a task notification, an agent message, a peer message, a subagent's event and a repo with no track: line" || ko "--remind should be silent:$bad"
fire_remind ups-rg.json
case "$OUT" in *"Filed: idea|decision asked|task "*) [ "$RC" = 0 ] && [ -z "$ERR" ] && ok "--remind: a bare g speaks when a decision waits for the owner (it may be the answer, as the capture decides)" || ko "--remind g with an asked decision: rc $RC err '$ERR'";; *) ko "--remind g with an asked decision: out '$OUT'";; esac
bad=""
for raw in "" "not json {" "[]" "null" '{"hook_event_name":"Stop","cwd":"x"}' '{"hook_event_name":"UserPromptSubmit","prompt":7}'; do
  OUT=$(printf '%s' "$raw" | CLAUDE_PROJECT_DIR="$PW" bash -p "$H/py.sh" "$HOOK" --remind 2>"$D/err"; echo "rc=$?"); RC=${OUT##*rc=}; OUT=${OUT%rc=*}; ERR=$(cat "$D/err")
  silent || bad="$bad [$raw](rc $RC out '$OUT' err '$ERR')"
done
[ -z "$bad" ] && ok "--remind: garbage, a list, null, an empty stdin, a Stop event, a prompt that is not text: nothing printed, exit 0" || ko "--remind garbage:$bad"
[ "$(listing "$D/proj")" = "$PBR" ] && [ "$(listing "$HOME")" = "$HBR" ] && ok "--remind wrote nothing, in the repo or under the home folder (it reads no inbox)" || ko "--remind changed a folder: '$HBR' -> '$(listing "$HOME")'"
t0=$(date +%s%N); for i in 1 2 3 4 5; do bash -p "$H/py.sh" "$HOOK" --remind < "$D/ev/ups-idea.json" >/dev/null 2>&1; done; t1=$(date +%s%N)
echo "INFO --remind through the launcher, one start with the line printed: $(( (t1 - t0) / 5000000 )) ms (mean of 5, bash + launcher + Python start included)"

WANT=$(printf '%s\n' "M-0001|unfiled|p-yk-1|yk idea: export the report as a PDF" "M-0002|ack|p-yk-6|g" "M-0003|unfiled|p-yk-7|yk: what is open?" "M-0004|ack|p-yk-8|/smartuse:track")
[ "$(inbox "$SD")" = "$WANT" ] && ok "the inbox holds the idea and the question unfiled, g and the slash command acked, word for word; the task notification, agent message and subagent event are not in it" || ko "inbox after the prompts: '$(inbox "$SD")'"
fire stop-1.json
WANT2=$(printf '%s\n' "$WANT" "M-0005|unfiled|p-yk-1|yk also: mention the print library")
blocked M-0001 M-0003 M-0005 && [ "$(inbox "$SD")" = "$WANT2" ] && ok "Stop reads the transcript: the mid-turn message (queue-operation, no user row) is added once; the typed prompt the hook already took is not doubled; the hook row, peer row, task row, sidechain row and command echo are not taken (and the three unfiled messages are asked for: P2's gate)" || ko "inbox after Stop: out '$OUT' err '$ERR' rc $RC; '$(inbox "$SD")'"
fire stop-1.json; B2=$OUT; fire stop-1.json; B3=$OUT; fire stop-sub.json
[ -n "$B2" ] && [ -z "$B3" ] && silent && [ "$(inbox "$SD")" = "$WANT2" ] && ok "a second Stop blocks once more, a third passes (block twice, then pass); a Stop with agent_id adds nothing and prints nothing; none of them changes the inbox" || ko "inbox after a repeated Stop: second '$B2' third '$B3' agent '$OUT'; '$(inbox "$SD")'"
[ "$(py "$T/track-drive.py" cursor "$(wp "$SD")" </dev/null | tr -d '\r')" = "s-yk1|$(wc -c < "$D/t/main.jsonl" | tr -d ' ')" ] && ok "the Stop pass remembers where it ended (the transcript's size)" || ko "cursor: '$(py "$T/track-drive.py" cursor "$(wp "$SD")" </dev/null | tr -d '\r')'"
fire stop-2.json
WANT3=$(printf '%s\n' "M-0001|unfiled|p-yk-1|yk idea: export the report as a PDF" "M-0002|unfiled|p-yk-1|yk also: mention the print library")
blocked M-0001 M-0002 && [ "$(inbox "$SD2")" = "$WANT3" ] && ok "a transcript with a user row, a mid-turn queue-operation message, an isMeta hook row and a peer row, through the launcher: the inbox gets exactly the two human messages" || ko "second repo inbox: out '$OUT' err '$ERR' rc $RC; '$(inbox "$SD2")'"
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
for raw in "" "not json {" "[]" "null" '{"hook_event_name":"SessionEnd","cwd":"x"}' '{"hook_event_name":"Stop"}'; do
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

# ===== 2b. P2 filing through the real launcher: the acceptance flow, two Stops at once, the three gates
PW3=$(wp "$D/proj3"); PW4=$(wp "$D/proj4"); PW5=$(wp "$D/proj5"); PW6=$(wp "$D/proj6")
SD3="$HOME/.claude/smartuse/projects/$(key "$PW3")"; SD4="$HOME/.claude/smartuse/projects/$(key "$PW4")"; SD5="$HOME/.claude/smartuse/projects/$(key "$PW5")"; SD6="$HOME/.claude/smartuse/projects/$(key "$PW6")"
nlines() { grep -c -e "$2" "$1" 2>/dev/null | tr -d ' \r'; }   # how many lines of the file $1 match the pattern $2 (0 when there is no file)
pyjson() { py -c "import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])" "$(wp "$1")" "$2" </dev/null | tr -d '\r'; }
# the acceptance flow: the owner gives an idea; a reply with no Filed line is continued; the reply that ends with it has the I- line in IDEAS.md
fire ups-g1.json; silent || ko "prompt event for the acceptance flow: out '$OUT' err '$ERR'"
fire stop-g1.json
blocked M-0001 "Filed: M-0001" && [ ! -e "$D/proj4/docs" ] && ok "a reply with no Filed line is continued once: the block names M-0001 and the Filed grammar, and nothing is written in the repo yet" || ko "acceptance, first Stop: rc $RC out '$OUT' err '$ERR'"
fire stop-g2.json
silent && [ "$(nlines "$D/proj4/docs/track/IDEAS.md" '^- I-0001 | open | [0-9-]* | Email the weekly report$')" = 1 ] && [ "$(inbox "$SD4" | head -1 | cut -d'|' -f1,2)" = "M-0001|filed" ] && [ ! -e "$D/proj4/docs/track/TASKS.md" ] && ok "the reply that ends with its Filed line passes, IDEAS.md holds the I- line (once), and the inbox row is filed" || ko "acceptance, second Stop: rc $RC out '$OUT' err '$ERR'; ideas '$(cat "$D/proj4/docs/track/IDEAS.md" 2>/dev/null)'; inbox '$(inbox "$SD4")'"
fire stop-g2.json
silent && [ "$(nlines "$D/proj4/docs/track/IDEAS.md" '^- I-')" = 1 ] && ok "the same reply at a later Stop writes nothing more" || ko "a repeated reply wrote again: '$(cat "$D/proj4/docs/track/IDEAS.md" 2>/dev/null)'"
# P4: the owner view, through the real launcher. The Stop that wrote I-0001 also rendered PROGRESS.md and progress.json; a hand edit of the page is rendered back at the next Stop; --check through the launcher
V4="$D/proj4/docs/track"
[ -f "$V4/PROGRESS.md" ] && [ -f "$V4/progress.json" ] && grep -q 'I-0001.*open.*Email the weekly report' "$V4/PROGRESS.md" && grep -q '^\*\*Nothing needed from you\*\*$' "$V4/PROGRESS.md" && [ "$(ls -A "$V4" | LC_ALL=C sort | tr '\n' ' ')" = "IDEAS.md PROGRESS.md progress.json " ] \
  && ok "P4: the Stop that filed the idea rendered the owner's page (the idea, its state, nothing needed from the owner) and its data, and left no temp file in the track folder" || ko "P4: the view after the acceptance flow: $(ls -A "$V4" | LC_ALL=C sort | tr '\n' ' ') / $(head -c 400 "$V4/PROGRESS.md" 2>/dev/null)"
cp "$V4/PROGRESS.md" "$D/view.good"; cp "$V4/progress.json" "$D/json.good"
printf '%s\n' "a hand-written line" >> "$V4/PROGRESS.md"; printf '%s\n' "{}" > "$V4/progress.json"
fire stop-g2.json
silent && cmp -s "$V4/PROGRESS.md" "$D/view.good" && cmp -s "$V4/progress.json" "$D/json.good" && ok "P4: a hand edit of the page and of its data is rendered back at the next Stop (real launcher), silently" || ko "P4: hand edit not rendered back: rc $RC out '$OUT' err '$ERR'; $(tail -c 200 "$V4/PROGRESS.md")"
rm -f "$V4/PROGRESS.md"; fire stop-g2.json
silent && cmp -s "$V4/PROGRESS.md" "$D/view.good" && ok "P4: a deleted page is made again at the next Stop" || ko "P4: deleted page: rc $RC out '$OUT' err '$ERR'"
CK=$(CLAUDE_PROJECT_DIR="$PW4" bash -p "$H/py.sh" "$HOOK" --check </dev/null 2>"$D/err"; echo "rc=$?"); CRC=${CK##*rc=}; CK=$(printf '%s' "${CK%rc=*}" | tr -d '\r')
case "$CK" in "track check: 9 of 9 PASS"*"PASS 9 no record file was edited by hand"*"last Stop: "[0-9]*" ms "*) CKOK=1;; *) CKOK=0;; esac
[ "$CRC" = 0 ] && [ "$CKOK" = 1 ] && [ "$(printf '%s\n' "$CK" | wc -l | tr -d ' ')" = 11 ] && [ ! -s "$D/err" ] && ok "P4: --check through the launcher: the head line, nine PASS lines and the last Stop's own duration in ms (11 lines)" || ko "P4: --check: rc $CRC err '$(cat "$D/err")' out: $CK"
CK0=$(CLAUDE_PROJECT_DIR="$PW0" bash -p "$H/py.sh" "$HOOK" --check </dev/null 2>/dev/null | tr -d '\r')
case "$CK0" in "track: off"*) [ "$(printf '%s\n' "$CK0" | wc -l | tr -d ' ')" = 1 ] && [ ! -e "$SD0" ] && ok "P4: --check in a repo with no track: line says it is off in one line and makes nothing" || ko "P4: --check off: '$CK0'";; *) ko "P4: --check off: '$CK0'";; esac
[ "$(pyjson "$SD/track.json" unfiled)" = 3 ] && [ "$(pyjson "$SD4/track.json" unfiled)" = 0 ] && ok "P4: track.json holds the unfiled count the status line reads (3 in the first repo, 0 after the acceptance flow)" || ko "P4: track.json unfiled: $(pyjson "$SD/track.json" unfiled) / $(pyjson "$SD4/track.json" unfiled)"
# two Stops at once through the launcher: a small smoke test (the lock itself is proved in-process by track-drive.py with a Barrier and a forced order)
for e in ups-f1 ups-f2; do fire "$e.json"; done
bash -p "$H/py.sh" "$HOOK" < "$D/ev/stop-fa.json" > "$D/o-fa" 2>"$D/e-fa" & PA=$!
bash -p "$H/py.sh" "$HOOK" < "$D/ev/stop-fb.json" > "$D/o-fb" 2>"$D/e-fb" & PB=$!
wait $PA $PB
I3="$D/proj3/docs/track/IDEAS.md"
[ "$(nlines "$I3" '^- I-0001 | open | [0-9-]* | yk idea a filed$')" = 1 ] && [ "$(nlines "$I3" '^- I-0002 | open | [0-9-]* | yk idea b filed$')" = 1 ] && [ "$(nlines "$I3" '^- I-')" = 2 ] && ok "two Stops at once through the launcher: each idea is in IDEAS.md exactly once (the in-process test proves the lock)" || ko "two Stops at once: '$(cat "$I3" 2>/dev/null)'"
[ -z "$(cat "$D/o-fa" "$D/o-fb" "$D/e-fa" "$D/e-fb" 2>/dev/null)" ] && [ "$(inbox "$SD3" | cut -d'|' -f2 | grep -c '^filed$')" = 2 ] && ok "neither printed anything, and both inbox rows are filed" || ko "output of the two Stops: '$(cat "$D"/o-f* 2>/dev/null)'; inbox '$(inbox "$SD3")'"
# the three gates at once: until-done, wait-gate and track all block on one Stop; each reason is what that gate gives alone
mkdir -p "$SD5" "$SD6"
for d in "$SD5" "$SD6"; do printf '%s\n' '{"active":true,"until_done":true,"units":[{"id":1,"title":"yk unit","status":"pending"}]}' > "$d/routing.json"; done
gate() { # $1 = hook script, $2 = event file, $3 = out file, $4 = the repo: the strict wait gate on, the repo from CLAUDE_PROJECT_DIR as every Stop hook gets it
  CLAUDE_PLUGIN_OPTION_STRICT=true CLAUDE_PROJECT_DIR="$4" bash -p "$H/py.sh" "$H/$1" < "$D/ev/$2" > "$D/$3" 2>"$D/$3.err"
}
gate until-done.py stop-gate6.json g6-until "$PW6"; gate wait-gate.py stop-gate6.json g6-wait "$PW6"   # alone, in the repo that has no track: line
fire ups-h1.json
gate until-done.py stop-gate5.json g5-until "$PW5" & G1=$!
gate wait-gate.py stop-gate5.json g5-wait "$PW5" & G2=$!
gate track.py stop-gate5.json g5-track "$PW5" & G3=$!
wait $G1 $G2 $G3
[ -s "$D/g6-until" ] && [ -s "$D/g6-wait" ] && cmp -s "$D/g5-until" "$D/g6-until" && cmp -s "$D/g5-wait" "$D/g6-wait" && ok "three gates block on one Stop: until-done's and wait-gate's reasons are byte for byte what each gives alone" || ko "gate reasons changed: until-done '$(cat "$D/g5-until")' vs '$(cat "$D/g6-until")'; wait-gate '$(cat "$D/g5-wait")' vs '$(cat "$D/g6-wait")'"
T5=$(cat "$D/g5-track")
case "$T5" in '{"decision": "block", "reason": "track: '*M-0001*) T5ok=1;; *) T5ok=0;; esac
[ "$T5ok" = 1 ] && [ ! -s "$D/g5-track.err" ] && [ "$(printf '%s' "$T5" | grep -c -e 'until-done' -e 'wait gate')" = 0 ] && grep -q 'run-plan --until-done: keep going' "$D/g5-until" && grep -q 'wait gate: you handed off' "$D/g5-wait" && ok "track's block is its own line (the unfiled message M-0001, the Filed grammar) and shares no text with the other two" || ko "track's block: '$T5' err '$(cat "$D/g5-track.err")'"
BL5=$(pyjson "$SD5/routing.json" blocks); BL6=$(pyjson "$SD6/routing.json" blocks)
[ "$BL5" = 1 ] && [ "$BL6" = 1 ] && [ -f "$SD5/wait-block.json" ] && [ -f "$SD6/wait-block.json" ] && [ -f "$SD5/track-block.json" ] && [ ! -e "$SD6/track-block.json" ] && ok "track touched neither routing.json nor wait-block.json: the until-done block counter is 1 beside track as it is alone, and each gate keeps its own marker file" || ko "state after the three gates: blocks $BL5 / $BL6; $(ls "$SD5" | tr '\n' ' ') vs $(ls "$SD6" | tr '\n' ' ')"

# ===== 2c. P3 recall through the real launcher: SessionStart (all sources) and PreCompact print the open items; recall.py and track.py both print at compact, neither cut
PW7=$(wp "$D/proj7"); SD7="$HOME/.claude/smartuse/projects/$(key "$PW7")"
chars() { printf '%s' "$1" | py -c "import sys; print(len(sys.stdin.buffer.read().decode('utf-8')))" | tr -d '\r'; }   # characters, not bytes: the cut is in characters
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do fire "ups-r$i.json"; silent || ko "recall setup: prompt $i printed something: out '$OUT' err '$ERR'"; done
[ "$(inbox "$SD7" | wc -l | tr -d ' ')" = 12 ] && ok "recall setup: 12 unfiled messages captured in the repo with the record (12 asked decisions, 6 doing tasks, a 20-line handoff)" || ko "recall setup: inbox '$(inbox "$SD7" | cut -c1-60)'"
PB7=$(listing "$D/proj7"); SB7=$(listing "$SD7")
NEWM=$(inbox "$SD7" | tail -1 | cut -d'|' -f1)   # the newest message's id: ids start above the highest id the record holds (T-0106), so the 12 messages are M-0107 to M-0118
fire ss-compact.json; TC=$OUT; TCL=$(chars "$TC")
LN16=0; case "$TC" in *"yk status line 16 "*) LN16=1;; esac
TCUT=0; case "$TC" in *"[cut: "*) TCUT=1;; esac   # the digest says so when it drops or cuts anything: "not cut" is proved by that marker being absent, not by a length (the fit stops at 8,999, so a length cannot tell)
[ "$RC" = 0 ] && [ -z "$ERR" ] && [ "$TCL" -le 9000 ] && [ "$LN16" = 0 ] && [ "$TCUT" = 0 ] \
  && case "$TC" in "smartuse track (compact)"*) true;; *) false;; esac \
  && [ "$(printf '%s\n' "$TC" | grep -c '^  D-00')" = 10 ] && [ "$(printf '%s\n' "$TC" | grep -c '^  M-0')" = 10 ] && [ "$(printf '%s\n' "$TC" | grep -c '^  T-01')" = 5 ] \
  && printf '%s' "$TC" | grep -q '  D-0012 ' && printf '%s' "$TC" | grep -q "  $NEWM " && printf '%s' "$TC" | grep -q '  T-0106 ' \
  && printf '%s' "$TC" | grep -q 'yk status line 15 ' && printf '%s' "$TC" | grep -qi 'the summary is not a source: read the record' \
  && ok "SessionStart compact through the launcher: 10 asked decisions, 10 unfiled messages, 5 doing tasks (newest first), the handoff's first 15 lines, the grammar and the closing line; $TCL characters, at most 9,000" \
  || ko "SessionStart compact: rc $RC err '$ERR' chars $TCL out: $(printf '%s' "$TC" | head -c 600)"
[ "$(listing "$D/proj7")" = "$PB7" ] && [ "$(listing "$SD7")" = "$SB7" ] && ok "a SessionStart wrote nothing: the repo and the state folder are the same" || ko "SessionStart changed a folder: repo '$PB7' -> '$(listing "$D/proj7")'; state '$SB7' -> '$(listing "$SD7")'"
bad=""
for s in startup clear resume; do
  fire "ss-$s.json"; case "$OUT" in "smartuse track ($s)"*) ;; *) bad="$bad $s(no digest: '$(printf '%s' "$OUT" | head -c 60)')";; esac
  [ "$RC" = 0 ] && [ -z "$ERR" ] || bad="$bad $s(rc $RC err '$ERR')"
  case "$OUT" in *"yk status line"*) bad="$bad $s(handoff printed: recall prints it at this source)";; esac
  case "$OUT" in *"  D-0012 "*"  $NEWM "*"  T-0106 "*) ;; *) bad="$bad $s(an open id missing)";; esac
done
[ -z "$bad" ] && ok "startup, clear and resume print the same open items and no handoff text (recall.py prints that there)" || ko "other sources:$bad"
fire pc-manual.json; PCL=$(chars "$OUT")
case "$OUT" in *verbatim*"  D-0012 "*"  $NEWM "*"  T-0106 "*) PCOK=1;; *) PCOK=0;; esac
case "$OUT" in *"yk focus"*) PCOK=0;; esac
[ "$RC" = 0 ] && [ -z "$ERR" ] && [ "$PCOK" = 1 ] && [ "$PCL" -le 9000 ] && [ "$(printf '%s\n' "$OUT" | grep -c '^  [DMT]-')" = 25 ] && ok "PreCompact through the launcher: keep the ids and lines verbatim, the same 10 + 10 + 5 open ids, $PCL characters" || ko "PreCompact: rc $RC err '$ERR' chars $PCL ok $PCOK out: $(printf '%s' "$OUT" | head -c 400)"
fire ss-agent.json; A1=$OUT; fire ss-off.json; A2=$OUT; R2=$RC; fire pc-off.json
silent && [ -z "$A1" ] && [ -z "$A2" ] && [ "$R2" = 0 ] && [ ! -e "$SD0" ] && ok "a SessionStart with agent_id, a SessionStart and a PreCompact in a repo with no track: line: nothing printed, no state folder made" || ko "silent cases: agent '$A1' off '$A2' pc-off '$OUT' $ERR"
# recall.py and track.py both at compact, in one repo, through the real launcher: neither is cut; the total is reported
RO=$(bash -p "$H/py.sh" "$H/recall.py" < "$D/ev/ss-compact.json" 2>"$D/err"; echo "rc=$?"); RRC=${RO##*rc=}; RO=${RO%rc=*}
RL=$(chars "$RO")
case "$RO" in *"smartuse recall: squeezed"*"yk owner prompt 8 "*) R8=1;; *) R8=0;; esac
case "$TC" in *"he summary is not a source: read the record"*) T9=1;; *) T9=0;; esac
[ "$RRC" = 0 ] && [ ! -s "$D/err" ] && [ "$R8" = 1 ] && [ "$T9" = 1 ] && [ "$RL" -lt 9000 ] && [ "$TCUT" = 0 ] \
  && ok "recall.py and track.py both print at compact in one repo, neither cut: recall $RL + track $TCL = $((RL + TCL)) characters (each its own hook output, each under the 10,000 a hook may print)" \
  || ko "both at compact: recall rc $RRC err '$(cat "$D/err")' chars $RL has prompt 8: $R8; track chars $TCL has closing line: $T9"

# the eval scaffold stages an empty folder only: it refuses one that already holds files, and makes nothing there
mkdir -p "$D/sc1" "$D/sc2"; echo x > "$D/sc2/other.txt"
(cd "$D/sc1" && bash "$ROOT/evals/track-files-idea/scaffold.sh") >/dev/null 2>&1; SC1=$?
(cd "$D/sc2" && bash "$ROOT/evals/track-files-idea/scaffold.sh") >/dev/null 2>&1; SC2=$?
[ "$SC1" = 0 ] && [ -f "$D/sc1/README.md" ] && [ "$SC2" != 0 ] && [ ! -e "$D/sc2/.claude" ] && [ ! -e "$D/sc2/README.md" ] && ok "the eval's scaffold.sh runs in an empty folder and refuses, making nothing, in one that holds files" || ko "scaffold.sh: empty folder rc $SC1, folder with a file rc $SC2, '$(ls -A "$D/sc2" | tr -s '[:space:]' ' ')'"

# the skill's own `!` line through bash, with the words typed after /smartuse:track find in place of $ARGUMENTS (0.8.1; modelled on ledger-test.sh's vbang). Claude Code builds the line from the skill text and the
# typed words and runs it; it refuses `;` `&&` `$( )` and `>` (not testable here), but bash still expands $VAR, ~ and a glob, and an apostrophe or a quote is a shell syntax error. What happens is pinned here.
SKM="$ROOT/skills/track/SKILL.md"
BANG=$(sed -n 's/^!`\(.*\)`$/\1/p' "$SKM" | tr -d '\r')
case "$BANG" in *'hooks/track.py" --skill $ARGUMENTS || true') ;; *) ko "the track skill's ! line is not 'track.py --skill \$ARGUMENTS || true': $BANG";; esac
mkdir -p "$D/globdir"; : > "$D/globdir/zz-glob-a.txt"
vbang() { # $1 = the words -> OUT RC ERR: the line with the words in place of $ARGUMENTS, run by bash in a folder with one file, for the tracked repo $PW
  printf '%s\n' "$BANG" | py -c "import sys; sys.stdout.write(sys.stdin.read().replace('\$ARGUMENTS', sys.argv[1]))" "$1" | tr -d '\r' > "$D/bang.sh"
  OUT=$(cd "$D/globdir" && env CLAUDE_PROJECT_DIR="$PW" CLAUDE_PLUGIN_ROOT="$ROOT" bash "$D/bang.sh" </dev/null 2>"$D/err"; echo "rc=$?"); RC=${OUT##*rc=}; OUT=${OUT%rc=*}; ERR=$(cat "$D/err")
}
vbang "find pdf export"
case "$OUT" in 'track find: "pdf export"'*) ok "the skill's ! line with plain words (pdf export) runs the search: rc $RC";; *) ko "! line, plain words: rc $RC out '$(printf '%s' "$OUT" | head -c 200)' err '$ERR'";; esac
vbang "find it's here"
case "$OUT" in *"track find"*) ko "! line with an apostrophe still ran track: '$OUT'";; *) [ "$RC" != 0 ] && [ -n "$ERR" ] && ok "an apostrophe in the words is a shell syntax error: nothing runs, no output, rc $RC (the skill tells Claude to use plain words)" || ko "apostrophe: rc $RC out '$OUT' err '$ERR'";; esac
vbang 'find export $HOME'
case "$OUT" in 'track find: "export ~"'*) ok "a \$HOME in the words is filled in by the shell; the find header shows ~, not the home folder";; *) ko "\$HOME in the words: header '$(printf '%s' "$OUT" | head -n 1 | head -c 200)' err '$ERR'";; esac
case "$OUT" in *smartuse-track*) ko "the home folder (a temp path of this run) is in the output of a find with \$HOME: '$(printf '%s' "$OUT" | head -c 300)'";; *) ok "the output of a find with \$HOME holds no part of the home folder";; esac
HOLDH=$HOME; HOME="$(dirname "$HOLDH")//$(basename "$HOLDH")"; export HOME   # a HOME written with "//" (macOS: TMPDIR ends in /), as CI's macOS job has it
vbang 'find export $HOME'
HOME=$HOLDH; export HOME
case "$OUT" in 'track find: "export ~"'*) ok "a HOME written with a double slash is still shown as ~ (the shell fills it in as set; pathlib folds it)";; *) ko "HOME with //: header '$(printf '%s' "$OUT" | head -n 1 | head -c 200)'";; esac
vbang 'find export *'
case "$OUT" in 'track find: "export zz-glob-a.txt"'*) ok "a bare * in the words becomes the folder's file names before track.py runs; the search is run on those names (said in SECURITY.md)";; *) ko "glob: rc $RC header '$(printf '%s' "$OUT" | head -n 1 | head -c 200)' err '$ERR'";; esac

# ===== 3. the files around the hook
runpart pins "$(wp "$ROOT")"

# 1.0.6 (audit hooks finding 3): keyed_full is one text in the seven hooks; two paths that clean to one name get two state folders, a clean path keeps its key, an existing old folder is kept, a long path keeps its hash (keyed-full-probe.py, read with ast)
KF=$(bash "$H/py.sh" "$H/tests/keyed-full-probe.py" "$H" track.py </dev/null 2>&1); case "$KF" in OK*) echo "PASS 1.0.6 state key hashed when cleaning changed a character, track.py: $KF";; *) echo "FAIL 1.0.6 state key, track.py: $KF"; fail=1;; esac
[ $fail = 0 ] && echo "ALL PASS" || { echo "FAILURES"; exit 1; }
