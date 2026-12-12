#!/usr/bin/env bash
# Self-contained test for hooks/ledger.py: synthetic transcript + pending.json -> one ledger line; SubagentStop -> one receipt
# (tokens by model on the line and on the running plan step), none once the run is closed; --receipts summary with the
# agent-output share by model; --json; the state dir keyed by the full path (the 0.3.0 folder-name dir: listed by --receipts, marked
# as shared, never read by the hooks nor written); --state-dir [--create] (always the keyed dir); non-ASCII under cp1252;
# the skills' state writes --put / --unit / --run / --get (keyed dir only, hook- and gate-owned fields kept, typed values);
# --view (0.7.7): --report's table, then the --receipts block of each run-plan run shown, read only (the last block of this file).
set -e; D=$(mktemp -d); H="$(cd "$(dirname "$0")/.." && pwd)"; export HOME="$D/home"; mkdir -p "$HOME" "$D/proj"
py() { bash "$H/py.sh" "$@"; }   # the plugin's launcher: python3, else python, else py -3 (on stock Windows python3 is only the Store stub)
REAL=$(py -c "import sys; sys.stdout.write(sys.executable)")   # the interpreter the launcher found: the two cp1252 cases start it directly, because the launcher's -I ignores PYTHONIOENCODING (0.7.5)
wp() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }   # a path as the interpreter must see it: Git Bash converts POSIX paths in arguments and environment variables for a Windows program, not inside JSON strings (cygpath -m -> C:/Users/...); elsewhere unchanged
key() { py -c "import re,sys,pathlib; print(re.sub(r'[^A-Za-z0-9._-]','-',str(pathlib.Path(sys.argv[1]).resolve())).lstrip('-'))" "$1"; }   # the hooks' state-dir rule: the full resolved path, every character outside [A-Za-z0-9._-] -> "-", no leading "-" (~/.claude/smartuse/projects/<key>/)
T="$D/t.jsonl"; TW=$(wp "$T"); PW=$(wp "$D/proj")   # TW / PW go into the event JSON and CLAUDE_PROJECT_DIR; T and $D/proj stay for the shell itself
K=$(key "$PW"); P="$HOME/.claude/smartuse/projects/$K"; mkdir -p "$P"   # the state dir: keyed by the full path, not the folder name
printf '%s\n' '{"type":"assistant","timestamp":"2026-01-01T00:00:10Z","message":{"model":"m-a","usage":{"input_tokens":100,"output_tokens":50,"cache_read_input_tokens":1000,"cache_creation_input_tokens":10}}}' \
 '{"type":"assistant","timestamp":"2026-01-01T00:00:20Z","message":{"model":"m-a","usage":{"input_tokens":100,"output_tokens":50,"cache_read_input_tokens":1000,"cache_creation_input_tokens":0}}}' \
 '{"type":"assistant","timestamp":"2025-12-31T23:00:00Z","message":{"model":"m-b","usage":{"input_tokens":999,"output_tokens":999}}}' \
 '{"type":"user","timestamp":"2026-01-01T00:00:15Z","message":{}}' \
 '{"type":"assistant","timestamp":"2026-01-01T00:00:30Z","message":{"id":"dup","model":"m-a","usage":{"input_tokens":5,"output_tokens":5}}}' \
 '{"type":"assistant","timestamp":"2026-01-01T00:00:31Z","message":{"id":"dup","model":"m-a","usage":{"input_tokens":5,"output_tokens":5}}}' \
 '{"type":"assistant","timestamp":"2026-01-01T00:00:40Z","message":{"id":"grow","model":"m-a","usage":{"input_tokens":2,"output_tokens":3,"cache_read_input_tokens":100}}}' \
 '{"type":"assistant","timestamp":"2026-01-01T00:00:41Z","message":{"id":"grow","model":"m-a","usage":{"input_tokens":2,"output_tokens":900,"cache_read_input_tokens":100}}}' > "$T"
mkdir -p "$D/t/subagents"; printf '%s\n' '{"type":"assistant","timestamp":"2026-01-01T00:00:50Z","message":{"id":"sub1","model":"m-fork","usage":{"input_tokens":7,"output_tokens":70}}}' '{"type":"assistant","timestamp":"2025-12-31T00:00:00Z","message":{"id":"old","model":"m-fork","usage":{"input_tokens":1,"output_tokens":1}}}' > "$D/t/subagents/agent-x.jsonl"
echo '{"skill":"make-prompt","task":"t","mode":"quick","started_at":"2026-01-01T00:00:00Z","self_check":"13/13"}' > "$P/pending.json"
echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"s\",\"transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py"
L="$HOME/.claude/smartuse/ledger.jsonl"; [ -f "$L" ] || { echo "FAIL no ledger"; exit 1; }
py - "$L" <<'PY'
import json,sys; r=json.loads(open(sys.argv[1]).read().splitlines()[-1])
assert r["total_output"]==100+5+900+70, r; assert r["total_input"]==100+100+2000+10+5+2+100+7, r; assert sorted(r["tokens"])==["m-a","m-fork"], r; assert r["assistant_calls"]==5
assert r["project"]=="proj" and r["project_path"].endswith("proj") and len(r["project_path"]) > len("proj"), r
print("PASS stop: main + forked-subagent usage after started_at summed; earlier records ignored; shared id -> max; project + project_path recorded")
PY
[ -f "$P/pending.json" ] && { echo "FAIL pending not removed"; exit 1; } || echo "PASS pending removed"
echo '{"active":true}' > "$P/routing.json"
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"a1\",\"agent_transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py"
grep -q '"agent_id": "a1"' "$P/receipts.jsonl" && echo "PASS subagent receipt written" || { echo "FAIL receipt"; exit 1; }
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"a1\",\"agent_transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py"
[ "$(grep -c '"agent_id": "a1"' "$P/receipts.jsonl")" = 1 ] && echo "PASS second SubagentStop for the same agent -> no duplicate" || { echo "FAIL duplicate receipt"; exit 1; }
# non-ASCII in the event: Windows Python would decode a piped stdin as cp1252 (Á = C3 81, 0x81 undefined -> error, receipt lost); the hook reads bytes and decodes UTF-8
printf '%s' "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"a2\",\"agent_name\":\"Á中文\",\"agent_transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | PYTHONUTF8=1 PYTHONIOENCODING=cp1252 CLAUDE_PROJECT_DIR="$PW" "$REAL" "$H/ledger.py"
grep -q '"agent_name": "Á中文"' "$P/receipts.jsonl" && echo "PASS receipt with Á / 中文 recorded under PYTHONIOENCODING=cp1252 (stdin read as bytes, decoded as UTF-8)" || { echo "FAIL non-ASCII receipt lost"; exit 1; }
echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"s\",\"transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py"
[ "$(wc -l < "$L" | tr -d ' ')" = 1 ] && echo "PASS no pending -> no new line" || { echo "FAIL wrote without pending"; exit 1; }
echo '{"skill":"living-docs","task":"future","mode":"update","started_at":"2099-01-01T00:00:00Z"}' > "$P/pending.json"
echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"s3\",\"transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py"
py - "$L" <<'PY'
import json,sys; r=json.loads(open(sys.argv[1]).read().splitlines()[-1]); assert r["task"]=="future" and 840 <= r["duration_s"] <= 960 and "future" in (r.get("notes") or ""), r
print("PASS future started_at -> 15-minute window, note added")
PY
# two Stop hooks at once (user-level + plugin copy) must produce ONE line
echo '{"skill":"make-prompt","task":"race","mode":"quick","started_at":"2026-01-01T00:00:00Z"}' > "$P/pending.json"
IN="{\"hook_event_name\":\"Stop\",\"session_id\":\"s2\",\"transcript_path\":\"$TW\",\"cwd\":\"$PW\"}"
( echo "$IN" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py" ) & ( echo "$IN" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py" ) & wait
[ "$(grep -c '"task": "race"' "$L")" = 1 ] && echo "PASS concurrent hooks -> one line" || { echo "FAIL duplicate line from concurrent hooks"; exit 1; }
# --- receipt per plan step: the agent's tokens land on the unit that is "running" in routing.json
echo '{"active":true,"task":"csv-export","dial":"safe","started_at":"2026-01-01T00:00:00Z","until_done":true,"units":[{"id":1,"title":"decide","tier":"judgment","model":"session","status":"pass"},{"id":2,"title":"build route","tier":"build","model":"opus","why":"has a test","status":"running","check":"npm test"},{"id":3,"title":"tests","tier":"build","model":"opus","status":"pending"}]}' > "$P/routing.json"
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"b1\",\"agent_transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py"
py - "$P" <<'PY'
import json,sys,pathlib; P=pathlib.Path(sys.argv[1]); r=json.load(open(P/"routing.json")); u=r["units"][1]
assert u["agent_calls"]==5 and u["agent_output"]==2004 and u["agent_input"]==3316 and u["agents"]==["b1"] and u["agent_models"]==["m-a","m-b"], u
assert r["units"][0].get("agent_output") is None and r["units"][2].get("agent_output") is None
line=json.loads(open(P/"receipts.jsonl").read().splitlines()[-1]); assert line["agent_id"]=="b1" and line["unit"]==2, line
# per model in the fixture: m-a = 4 calls (two plain records + "dup" + "grow", a shared id counts once), out 50+50+5+900 = 1005,
# in 207 fresh + 2100 cache-read + 10 cache-create = 2317; m-b = 1 call, in 999 / out 999 (no since on SubagentStop)
BM={"m-a":{"calls":4,"input":2317,"output":1005},"m-b":{"calls":1,"input":999,"output":999}}
assert line["by_model"]==BM, line; assert u["agent_by_model"]==BM, u
print("PASS SubagentStop -> tokens attached to the running step (unit 2), receipt line carries unit; by_model on the line = agent_by_model on the step")
PY
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"b2\",\"agent_transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py"
py - "$P" <<'PY'
import json,sys,pathlib; P=pathlib.Path(sys.argv[1]); u=json.load(open(P/"routing.json"))["units"][1]
assert u["agent_calls"]==10 and u["agent_output"]==4008 and u["agents"]==["b1","b2"], u
assert u["agent_by_model"]=={"m-a":{"calls":8,"input":4634,"output":2010},"m-b":{"calls":2,"input":1998,"output":1998}}, u["agent_by_model"]
print("PASS second agent on the same step (verify) accumulates, per model too (m-a 8 calls / 4634 in / 2010 out, m-b 2 / 1998 / 1998)")
PY
py - "$P" <<'PY'
import json,sys,pathlib; P=pathlib.Path(sys.argv[1]); r=json.load(open(P/"routing.json")); r["units"][2]["status"]="running"; json.dump(r,open(P/"routing.json","w"))
PY
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"c1\",\"agent_transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py"
py - "$P" <<'PY'
import json,sys,pathlib; P=pathlib.Path(sys.argv[1]); r=json.load(open(P/"routing.json"))
assert r["units"][1]["agent_calls"]==10 and r["units"][2].get("agent_calls") is None, r
line=json.loads(open(P/"receipts.jsonl").read().splitlines()[-1]); assert line["agent_id"]=="c1" and line["unit"] is None, line
print("PASS two running steps -> receipt stays unattached, nothing guessed")
PY
py - "$P" <<'PY'
import json,sys,pathlib; P=pathlib.Path(sys.argv[1]); r=json.load(open(P/"routing.json")); r["units"][1]["status"]="pass"; r["units"][1]["verify"]="no gaps"; r["units"][2]["status"]="blocked"; r["units"][2]["override"]={"from":"mechanical","to":"build","by":"user"}; json.dump(r,open(P/"routing.json","w"))
PY
OUT=$(cd "$D/proj" && CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py" --receipts)
echo "$OUT" | grep -q "| 2 | build route | build | opus |  | pass |  | no gaps | 10 | 6.6k | 4.0k | npm test |" && echo "$OUT" | grep -q "| 3 | tests | build | opus | mechanical→build | blocked |" && echo "$OUT" | grep -q "steps 2 pass · 1 blocked · 0 open" && echo "PASS --receipts: one row per plan step with tier, model, override, outcome, verify, tokens" || { echo "FAIL --receipts output:"; echo "$OUT"; exit 1; }
# share of all agent output tokens (floor): m-a 2010 of 4008 = 50%, m-b 1998 of 4008 = 49%; the larger share first; the old "delegated out" wording is gone
echo "$OUT" | grep -q "agent tokens in 6.6k / out 4.0k · agent out by model: m-a 50% · m-b 49%" && ! echo "$OUT" | grep -q "delegated out" && echo "PASS --receipts summary: agent output share by model, largest first (m-a 50% · m-b 49%)" || { echo "FAIL by-model summary line:"; echo "$OUT"; exit 1; }
# run-plan close -> the Stop hook archives routing.json under runs/ so /smartuse:receipts <task> finds it later
echo '{"skill":"run-plan","task":"csv-export","mode":"safe","started_at":"2026-01-01T00:00:00Z","self_check":"2/3"}' > "$P/pending.json"
echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"s4\",\"transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py"
ls "$P/runs/" | grep -q "2026-01-01T00-00-00Z_csv-export.json" && grep -q '"closed_at"' "$P/runs/"*csv-export.json && echo "PASS run-plan close -> run archived under runs/" || { echo "FAIL run archive"; ls -R "$P"; exit 1; }
[ -z "$(ls "$P" | grep '^receipt\..*\.done$')" ] && echo "PASS archive removes the receipt.<agent>.done markers" || { echo "FAIL markers left after archive: $(ls "$P")"; exit 1; }
# the run is closed (routing.json active: false): a late SubagentStop writes neither a receipt nor a marker
N=$(wc -l < "$P/receipts.jsonl" | tr -d ' ')
py - "$P" <<'PY'
import json,sys,pathlib; P=pathlib.Path(sys.argv[1]); r=json.load(open(P/"routing.json")); r["active"]=False; json.dump(r,open(P/"routing.json","w"))
PY
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"late1\",\"agent_transcript_path\":\"$TW\",\"cwd\":\"$PW\"}" | CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py"
[ "$(wc -l < "$P/receipts.jsonl" | tr -d ' ')" = "$N" ] && [ ! -f "$P/receipt.late1.done" ] && echo "PASS inactive routing.json (run closed) -> no receipt, no marker" || { echo "FAIL receipt or marker written after the run closed"; exit 1; }
rm "$P/routing.json"
OUT=$(cd "$D/proj" && CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py" --receipts csv-export)
echo "$OUT" | grep -q "receipts: csv-export · dial safe" && echo "$OUT" | grep -q "closed · 3 steps" && echo "PASS --receipts <task> reads the archived run" || { echo "FAIL --receipts <task>:"; echo "$OUT"; exit 1; }
# --json: one object for a run (steps verbatim + totals by model), a list for "all", no markdown around it
( cd "$D/proj" && CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py" --receipts csv-export --json ) > "$D/one.json"
( cd "$D/proj" && CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py" --receipts all --json ) > "$D/all.json"
py - "$D/one.json" "$D/all.json" <<'PY'
import json,sys; r=json.load(open(sys.argv[1])); l=json.load(open(sys.argv[2]))
assert r["task"]=="csv-export" and r["dial"]=="safe" and r["started_at"]=="2026-01-01T00:00:00Z" and r["closed_at"] and r["active"] is False and r["needs_human"] is None and r["path"].endswith("_csv-export.json") and r["legacy"] is False, r
assert len(r["steps"])==3 and r["steps"][1]["agent_output"]==4008 and r["steps"][1]["verify"]=="no gaps" and r["steps"][2]["override"]["from"]=="mechanical", r["steps"]
# totals over the steps: only unit 2 carries tokens (b1 + b2 = 2 x 3316 in, 2 x 2004 out); by_model = the units' agent_by_model summed
assert r["totals"]["input"]==6632 and r["totals"]["output"]==4008, r["totals"]
assert r["totals"]["by_model"]=={"m-a":{"calls":8,"input":4634,"output":2010},"m-b":{"calls":2,"input":1998,"output":1998}}, r["totals"]["by_model"]
assert isinstance(l,list) and len(l)==1 and l[0]["task"]=="csv-export" and l[0]["totals"]==r["totals"], l
print("PASS --receipts <task> --json: one object with 3 steps verbatim + totals {input, output, by_model}; all --json: a list")
PY
# a run archived by 0.3.0 has agent_models but no agent_by_model -> the summary keeps the old "delegated out" line (never crashes)
py - "$P" <<'PY'
import json,sys,pathlib; P=pathlib.Path(sys.argv[1]); r=json.load(open(next((P/"runs").glob("*_csv-export.json")))); r["task"]="old-run"
for u in r["units"]: u.pop("agent_by_model", None)
json.dump(r, open(P/"runs"/"2025-12-01T00-00-00Z_old-run.json","w"))
PY
OUT=$(cd "$D/proj" && CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py" --receipts old-run)
echo "$OUT" | grep -q "agent tokens in 6.6k / out 4.0k · delegated out 4.0k (100% of agent output) on m-a, m-b" && ! echo "$OUT" | grep -q "agent out by model" && echo "PASS archive without agent_by_model (0.3.0 run) -> old delegated-share line, no crash" || { echo "FAIL old-archive fallback:"; echo "$OUT"; exit 1; }
( cd "$D/proj" && CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py" --receipts old-run --json ) | py -c "import json,sys; r=json.load(sys.stdin); assert r['task']=='old-run' and r['totals']['by_model']=={} and r['totals']['output']==4008, r" && echo "PASS old archive --json: by_model empty, totals still summed" || { echo "FAIL old-archive --json"; exit 1; }
# the state dir is keyed by the full path: a second repo named "proj" elsewhere does not see this one's runs. The 0.3.0 dir keyed by the
# folder name alone (projects/proj) is shared by every repo named proj, so it is display-only: --receipts lists its archived runs (and its
# routing.json once that run is closed but not archived) after the keyed dir's, each marked as shared ("legacy": true in --json); no read
# creates a keyed dir or writes there, and the Stop / SubagentStop hooks never read or write it
LG="$HOME/.claude/smartuse/projects/proj"; mkdir -p "$D/legacy/proj" "$LG/runs"; PW3=$(wp "$D/legacy/proj"); K3=$(key "$PW3")
[ "$K3" != "$K" ] || { echo "FAIL two repos named proj got the same key $K"; exit 1; }
py - "$P" "$LG" <<'PY'
import json,sys,pathlib; P,LG=map(pathlib.Path,sys.argv[1:]); r=json.load(open(next((P/"runs").glob("*_csv-export.json")),encoding="utf-8"))
r.update(task="legacy-run", started_at="2025-11-01T00:00:00Z"); json.dump(r,open(LG/"runs"/"2025-11-01T00-00-00Z_legacy-run.json","w"))
r.update(task="legacy-closed", started_at="2025-11-15T00:00:00Z", active=False); r.pop("closed_at"); json.dump(r,open(LG/"routing.json","w"))   # closed by run-plan, never archived
PY
snap() { py -c 'import hashlib,pathlib,sys; d=pathlib.Path(sys.argv[1]); print(" ".join(sorted(p.relative_to(d).as_posix()+":"+hashlib.sha256(p.read_bytes()).hexdigest()[:16] for p in d.rglob("*") if p.is_file())))' "$1"; }   # every file under $1 with a hash of its bytes
NOTE="(from the 0.3.0 folder-name dir ~/.claude/smartuse/projects/proj/ — shared by every repo of that name)"; T0=$(snap "$LG")
OUT=$(cd "$D/legacy/proj" && CLAUDE_PROJECT_DIR="$PW3" py "$H/ledger.py" --receipts legacy-run); OUT2=$(cd "$D/legacy/proj" && CLAUDE_PROJECT_DIR="$PW3" py "$H/ledger.py" --receipts)
echo "$OUT" | grep -q "closed · 3 steps" && echo "$OUT" | grep -q "legacy-run.json" && echo "$OUT" | grep -qF "$NOTE" && echo "$OUT2" | grep -q "receipts: legacy-closed · dial safe" && echo "$OUT2" | grep -qF "$NOTE" && echo "PASS --receipts <task> and --receipts (latest) still show the 0.3.0 folder-name dir's runs (an archived one, the closed routing.json), marked as shared by every repo of that name" || { echo "FAIL 0.3.0 runs not shown or not marked:"; echo "$OUT"; echo "$OUT2"; exit 1; }
( cd "$D/proj" && CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py" --receipts all --json ) > "$D/all2.json"; OUT=$(cd "$D/proj" && CLAUDE_PROJECT_DIR="$PW" py "$H/ledger.py" --receipts all)
py - "$D/all2.json" "$(echo "$OUT" | grep -cF "$NOTE")" <<'PY'
import json,sys; l=json.load(open(sys.argv[1],encoding="utf-8")); got=[(r["task"],r["legacy"]) for r in l]
assert got==[("csv-export",False),("old-run",False),("legacy-closed",True),("legacy-run",True)], got
assert sys.argv[2]=="2", "markdown note lines: " + sys.argv[2]
print("PASS --receipts all: the keyed runs first, then the 0.3.0 dir's (its closed routing.json, its archived run), each marked: a note line in markdown, \"legacy\": true in --json")
PY
OUT=$(cd "$D/legacy/proj" && CLAUDE_PROJECT_DIR="$PW3" py "$H/ledger.py" --receipts csv-export)
echo "$OUT" | grep -q "receipts: no run-plan run recorded for proj" && echo "PASS a same-named repo elsewhere does not see this repo's keyed runs (csv-export)" || { echo "FAIL same-named repos share keyed runs:"; echo "$OUT"; exit 1; }
[ ! -e "$HOME/.claude/smartuse/projects/$K3" ] && [ "$(snap "$LG")" = "$T0" ] && echo "PASS reading the 0.3.0 dir created no keyed dir and wrote nothing there (same files, same bytes)" || { echo "FAIL a read created $K3 or changed projects/proj: $(snap "$LG")"; exit 1; }
# an active routing.json there is a run the upgrade cut off: not listed; a closed one that was archived too (run-plan's close leaves both) is listed once
py - "$LG" <<'PY'
import json,sys,pathlib; LG=pathlib.Path(sys.argv[1]); r=json.load(open(LG/"routing.json",encoding="utf-8")); r["active"]=True; json.dump(r,open(LG/"routing.json","w"))
PY
( cd "$D/legacy/proj" && CLAUDE_PROJECT_DIR="$PW3" py "$H/ledger.py" --receipts all --json ) > "$D/legacy-active.json"
cp "$LG/runs/2025-11-01T00-00-00Z_legacy-run.json" "$LG/routing.json"
( cd "$D/legacy/proj" && CLAUDE_PROJECT_DIR="$PW3" py "$H/ledger.py" --receipts all --json ) > "$D/legacy-dup.json"
py - "$D/legacy-active.json" "$D/legacy-dup.json" <<'PY'
import json,sys; a=json.load(open(sys.argv[1],encoding="utf-8")); b=json.load(open(sys.argv[2],encoding="utf-8"))
assert [(r["task"],r["legacy"]) for r in a]==[("legacy-run",True)], a
assert [(r["task"],r["legacy"]) for r in b]==[("legacy-run",True)] and b[0]["path"].endswith("_legacy-run.json"), b
print("PASS the 0.3.0 dir's active routing.json (a run cut off by the upgrade) is not listed; a closed one that is also archived is listed once")
PY
# Stop / SubagentStop in a repo named proj with no keyed dir: the 0.3.0 dir's pending.json and active routing.json (a running step) are not
# read, so no ledger line, no receipt, no marker, no archive — nothing is written there, and no keyed dir appears
echo '{"skill":"run-plan","task":"legacy-pending","mode":"safe","started_at":"2026-01-01T00:00:00Z"}' > "$LG/pending.json"
echo '{"active":true,"task":"legacy-pending","units":[{"id":1,"title":"old step","status":"running"}]}' > "$LG/routing.json"
T1=$(snap "$LG"); N=$(wc -l < "$L" | tr -d ' ')
echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"s5\",\"transcript_path\":\"$TW\",\"cwd\":\"$PW3\"}" | CLAUDE_PROJECT_DIR="$PW3" py "$H/ledger.py"
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s5\",\"agent_id\":\"leg1\",\"agent_transcript_path\":\"$TW\",\"cwd\":\"$PW3\"}" | CLAUDE_PROJECT_DIR="$PW3" py "$H/ledger.py"
[ "$(wc -l < "$L" | tr -d ' ')" = "$N" ] && [ "$(snap "$LG")" = "$T1" ] && [ ! -e "$HOME/.claude/smartuse/projects/$K3" ] && echo "PASS Stop / SubagentStop ignore the 0.3.0 dir: its pending.json and active routing.json are not consumed (no ledger line, receipt, marker or archive; nothing written; no keyed dir)" || { echo "FAIL a hook used the 0.3.0 dir: ledger $(wc -l < "$L" | tr -d ' ') lines (was $N) · $(snap "$LG")"; exit 1; }
# --state-dir prints the dir the hooks will use for CLAUDE_PROJECT_DIR (else the cwd) by the same rule, as a path bash can use,
# and creates nothing; --create makes it (the skills' live context runs that, so a skill writes where the hooks read); a 0.3.0
# folder-name dir changes nothing: it is always the keyed dir
same() { py -c 'import sys,pathlib; sys.exit(0 if pathlib.Path(sys.argv[1]).resolve()==pathlib.Path(sys.argv[2]).resolve() else 1)' "$1" "$2"; }   # path equality whatever the slashes (Windows python prints C:/..., cygpath -m too)
mkdir -p "$D/sd/fresh"; PW4=$(wp "$D/sd/fresh"); K4=$(key "$PW4"); E4="$HOME/.claude/smartuse/projects/$K4"   # "fresh": no projects/fresh dir exists (projects/proj does, from the 0.3.0 cases above)
OUT=$(cd "$D/sd/fresh" && env -u CLAUDE_PROJECT_DIR bash "$H/py.sh" "$H/ledger.py" --state-dir)
same "$OUT" "$(wp "$E4")" && [ ! -e "$E4" ] && echo "PASS --state-dir: prints the keyed dir for the cwd (not projects/fresh), creates nothing" || { echo "FAIL --state-dir: printed '$OUT', expected '$E4' (exists: $([ -e "$E4" ] && echo yes || echo no))"; exit 1; }
OUT=$(cd "$D" && CLAUDE_PROJECT_DIR="$PW4" py "$H/ledger.py" --state-dir)
same "$OUT" "$(wp "$E4")" && [ ! -e "$E4" ] && echo "PASS --state-dir: CLAUDE_PROJECT_DIR wins over the cwd, still nothing created" || { echo "FAIL --state-dir with CLAUDE_PROJECT_DIR: printed '$OUT', expected '$E4'"; exit 1; }
OUT=$(cd "$D/sd/fresh" && env -u CLAUDE_PROJECT_DIR bash "$H/py.sh" "$H/ledger.py" --state-dir --create)
same "$OUT" "$(wp "$E4")" && [ -d "$E4" ] && echo "PASS --state-dir --create: creates the keyed dir and prints it" || { echo "FAIL --state-dir --create: printed '$OUT', dir exists: $([ -d "$E4" ] && echo yes || echo no)"; exit 1; }
mkdir -p "$D/sd2/old" "$HOME/.claude/smartuse/projects/old"; PW5=$(wp "$D/sd2/old"); K5=$(key "$PW5"); E5="$HOME/.claude/smartuse/projects/$K5"
OUT=$(cd "$D/sd2/old" && env -u CLAUDE_PROJECT_DIR bash "$H/py.sh" "$H/ledger.py" --state-dir)
same "$OUT" "$(wp "$E5")" && [ ! -e "$E5" ] && echo "PASS --state-dir: with only the 0.3.0 folder-name dir present (projects/old) it still prints the keyed dir, creates nothing" || { echo "FAIL --state-dir with projects/old present: printed '$OUT', expected '$E5' (exists: $([ -e "$E5" ] && echo yes || echo no))"; exit 1; }
OUT=$(cd "$D/sd2/old" && env -u CLAUDE_PROJECT_DIR bash "$H/py.sh" "$H/ledger.py" --state-dir --create)
same "$OUT" "$(wp "$E5")" && [ -d "$E5" ] && [ -z "$(ls -A "$HOME/.claude/smartuse/projects/old")" ] && echo "PASS --state-dir --create with projects/old present: creates and prints the keyed dir, projects/old untouched" || { echo "FAIL --state-dir --create with projects/old present: printed '$OUT', keyed dir: $([ -d "$E5" ] && echo yes || echo no), projects/old: $(ls -A "$HOME/.claude/smartuse/projects/old")"; exit 1; }
# --- the skills' state writes: --put / --unit / --run / --get. Claude Code treats ~/.claude/ as a sensitive path (Write / Edit there
# prompt in default and acceptEdits mode and are denied headless), so the skills write pending.json / routing.json only through this
# script, which each skill's launcher rule (py.sh, this script, one option) runs. Run from the repo with CLAUDE_PROJECT_DIR unset, the way the Bash tool runs it; every
# write must land in that repo's keyed dir and nowhere else (others() = every file under HOME outside the keyed dir, with its hash).
mkdir -p "$D/st/proj"; PW6=$(wp "$D/st/proj"); K6=$(key "$PW6"); E6="$HOME/.claude/smartuse/projects/$K6"
st() { ( cd "$D/st/proj" && env -u CLAUDE_PROJECT_DIR bash "$H/py.sh" "$H/ledger.py" "$@" ); }
st1252() { ( cd "$D/st/proj" && env -u CLAUDE_PROJECT_DIR PYTHONUTF8=1 PYTHONIOENCODING=cp1252 "$REAL" "$H/ledger.py" "$@" ); }   # st, started directly in a cp1252 console (0.7.5: the launcher ignores PYTHONIOENCODING)
others() { snap "$HOME" | tr ' ' '\n' | grep -vF ".claude/smartuse/projects/$K6/" || true; }
ppath() { local o="${1%$'\r'}"; o="${o#* → }"; printf '%s' "${o%% (hook fields*}"; }   # the path of a "put <name> → <path>[ (hook fields …)]" line (0.7.8 F4)
ptail() { local o="${1%$'\r'}"; case "$o" in *" (hook fields"*) printf '%s' " (hook fields${o#* (hook fields}";; esac; }   # its tail, or nothing
O0=$(others); [ ! -e "$E6" ] || { echo "FAIL $E6 exists before the first --put"; exit 1; }
# the skills' form: the JSON as ONE single-quoted argument (Claude Code's Bash check refuses a JSON heredoc in default mode)
PJ='{"skill":"make-prompt","task":"Á中文","mode":"quick","started_at":"2026-01-01T00:00:00Z","notes":"sudo and git push --force are only text here"}'
RC=0; OUT=$(st --put pending.json "$PJ" < /dev/null 2>&1) || RC=$?
[ "$RC" = 0 ] && [ "${OUT%% → *}" = "put pending.json" ] && same "${OUT#* → }" "$(wp "$E6/pending.json")" && py - "$E6/pending.json" "$PJ" <<'PY' && echo "PASS --put pending.json '<json>': the one JSON argument (Á中文 kept) -> the keyed dir, created; prints 'put pending.json → <path>'" || { echo "FAIL --put pending.json '<json>': exit $RC, printed '$OUT'"; exit 1; }
import json,sys; p=json.load(open(sys.argv[1],encoding="utf-8")); assert p==json.loads(sys.argv[2]) and p["task"]=="Á中文", p
PY
rm "$E6/pending.json"
RC=0; OUT=$(printf '%s\n' "$PJ" | st1252 --put pending.json 2>&1) || RC=$?
[ "$RC" = 0 ] && [ "${OUT%% → *}" = "put pending.json" ] && py - "$E6/pending.json" "$PJ" <<'PY' && echo "PASS --put pending.json < stdin (a pipe or heredoc): bytes read as UTF-8 (Á中文 under PYTHONIOENCODING=cp1252), same file" || { echo "FAIL --put pending.json from stdin: exit $RC, printed '$OUT'"; exit 1; }
import json,sys; p=json.load(open(sys.argv[1],encoding="utf-8")); assert p==json.loads(sys.argv[2]), p
PY
S0=$(snap "$E6"); rc=""
for bad in '{"skill": "make-prompt", "task":' '["not", "an", "object"]' '{"started_at": NaN}' ''; do RC=0; OUT=$(printf '%s' "$bad" | st --put pending.json 2>&1) || RC=$?; rc="$rc $RC:${OUT%%:*}"; done
RC=0; OUT=$(st --put pending.json '{"a": 1}' '{"b": 2}' < /dev/null 2>&1) || RC=$?; rc="$rc $RC:${OUT%%:*}"
RC=0; OUT=$(st --put routing.json '{"units": [{"id": 1}, {"id": 1}]}' < /dev/null 2>&1) || RC=$?; rc="$rc $RC:${OUT%%:*}"
RC=0; OUT=$(printf '%s' '{"units": {"id": 1}}' | st --put routing.json 2>&1) || RC=$?; rc="$rc $RC:${OUT%%:*}"
RC=0; OUT=$(st --put status.json '{"a": 1}' < /dev/null 2>&1) || RC=$?; rc="$rc $RC:${OUT%%:*}"
[ "$rc" = " 1:put refused 1:put refused 1:put refused 1:put refused 1:put refused 1:put refused 1:put refused 1:put refused" ] && [ "$(snap "$E6")" = "$S0" ] && echo "PASS --put refuses bad JSON, a non-object, NaN, empty input, two JSON arguments, units that are not a list of objects or repeat an id, and a file other than pending.json / routing.json: 'put refused: …', exit 1, nothing written" || { echo "FAIL --put refusals: '$rc' · $(snap "$E6")"; exit 1; }
cat > "$D/plan.json" <<'JSON'
{"active": true, "task": "st-run", "dial": "safe", "started_at": "2026-02-01T00:00:00Z", "until_done": true, "units": [
 {"id": 1, "title": "decide", "tier": "judgment", "model": "session", "status": "pass"},
 {"id": 2, "title": "build route", "tier": "build", "model": "opus", "why": "has a test", "status": "pending", "check": null},
 {"id": 3, "title": "force-push cleanup with sudo", "tier": "mechanical", "model": "haiku", "status": "pending"}]}
JSON
RC=0; OUT=$(st --put routing.json "$(cat "$D/plan.json")" < /dev/null 2>&1) || RC=$?
[ "$RC" = 0 ] && [ "${OUT%% → *}" = "put routing.json" ] && same "${OUT#* → }" "$(wp "$E6/routing.json")" && py - "$E6/routing.json" "$D/plan.json" <<'PY' && echo "PASS --put routing.json '<json>': the plan (a multi-line argument) lands in the keyed dir as given" || { echo "FAIL --put routing.json: exit $RC, printed '$OUT'"; exit 1; }
import json,sys; assert json.load(open(sys.argv[1],encoding="utf-8"))==json.load(open(sys.argv[2],encoding="utf-8"))
PY
# step 2 runs: the real SubagentStop hook attaches the agent's tokens to it, the real until-done gate blocks once (blocks, last_block);
# then the plan is put again for the SAME run (same task + started_at) — those fields stay the hooks' (0.7.8 F4: a value the new JSON holds
# for one is not written; the put line says so)
OUT=$(st --unit 2 status=running)
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s6\",\"agent_id\":\"st1\",\"agent_transcript_path\":\"$TW\",\"cwd\":\"$PW6\"}" | CLAUDE_PROJECT_DIR="$PW6" py "$H/ledger.py"
echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"s6\",\"cwd\":\"$PW6\"}" | CLAUDE_PROJECT_DIR="$PW6" py "$H/until-done.py" > /dev/null
py - "$D/plan.json" "$D/plan2.json" <<'PY'
import json,sys; r=json.load(open(sys.argv[1],encoding="utf-8")); r["units"][1].update(status="pass", agent_calls=7); r["units"][2]["status"]="running"; json.dump(r,open(sys.argv[2],"w",encoding="utf-8"))
PY
RC=0; OUT=$(st --put routing.json "$(cat "$D/plan2.json")" < /dev/null 2>&1) || RC=$?
[ "$RC" = 0 ] && same "$(ppath "$OUT")" "$E6/routing.json" && [ "$(ptail "$OUT")" = " (hook fields are the hooks': ignored agent_calls on unit 2)" ] || { echo "FAIL k6 the put of a forged agent_calls: exit $RC, printed '$OUT'"; exit 1; }
py - "$E6/routing.json" <<'PY' || { echo "FAIL hook-owned fields lost on a re-put of the same run"; exit 1; }
import json,sys; r=json.load(open(sys.argv[1],encoding="utf-8")); u=r["units"][1]
assert u["status"]=="pass" and u["agent_calls"]==5, u   # the new JSON set agent_calls 7: the hook's count stays (k1)
assert u["agent_input"]==3316 and u["agent_output"]==2004 and u["agents"]==["st1"] and u["agent_models"]==["m-a","m-b"], u
assert u["agent_by_model"]=={"m-a":{"calls":4,"input":2317,"output":1005},"m-b":{"calls":1,"input":999,"output":999}}, u
assert r["blocks"]==1 and r["last_block"] and r["units"][2]["status"]=="running" and "agent_output" not in r["units"][2], r
print("PASS --put routing.json again for the same run keeps the SubagentStop tokens on step 2 (agent_input / output / models / by_model / agents) and the gate's blocks + last_block; a field the new JSON sets (agent_calls 7) does not win: the put line names it (k1, k6)")
PY
RC=0; OUT=$(st --unit 2 status=pass verify='no gaps' escalated=true budget_turns=15 'files=["src/a.js","src/b.js"]' 'override={"from":"mechanical","to":"build","by":"user"}' 'check=12 passing' blocked_by=null 2>&1) || RC=$?
[ "$RC" = 0 ] && echo "$OUT" | grep -qF 'unit 2/3 · build·opus · pass · verify no gaps · escalated · override mechanical→build · "build route"' && py - "$E6/routing.json" <<'PY' && echo "PASS --unit 2 key=value …: merged into step 2 only, values typed as JSON when they parse (true, 15, a list, an object, null) else text; agent_* untouched; prints the step's line" || { echo "FAIL --unit merge: exit $RC, printed '$OUT'"; exit 1; }
import json,sys; r=json.load(open(sys.argv[1],encoding="utf-8")); u=r["units"][1]
assert u["status"]=="pass" and u["verify"]=="no gaps" and u["escalated"] is True and u["budget_turns"]==15 and isinstance(u["budget_turns"],int), u
assert u["files"]==["src/a.js","src/b.js"] and u["override"]=={"from":"mechanical","to":"build","by":"user"} and u["check"]=="12 passing" and u["blocked_by"] is None, u
assert u["agent_output"]==2004 and u["agent_calls"]==5 and r["units"][0]=={"id":1,"title":"decide","tier":"judgment","model":"session","status":"pass"} and r["units"][2]["status"]=="running", r
PY
S1=$(snap "$E6"); rc=""
RC=0; OUT=$(st --unit 9 status=pass 2>&1) || RC=$?; rc="$rc $RC:$OUT"
RC=0; OUT=$(st --unit 2 agent_output=0 2>&1) || RC=$?; rc="$rc $RC:${OUT%%:*}"
RC=0; OUT=$(st --unit 2 status 2>&1) || RC=$?; rc="$rc $RC:${OUT%%:*}"
[ "$rc" = " 1:unit refused: no unit 9 in routing.json (units: 1, 2, 3) 1:unit refused 1:unit refused" ] && [ "$(snap "$E6")" = "$S1" ] && echo "PASS --unit refuses an unknown id (names the known ones), a hook-owned field (agent_output) and a word without '=': exit 1, routing.json unchanged" || { echo "FAIL --unit refusals: '$rc'"; exit 1; }
RC=0; OUT=$(st --run needs_human='which rounding rule?' active=false 2>&1) || RC=$?
[ "$RC" = 0 ] && echo "$OUT" | grep -qF "run st-run · dial safe · closed · until-done · steps 2 pass · 0 blocked · 1 open · needs_human: which rounding rule?" && py - "$E6/routing.json" <<'PY' && echo "PASS --run key=value …: top-level fields (needs_human as text, active=false as a boolean), the steps and the gate's blocks untouched; prints the run's line" || { echo "FAIL --run: exit $RC, printed '$OUT'"; exit 1; }
import json,sys; r=json.load(open(sys.argv[1],encoding="utf-8"))
assert r["needs_human"]=="which rounding rule?" and r["active"] is False and r["blocks"]==1 and [u["status"] for u in r["units"]]==["pass","pass","running"], r
PY
S2=$(snap "$E6"); rc=""
for kv in blocks=0 last_block=null check_error=null 'units=[]' oops; do RC=0; OUT=$(st --run "$kv" 2>&1) || RC=$?; rc="$rc $RC:${OUT%%:*}"; done
RC=0; OUT=$(cd "$D/sd/fresh" && env -u CLAUDE_PROJECT_DIR bash "$H/py.sh" "$H/ledger.py" --run active=false 2>&1) || RC=$?; rc="$rc $RC:${OUT%% in *}"
[ "$rc" = " 1:run refused 1:run refused 1:run refused 1:run refused 1:run refused 1:run refused: no routing.json" ] && [ "$(snap "$E6")" = "$S2" ] && [ ! -e "$E4/routing.json" ] && echo "PASS --run refuses the gate's blocks / last_block / check_error, units (that is --put or --unit) and a word without '='; with no routing.json it refuses and creates none" || { echo "FAIL --run refusals: '$rc'"; exit 1; }
st --get routing.json > "$D/got.json"; ( cd "$D" && CLAUDE_PROJECT_DIR="$PW6" py "$H/ledger.py" --get pending.json ) > "$D/gotp.json"
mkdir -p "$D/st/none"; K7=$(key "$(wp "$D/st/none")"); OUT=$(cd "$D/st/none" && env -u CLAUDE_PROJECT_DIR bash "$H/py.sh" "$H/ledger.py" --get routing.json)
[ "$OUT" = "{}" ] && [ ! -e "$HOME/.claude/smartuse/projects/$K7" ] && py - "$D/got.json" "$E6/routing.json" "$D/gotp.json" <<'PY' && echo "PASS --get routing.json / pending.json prints the stored file (CLAUDE_PROJECT_DIR wins over the cwd); {} for a repo with no state, creating nothing" || { echo "FAIL --get: printed '$OUT' for a repo without state"; exit 1; }
import json,sys; assert json.load(open(sys.argv[1],encoding="utf-8"))==json.load(open(sys.argv[2],encoding="utf-8")); assert json.load(open(sys.argv[3],encoding="utf-8"))["task"]=="Á中文"
PY
[ "$(others)" = "$O0" ] && [ -z "$(ls -A "$D/st/proj")" ] && echo "PASS every --put / --unit / --run / --get above wrote in the keyed dir only: no other file under HOME changed, nothing in the repo" || { echo "FAIL a state write landed outside $E6"; others; ls -A "$D/st/proj"; exit 1; }
# the hooks read what --put wrote: run-plan's close (--run active=false above, then --put pending.json) -> the Stop hook writes the ledger
# line and archives routing.json with its tokens; the next run's plan (another started_at) then starts clean over the closed run's file
st --put pending.json '{"skill":"run-plan","task":"st-run","mode":"safe","started_at":"2026-02-01T00:00:00Z","self_check":"2/3"}' < /dev/null > /dev/null
echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"s6\",\"transcript_path\":\"$TW\",\"cwd\":\"$PW6\"}" | CLAUDE_PROJECT_DIR="$PW6" py "$H/ledger.py"
py - "$L" "$E6" <<'PY' || { echo "FAIL the Stop hook did not consume the --put pending.json / archive the run"; ls -R "$E6"; exit 1; }
import json,sys,pathlib; r=json.loads(open(sys.argv[1],encoding="utf-8").read().splitlines()[-1]); E=pathlib.Path(sys.argv[2])
assert r["skill"]=="run-plan" and r["task"]=="st-run" and r["session_id"]=="s6" and r["self_check"]=="2/3", r
a=json.load(open(E/"runs"/"2026-02-01T00-00-00Z_st-run.json",encoding="utf-8")); assert not (E/"pending.json").exists()
assert a["active"] is False and a["closed_at"] and a["needs_human"]=="which rounding rule?" and a["units"][1]["agent_output"]==2004 and a["units"][1]["verify"]=="no gaps", a
print("PASS the Stop hook reads what --put wrote: the run-plan pending.json becomes the ledger line, routing.json is archived under runs/ with step 2's tokens")
PY
py - "$D/plan.json" "$D/plan3.json" <<'PY'
import json,sys; r=json.load(open(sys.argv[1],encoding="utf-8")); r["started_at"]="2026-03-01T00:00:00Z"; json.dump(r,open(sys.argv[2],"w",encoding="utf-8"))
PY
st --put routing.json < "$D/plan3.json" > /dev/null   # stdin works for a plan too
py - "$E6/routing.json" <<'PY' || { echo "FAIL a new run inherited the closed run's tokens or block count"; exit 1; }
import json,sys; r=json.load(open(sys.argv[1],encoding="utf-8"))
assert r["started_at"]=="2026-03-01T00:00:00Z" and r["active"] is True and not any(k in r for k in ("blocks","last_block","check_error","needs_human")), r
assert not any(k.startswith("agent") for u in r["units"] for k in u), r["units"]
print("PASS --put routing.json for a new run (another started_at) over the closed run's file starts clean: no blocks, no needs_human, no agent tokens carried over")
PY
[ "$(others | grep -vF '.claude/smartuse/ledger.jsonl:')" = "$(echo "$O0" | grep -vF '.claude/smartuse/ledger.jsonl:')" ] && [ -z "$(ls -A "$D/st/proj")" ] && [ -z "$(ls -A "$E6" | grep '\.tmp$')" ] && echo "PASS after the whole run only the keyed dir (and the Stop hook's ledger line) changed; no .tmp file left behind" || { echo "FAIL files changed outside $E6 or a .tmp was left: $(ls -A "$E6")"; exit 1; }
# --- 0.7.8 F4: --put routing.json never takes the hooks' fields (UNIT_OWNED per step, RUN_OWNED on top). The stored value of the same run
# stays, a key with no stored value is dropped, a first put or a new run starts with none; exit 0, and the put line names what the JSON
# held with another value: " (hook fields are the hooks': ignored agent_output on unit 1, blocks)". A put that held none prints the 0.7.7 line.
# Its own project (HF) so the keyed-dir-only checks above stay as they were. The hooks are the real ones: SubagentStop attaches, until-done blocks.
mkdir -p "$D/st/hf"; PWH=$(wp "$D/st/hf"); KH=$(key "$PWH"); EH="$HOME/.claude/smartuse/projects/$KH"
hf() { ( cd "$D/st/hf" && env -u CLAUDE_PROJECT_DIR bash "$H/py.sh" "$H/ledger.py" "$@" ); }
hfget() { hf --get routing.json | tr -d '\r'; }
jsame() { py -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1],encoding="utf-8"))==json.load(open(sys.argv[2],encoding="utf-8")) else 1)' "$1" "$2"; }   # two JSON files hold the same value
hfstop() { echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"hf\",\"cwd\":\"$PWH\"}" | CLAUDE_PROJECT_DIR="$PWH" py "$H/until-done.py" | tr -d '\r'; }
HFA='"active":true,"task":"hf","dial":"safe","until_done":true'
# k5: a first put (no file) with every hook-owned key: all dropped, the lookalike names (k7) stored as given
RC=0; OUT=$(hf --put routing.json "{$HFA,\"started_at\":\"2026-04-01T00:00:00Z\",\"blocks\":6,\"last_block\":\"2026-04-01T00:00:00Z\",\"check_error\":{\"sig\":\"x\",\"n\":2},\"units\":[{\"id\":1,\"title\":\"a\",\"status\":\"running\",\"agent_output\":999999,\"agent_calls\":9,\"agents\":[\"zz\"]},{\"id\":2,\"title\":\"b\",\"status\":\"pending\",\"agent_note\":\"n\",\"blocks_note\":\"bn\",\"agents_planned\":3}]}" < /dev/null 2>&1) || RC=$?
[ "$RC" = 0 ] && same "$(ppath "$OUT")" "$EH/routing.json" && [ "$(ptail "$OUT")" = " (hook fields are the hooks': ignored agent_calls on unit 1, agent_output on unit 1, agents on unit 1, blocks, last_block, check_error)" ] && py - "$EH/routing.json" <<'PY' && echo "PASS k5 / k7 a first --put with hook-owned keys (3 on step 1, blocks / last_block / check_error on top) stores none, exit 0, and names them; agent_note / blocks_note / agents_planned (names that only look alike) are stored as given" || { echo "FAIL k5 first put: exit $RC, printed '$OUT'"; exit 1; }
import json,sys; r=json.load(open(sys.argv[1],encoding="utf-8"))
owned=("agent_calls","agent_input","agent_output","agent_models","agent_by_model","agents")
assert not any(k in r for k in ("blocks","last_block","check_error")) and not any(k in owned for u in r["units"] for k in u), r
assert r["units"][1]["agent_note"]=="n" and r["units"][1]["blocks_note"]=="bn" and r["units"][1]["agents_planned"]==3 and r["units"][0]["status"]=="running", r
PY
# k4: the real gate: with blocks:6 not stored, the next Stop is still blocked, and it counts 1
OUT=$(hfstop)
case "$OUT" in *'"decision": "block"'*) ;; *) echo "FAIL k4 the until-done gate let a Stop through after a put that held blocks:6: '$OUT'"; exit 1;; esac
# the real SubagentStop attaches step 1's tokens (the running one)
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"hf\",\"agent_id\":\"hf1\",\"agent_transcript_path\":\"$TW\",\"cwd\":\"$PWH\"}" | CLAUDE_PROJECT_DIR="$PWH" py "$H/ledger.py"
py - "$EH/routing.json" <<'PY' && echo "PASS k4 / hooks' own writes: until-done blocked the next Stop (blocks 1, not the 6 the put held) and SubagentStop attached step 1's tokens (agent_output 2004, agent_calls 5) after a put that tried to set both" || { echo "FAIL the hooks' writes after the first put"; exit 1; }
import json,sys; r=json.load(open(sys.argv[1],encoding="utf-8")); u=r["units"][0]
assert r["blocks"]==1 and r["last_block"] and "check_error" not in r, r
assert u["agent_output"]==2004 and u["agent_calls"]==5 and u["agents"]==["hf1"], u
PY
# the R1 repro: blocks / check_error on top and a forged agent_output on step 1, same run -> the stored values stay, the line names all three
hfget > "$D/hf-base.json"   # the file as the hooks left it: the puts below that hold only hook fields must leave it as it is (the same JSON)
RC=0; OUT=$(hf --put routing.json "{$HFA,\"started_at\":\"2026-04-01T00:00:00Z\",\"blocks\":6,\"check_error\":{\"sig\":\"y\",\"n\":9},\"units\":[{\"id\":1,\"title\":\"a\",\"status\":\"running\",\"agent_output\":999999},{\"id\":2,\"title\":\"b\",\"status\":\"pending\",\"agent_note\":\"n\",\"blocks_note\":\"bn\",\"agents_planned\":3}]}" < /dev/null 2>&1) || RC=$?
[ "$RC" = 0 ] && same "$(ppath "$OUT")" "$EH/routing.json" && [ "$(ptail "$OUT")" = " (hook fields are the hooks': ignored agent_output on unit 1, blocks, check_error)" ] && hfget > "$D/hf-now.json" && jsame "$D/hf-now.json" "$D/hf-base.json" && echo "PASS the R1 repro: --put with blocks:6, a check_error and units[0].agent_output:999999 for the same run keeps the stored blocks 1, no check_error and agent_output 2004 (the file is, as JSON, what the hooks left), exit 0, and the line names the three" || { echo "FAIL R1 repro: exit $RC, printed '$OUT'"; exit 1; }
# k2: a stale lower agent_output and a changed agent_by_model -> the stored ones stay (the field order is the tuple's)
RC=0; OUT=$(hf --put routing.json "{$HFA,\"started_at\":\"2026-04-01T00:00:00Z\",\"units\":[{\"id\":1,\"title\":\"a\",\"status\":\"running\",\"agent_output\":5,\"agent_by_model\":{\"zz\":{\"calls\":1,\"input\":1,\"output\":1}}},{\"id\":2,\"title\":\"b\",\"status\":\"pending\",\"agent_note\":\"n\",\"blocks_note\":\"bn\",\"agents_planned\":3}]}" < /dev/null 2>&1) || RC=$?
[ "$RC" = 0 ] && [ "$(ptail "$OUT")" = " (hook fields are the hooks': ignored agent_output on unit 1, agent_by_model on unit 1)" ] && py - "$EH/routing.json" <<'PY' && echo "PASS k2 a stale lower agent_output and a changed agent_by_model in the JSON: the stored ones stay, both named" || { echo "FAIL k2: exit $RC, printed '$OUT'"; exit 1; }
import json,sys; u=json.load(open(sys.argv[1],encoding="utf-8"))["units"][0]
assert u["agent_output"]==2004 and u["agent_by_model"]=={"m-a":{"calls":4,"input":2317,"output":1005},"m-b":{"calls":1,"input":999,"output":999}}, u
PY
# k3: blocks 0, last_block null, check_error null -> blocks is still 1, last_block as stored, no check_error
RC=0; OUT=$(hf --put routing.json "{$HFA,\"started_at\":\"2026-04-01T00:00:00Z\",\"blocks\":0,\"last_block\":null,\"check_error\":null,\"units\":[{\"id\":1,\"title\":\"a\",\"status\":\"running\"},{\"id\":2,\"title\":\"b\",\"status\":\"pending\",\"agent_note\":\"n\",\"blocks_note\":\"bn\",\"agents_planned\":3}]}" < /dev/null 2>&1) || RC=$?
[ "$RC" = 0 ] && [ "$(ptail "$OUT")" = " (hook fields are the hooks': ignored blocks, last_block, check_error)" ] && hfget > "$D/hf-now.json" && jsame "$D/hf-now.json" "$D/hf-base.json" && echo "PASS k3 blocks 0 / last_block null / check_error null in the JSON: blocks is still 1, last_block as stored, no check_error (a null is a value too: named)" || { echo "FAIL k3: exit $RC, printed '$OUT'"; exit 1; }
# k8: step 1 put with its id as text keeps its tokens (the match is by str(id)); an honest carry-back (--get, a status changed, --put) holds equal values: no tail, the 0.7.7 line
RC=0; OUT=$(hf --put routing.json "{$HFA,\"started_at\":\"2026-04-01T00:00:00Z\",\"units\":[{\"id\":\"1\",\"title\":\"a\",\"status\":\"pass\"},{\"id\":2,\"title\":\"b\",\"status\":\"pending\",\"agent_note\":\"n\",\"blocks_note\":\"bn\",\"agents_planned\":3}]}" < /dev/null 2>&1) || RC=$?
[ "$RC" = 0 ] && [ -z "$(ptail "$OUT")" ] && py - "$EH/routing.json" <<'PY' && echo "PASS k8 step 1 put with id \"1\" (text) after 1 (number): its tokens and the run's blocks stay; a put that holds no hook field prints no tail" || { echo "FAIL k8 id as text: exit $RC, printed '$OUT'"; exit 1; }
import json,sys; r=json.load(open(sys.argv[1],encoding="utf-8")); u=r["units"][0]
assert u["id"]=="1" and u["status"]=="pass" and u["agent_output"]==2004 and u["agents"]==["hf1"] and r["blocks"]==1, r
PY
hfget | py -c 'import json,sys; r=json.load(sys.stdin); r["units"][1]["status"]="running"; sys.stdout.write(json.dumps(r))' > "$D/hf-back.json"
RC=0; OUT=$(hf --put routing.json < "$D/hf-back.json" 2>&1) || RC=$?
[ "$RC" = 0 ] && [ "${OUT%% → *}" = "put routing.json" ] && [ -z "$(ptail "$OUT")" ] && same "$(ppath "$OUT")" "$EH/routing.json" && py - "$EH/routing.json" "$D/hf-back.json" <<'PY' && echo "PASS k6 an honest --get, status changed, --put back (equal hook fields carried): exit 0, exactly the 0.7.7 line (no tail), status written, hook fields as they were" || { echo "FAIL k6 ordinary re-put: exit $RC, printed '$OUT'"; exit 1; }
import json,sys; a=json.load(open(sys.argv[1],encoding="utf-8")); b=json.load(open(sys.argv[2],encoding="utf-8")); assert a==b and a["units"][1]["status"]=="running" and a["blocks"]==1 and a["units"][0]["agent_output"]==2004, a
PY
# k4 again, a NEW run (another started_at): agent_output:999 and blocks:6 are not stored, a step with no id loses its agent_calls (named by position),
# the real gate blocks the next Stop (blocks 1, not 6), no token of the old run is carried; the old run's stored tokens and blocks are named as dropped (R4: six, then the count)
RC=0; OUT=$(hf --put routing.json "{$HFA,\"started_at\":\"2026-04-02T00:00:00Z\",\"blocks\":6,\"units\":[{\"id\":1,\"title\":\"a\",\"status\":\"running\",\"agent_output\":999},{\"id\":2,\"title\":\"b\",\"status\":\"pending\",\"agent_note\":\"n\",\"blocks_note\":\"bn\",\"agents_planned\":3},{\"title\":\"c\",\"status\":\"pending\",\"agent_calls\":3}]}" < /dev/null 2>&1) || RC=$?
[ "$RC" = 0 ] && [ "$(ptail "$OUT")" = " (hook fields are the hooks': ignored agent_output on unit 1, agent_calls on unit #3, blocks; dropped agent_calls on unit 1, agent_input on unit 1, agent_output on unit 1, agent_models on unit 1, agent_by_model on unit 1, agents on unit 1, and 2 more)" ] && py - "$EH/routing.json" <<'PY' || { echo "FAIL k4 new run: exit $RC, printed '$OUT'"; exit 1; }
import json,sys; r=json.load(open(sys.argv[1],encoding="utf-8"))
assert r["started_at"]=="2026-04-02T00:00:00Z" and not any(k in r for k in ("blocks","last_block","check_error")), r
owned=("agent_calls","agent_input","agent_output","agent_models","agent_by_model","agents")
assert not any(k in owned for u in r["units"] for k in u), r["units"]
PY
OUT=$(hfstop); case "$OUT" in *'"decision": "block"'*) ;; *) echo "FAIL k4 new run: the gate let a Stop through after a put that held blocks:6: '$OUT'"; exit 1;; esac
[ "$(hfget | py -c 'import json,sys; print(json.load(sys.stdin)["blocks"])' | tr -d '\r')" = 1 ] && echo "PASS k4 a new run whose JSON holds agent_output:999 and blocks:6 stores neither (a step with no id is named by position); the real until-done gate blocks the next Stop and counts 1" || { echo "FAIL k4 new run: blocks is not 1"; exit 1; }
# m1: a mutation kept as a case. A copy of ledger.py with the 0.7.7 line put back ("the input wins": a key the JSON sets is kept as given) fails k1;
# the real one passes it. k1run: stored agent_calls 5 -> a put of the same run that holds 7 -> what is stored.
k1run() { mkdir -p "$2"; local sd; sd=$(cd "$2" && env -u CLAUDE_PROJECT_DIR bash "$H/py.sh" "$1" --state-dir --create)
  printf '%s' '{"task":"k1","started_at":"2026-05-01T00:00:00Z","units":[{"id":1,"status":"running","agent_calls":5}]}' > "$sd/routing.json"
  ( cd "$2" && env -u CLAUDE_PROJECT_DIR bash "$H/py.sh" "$1" --put routing.json '{"task":"k1","started_at":"2026-05-01T00:00:00Z","units":[{"id":1,"status":"pass","agent_calls":7}]}' < /dev/null > /dev/null )
  py -c 'import json,sys; print(json.load(open(sys.argv[1],encoding="utf-8"))["units"][0]["agent_calls"])' "$sd/routing.json" | tr -d '\r'; }
mkdir -p "$D/mut"; py - "$H/ledger.py" "$D/mut/ledger.py" <<'PY'
import sys; s=open(sys.argv[1],encoding="utf-8").read()
call="        ignored, dropped = keep_hook_fields(obj, units, old, same)\n"
old77=("        ignored, dropped = [], []\n        if same:\n"
       "            for k in RUN_OWNED:\n                if k in old and k not in obj:\n                    obj[k] = old[k]\n"
       "            by_id = {str(u.get('id')): u for u in units_of(old) if u.get('id') is not None}\n"
       "            for u in units:\n                o = by_id.get(str(u.get('id'))) if u.get('id') is not None else None\n"
       "                if o:\n                    for k in UNIT_OWNED:\n                        if k in o and k not in u:\n                            u[k] = o[k]\n")
assert s.count(call)==1; open(sys.argv[2],"w",encoding="utf-8").write(s.replace(call,old77))
PY
[ "$(k1run "$H/ledger.py" "$D/st/k1r")" = 5 ] && [ "$(k1run "$D/mut/ledger.py" "$D/st/k1m")" = 7 ] && echo "PASS m1 the mutation (the input wins, as in 0.7.7) fails k1 (stored 7, not the hook's 5); ledger.py passes it" || { echo "FAIL m1: ledger.py kept '$(k1run "$H/ledger.py" "$D/st/k1r")', the 0.7.7 mutant kept '$(k1run "$D/mut/ledger.py" "$D/st/k1m")'"; exit 1; }
# --- 0.7.8 F4, R4 fix round. (1) max_blocks is the loop's bound, not a hook field, and no skill command may move it: --put drops it (the stored
# value of the same run stays), --run refuses it, and the two readers (until-done, heartbeat) take anything that is not an int >= 1 as the default 6.
# (2) a put that drops a stored hook value (a step left out, an id renamed, a new task or started_at) names it: "dropped agent_output on unit 1".
# (3) the unit id in the tail is cleaned (clean_text, 40). Every case runs and the block fails once at its end (r4f), so one red run shows them all.
r4f=0; r4bad() { echo "FAIL $1"; r4f=1; }
U1='[{"id":1,"title":"a","status":"pending"}]'
newrun() { hf --put routing.json "{$HFA,\"started_at\":\"$1\"$2,\"units\":${3:-$U1}}" < /dev/null 2>&1; }   # $1 started_at, $2 extra top-level JSON (",\"k\":v"), $3 units
hfhas() { hfget | py -c 'import json,sys; sys.exit(0 if sys.argv[1] in json.load(sys.stdin) else 1)' "$1"; }
hfmb() { hfget | py -c 'import json,sys; print(json.dumps(json.load(sys.stdin).get("max_blocks","absent")))' | tr -d '\r'; }
gateblocks() { OUT=$(hfstop); case "$OUT" in *'"decision": "block"'*) return 0;; esac; return 1; }
hbline() { printf '%s' "{\"hook_event_name\":\"UserPromptSubmit\",\"session_id\":\"hfh\",\"cwd\":\"$PWH\"}" | CLAUDE_PROJECT_DIR="$PWH" py "$H/heartbeat.py"; printf '%s' "{\"hook_event_name\":\"Stop\",\"session_id\":\"hfh\",\"stop_hook_active\":false,\"cwd\":\"$PWH\"}" | CLAUDE_PROJECT_DIR="$PWH" py "$H/heartbeat.py"; CLAUDE_PROJECT_DIR="$PWH" py "$H/heartbeat.py" --line | tr -d '\r'; }
for mb in 0.5 -1; do   # k9 / k10: a put that holds a max_blocks the gate would read as 0 (int(0.5)) or as already used up (-1)
  rm -f "$EH/routing.json"; RC=0; OUT=$(newrun 2026-05-01T00:00:00Z ",\"max_blocks\":$mb") || RC=$?
  if [ "$RC" = 0 ] && [ "$(ptail "$OUT")" = " (hook fields are the hooks': ignored max_blocks)" ] && ! hfhas max_blocks && gateblocks; then
    echo "PASS k9/k10 --put routing.json with max_blocks:$mb: not stored (named), exit 0, and the real until-done gate blocks the next Stop"
  else r4bad "k9/k10 put max_blocks $mb: exit $RC, printed '$OUT', stored max_blocks $(hfmb), gate: $(hfstop | head -c 60)"; fi
done
newrun 2026-05-02T00:00:00Z "" > /dev/null   # k11: --run max_blocks=-1 is refused, and nothing changes
RC=0; OUT=$(hf --run max_blocks=-1 2>&1) || RC=$?
if [ "$RC" = 1 ] && [ "${OUT%%:*}" = "run refused" ] && ! hfhas max_blocks && gateblocks; then
  echo "PASS k11 --run max_blocks=-1 is refused (exit 1, 'run refused: max_blocks: …'), nothing stored, the real gate blocks the next Stop"
else r4bad "k11 --run max_blocks=-1: exit $RC, printed '$OUT', stored max_blocks $(hfmb)"; fi
newrun 2026-05-03T00:00:00Z "" > /dev/null   # k12: a valid max_blocks that is stored (a hand edit) stays through a put that holds 0, then through one that holds none
hfget | py -c 'import json,sys; r=json.load(sys.stdin); r["max_blocks"]=3; sys.stdout.write(json.dumps(r))' > "$D/hf-mb.json"; cp "$D/hf-mb.json" "$EH/routing.json"
RC=0; OUT=$(newrun 2026-05-03T00:00:00Z ',"max_blocks":0') || RC=$?; TA=$(ptail "$OUT"); M1=$(hfmb)
RC2=0; OUT=$(newrun 2026-05-03T00:00:00Z '') || RC2=$?; TB=$(ptail "$OUT"); M2=$(hfmb)
if [ "$RC$RC2" = 00 ] && [ "$TA" = " (hook fields are the hooks': ignored max_blocks)" ] && [ "$M1" = 3 ] && [ -z "$TB" ] && [ "$M2" = 3 ] && gateblocks; then
  echo "PASS k12 a stored max_blocks 3 stays through a put of the same run that holds max_blocks:0 (named) and through one that holds none (no tail)"
else r4bad "k12 stored max_blocks: exit $RC/$RC2, tails '$TA' / '$TB', stored $M1 / $M2"; fi
py - "$H/ledger.py" <<'PY' && echo "PASS k12 RUN_FIXED is (max_blocks,) and is not in RUN_OWNED" || r4bad "k12 RUN_FIXED is not (max_blocks,)"
import sys; ns={}; exec(compile(open(sys.argv[1],encoding="utf-8").read().replace("\nmain()\n","\n"),"ledger","exec"),ns)
assert ns["RUN_FIXED"]==("max_blocks",) and "max_blocks" not in ns["RUN_OWNED"]
PY
# k9b: the heartbeat's mirror of the gate reads max_blocks the same way: a bad one is the default 6, so the Stop is "working" (the gate will
# block); a valid one that is used up still lets the turn end (control)
for mb in 0 -1 0.5 '"x"' true null '[]'; do
  printf '%s' "{\"active\":true,\"task\":\"hb\",\"until_done\":true,\"max_blocks\":$mb,\"blocks\":0,\"units\":[{\"id\":1,\"status\":\"pending\"}]}" > "$EH/routing.json"
  HL=$(hbline); case "$HL" in "smartuse · working"*"loop block 0/6"*) echo "PASS k9b heartbeat: max_blocks $mb reads as 6: '$HL'";; *) r4bad "k9b heartbeat with max_blocks $mb: '$HL'";; esac
done
printf '%s' '{"active":true,"task":"hb","until_done":true,"max_blocks":2,"blocks":2,"units":[{"id":1,"status":"pending"}]}' > "$EH/routing.json"
HL=$(hbline); case "$HL" in "smartuse · waiting on you"*"loop block 2/2"*) echo "PASS k9b heartbeat: a valid max_blocks 2, used up, lets the turn end";; *) r4bad "k9b heartbeat control, max_blocks 2 / blocks 2: '$HL'";; esac
# k13: dropped stored hook values are named. The stored run is written the way the hooks leave it (steps with tokens, blocks 2).
S2U='{"active":true,"task":"hf","dial":"safe","until_done":true,"started_at":"2026-05-20T00:00:00Z","blocks":2,"units":[{"id":1,"title":"a","status":"running","agent_output":11},{"id":2,"title":"b","status":"pending","agent_output":5}]}'
dropcase() { # $1 label, $2 the stored file, $3 the put, $4 the expected tail
  printf '%s' "$2" > "$EH/routing.json"; RC=0; OUT=$(hf --put routing.json "$3" < /dev/null 2>&1) || RC=$?
  if [ "$RC" = 0 ] && [ "$(ptail "$OUT")" = "$4" ]; then echo "PASS k13 $1: exit 0, '$4'"; else r4bad "k13 $1: exit $RC, printed '$OUT', expected tail '$4'"; fi; }
TL=" (hook fields are the hooks':"
dropcase "a step left out (same run, step 2 gone)" "$S2U" "{$HFA,\"started_at\":\"2026-05-20T00:00:00Z\",\"units\":[{\"id\":1,\"title\":\"a\",\"status\":\"running\"}]}" "$TL dropped agent_output on unit 2)"
dropcase "an id renamed (1 -> 1b)" "$S2U" "{$HFA,\"started_at\":\"2026-05-20T00:00:00Z\",\"units\":[{\"id\":\"1b\",\"title\":\"a\",\"status\":\"running\"},{\"id\":2,\"title\":\"b\",\"status\":\"pending\"}]}" "$TL dropped agent_output on unit 1)"
dropcase "a new task" "$S2U" "{${HFA/\"task\":\"hf\"/\"task\":\"hf2\"},\"started_at\":\"2026-05-20T00:00:00Z\",\"units\":[{\"id\":1,\"status\":\"running\"},{\"id\":2,\"status\":\"pending\"}]}" "$TL dropped agent_output on unit 1, agent_output on unit 2, blocks)"
dropcase "a new started_at" "$S2U" "{$HFA,\"started_at\":\"2026-05-21T00:00:00Z\",\"units\":[{\"id\":1,\"status\":\"running\"},{\"id\":2,\"status\":\"pending\"}]}" "$TL dropped agent_output on unit 1, agent_output on unit 2, blocks)"
dropcase "a put that both refuses a value and drops one (same run)" "$S2U" "{$HFA,\"started_at\":\"2026-05-20T00:00:00Z\",\"units\":[{\"id\":1,\"title\":\"a\",\"status\":\"running\",\"agent_output\":5}]}" "$TL ignored agent_output on unit 1; dropped agent_output on unit 2)"
S8='{"active":true,"task":"hf","dial":"safe","until_done":true,"started_at":"2026-05-20T00:00:00Z","blocks":2,"last_block":"2026-05-20T01:00:00Z","units":[{"id":1,"title":"a","status":"running","agent_calls":1,"agent_input":2,"agent_output":3,"agent_models":["m"],"agent_by_model":{"m":{"calls":1,"input":2,"output":3}},"agents":["x"]}]}'
dropcase "eight stored values lost: six named, the rest counted" "$S8" "{${HFA/\"task\":\"hf\"/\"task\":\"hf2\"},\"started_at\":\"2026-05-20T00:00:00Z\",\"units\":[{\"id\":1,\"status\":\"running\"}]}" "$TL dropped agent_calls on unit 1, agent_input on unit 1, agent_output on unit 1, agent_models on unit 1, agent_by_model on unit 1, agents on unit 1, and 2 more)"
# k14: the unit id goes into the tail cleaned (clean_text, 40): ESC, BEL and a newline each become a space, the id is cut at 40, one line comes out
rm -f "$EH/routing.json"
BAD=$(py -c 'import json; print(json.dumps({"active":True,"task":"hf","until_done":True,"started_at":"2026-05-30T00:00:00Z","units":[{"id":"2\u001b[31mRED\u0007\n"+"x"*50,"agent_calls":1}]}))' | tr -d '\r')
X29=$(printf '%029d' 0 | tr 0 x)
RC=0; OUT=$(hf --put routing.json "$BAD" < /dev/null 2>&1) || RC=$?
if [ "$RC" = 0 ] && [ "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" = 1 ] && [ "$(ptail "$OUT")" = "$TL ignored agent_calls on unit 2 [31mRED  $X29)" ]; then
  echo "PASS k14 a unit id holding ESC / BEL / a newline prints as one clean line, cut at 40 characters"
else r4bad "k14 control characters in a unit id: exit $RC, printed $(printf '%s' "$OUT" | od -c | head -5 | tr -s ' ' | tr '\n' ' ')"; fi
printf '%s' "$BAD" > "$EH/routing.json"   # the stored run holds agent_calls on that unit (a first put would have dropped it)
RC=0; OUT=$(hf --put routing.json "{${HFA/\"task\":\"hf\"/\"task\":\"hf3\"},\"started_at\":\"2026-05-31T00:00:00Z\",\"units\":[{\"id\":1,\"status\":\"running\"}]}" < /dev/null 2>&1) || RC=$?
if [ "$RC" = 0 ] && [ "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" = 1 ] && [ "$(ptail "$OUT")" = "$TL dropped agent_calls on unit 2 [31mRED  $X29)" ]; then
  echo "PASS k14 the same id in a dropped-value name is cleaned too"
else r4bad "k14 control characters in a dropped unit's id: exit $RC, printed $(printf '%s' "$OUT" | od -c | head -5 | tr -s ' ' | tr '\n' ' ')"; fi
[ "$r4f" = 0 ] || { echo "FAIL the R4 fix-round cases above"; exit 1; }
# --unit and --run still refuse the hook-owned keys exactly as before (the pins at the state block above stay unedited); and the fields the hooks write are
# the ones the put keeps: UNIT_OWNED / RUN_OWNED are read from the module, so a key added to a tuple is covered by the put without another edit
py - "$H/ledger.py" <<'PY' && echo "PASS the put keeps exactly the module's tuples: UNIT_OWNED (6 per-step keys) and RUN_OWNED (blocks, last_block, check_error)" || { echo "FAIL the owned tuples changed"; exit 1; }
import sys; ns={}; exec(compile(open(sys.argv[1],encoding="utf-8").read().replace("\nmain()\n","\n"),"ledger","exec"),ns)
assert ns["UNIT_OWNED"]==("agent_calls","agent_input","agent_output","agent_models","agent_by_model","agents") and ns["RUN_OWNED"]==("blocks","last_block","check_error")
PY
# the hook reads the MSYS path form too: on Windows "/c/Users/x/t.jsonl" inside the event JSON (Git Bash converts arguments and
# environment variables, not JSON strings) is opened as "C:/Users/x/t.jsonl"; "/tmp/..." and "C:/..." are left alone, elsewhere nothing changes
py - "$H/ledger.py" <<'PY'
import os,sys; ns={}; exec(compile(open(sys.argv[1],encoding="utf-8").read().replace("\nmain()\n","\n"),"ledger","exec"),ns); np=ns["native_path"]
assert os.name=="nt" or np("/c/Users/x/t.jsonl")=="/c/Users/x/t.jsonl", "must be a no-op off Windows"
os.name="nt"; assert np("/c/Users/x/t.jsonl")=="C:/Users/x/t.jsonl" and np("/tmp/tmp.X/t.jsonl")=="/tmp/tmp.X/t.jsonl" and np("C:/Users/x")=="C:/Users/x" and np("")=="" and np(None) is None
print("PASS native_path: /c/Users/x -> C:/Users/x on Windows only; /tmp/... and C:/... untouched")
PY
# --- 0.7.3 F1: two Stop hooks at once must leave one line. A hook that renamed pending.json to pending.<pid>.claimed reads it; while the other
# hook still holds a handle for its own rename, that read raises PermissionError (Windows sharing violation). It is retried (5 x 20 ms) and the
# claimed file is deleted only when its content is bad; one still unreadable after 5 tries is left, bytes unchanged (D-YK24).
# L2..L7 load the hook in process (as above) and stand in for Path.read_text of the claimed file (a pass-through wrapper that counts the reads);
# L1 also holds a real handle (hold.py, Windows only) and asserts 2 or more reads, so it fails when the read lands after the release.
# L6 (0.7.3 fix round A): content too deeply nested for the parser raises RecursionError, not ValueError: bad content, deleted as bad JSON is.
# L7: a leftover pending.<this pid>.claimed (a reused PID after the 5-try path) must not block the next claim: os.replace, not os.rename.
cat > "$D/l.py" <<'PY'
import os, sys, json, pathlib, tempfile, time, subprocess
src, case = sys.argv[1], sys.argv[2]
ns = {}; exec(compile(open(src, encoding="utf-8").read().replace("\nmain()\n", "\n"), "ledger", "exec"), ns)
tmp = pathlib.Path(tempfile.mkdtemp(dir=os.environ["HOME"])); proj = tmp / "proj"; proj.mkdir()
ns["PROJECTS"] = tmp / "projects"; ns["LEDGER"] = tmp / "ledger.jsonl"   # the hook's own globals, pointed at the temp HOME
os.environ["CLAUDE_PROJECT_DIR"] = str(proj)
sdir = ns["state_dir"](proj, create=True); pending = sdir / "pending.json"; claimed = sdir / f"pending.{os.getpid()}.claimed"
raw = b'{"skill": ' if case == "L4" else b"[" * 100000 if case == "L6" else ('{"skill":"make-prompt","task":"%s","mode":"quick","started_at":"2026-01-01T00:00:00Z"}' % case).encode()
if case == "L7":
    claimed.write_bytes(b"stale bytes left by an earlier hook that had this PID")   # a 5-try leftover under this very PID (Windows PID reuse)
pending.write_bytes(raw)
holder = None
if case == "L1":   # a real handle on pending.json (Windows only), as hold.py opens it; hold.py ends about 30 ms after a claimed name appears
    ready = tmp / "l1.ready"
    holder = subprocess.Popen([sys.executable, sys.argv[3], str(pending), str(ready)])
    for _ in range(200):
        if ready.exists():
            break
        time.sleep(0.05)
    assert ready.exists(), "L1: the helper never got its handle"
reads = []; orig = pathlib.Path.read_text
def fake(self, *a, **k):
    if self.name.endswith(".claimed"):
        reads.append(1)
        if (case == "L2" and len(reads) <= 2) or case == "L3":
            raise PermissionError(13, "sharing violation")
        if case == "L5":
            raise FileNotFoundError(2, "the other hook's rename took the file")
    return orig(self, *a, **k)
pathlib.Path.read_text = fake
err = None; t0 = time.time()
try:
    ns["on_stop"]({"session_id": "s-" + case, "transcript_path": "", "cwd": str(proj)})
except Exception as e:
    err = e
dt = time.time() - t0; pathlib.Path.read_text = orig
lines = [json.loads(l) for l in ns["LEDGER"].read_text(encoding="utf-8").splitlines()] if ns["LEDGER"].exists() else []
n = len([r for r in lines if r.get("task") == case]); left = sorted(os.listdir(sdir))
hrc = holder.wait(timeout=30) if holder else 0
assert err is None, ("the hook raised", err)
if case == "L1":
    assert hrc == 0, ("the helper did not see a claimed name", hrc)
    assert len(reads) >= 2 and n == 1 and left == [], (n, len(reads), left)
    print("PASS L1: pending.json held open with delete access (a rename in progress), released about 30 ms after the claim -> %d reads (the first ones hit the held handle), one line, no pending.json, no claimed file left" % len(reads))
elif case == "L6":
    assert n == 0 and len(reads) == 1 and left == [], (n, len(reads), left)
    print("PASS L6: nesting too deep for the parser (RecursionError, '[' * 100000) -> no line, one read, claimed file deleted")
elif case == "L7":
    assert n == 1 and left == [], (n, len(reads), left)
    print("PASS L7: a stale pending.<this pid>.claimed already there -> the claim still works: one line for the fresh task, no pending or claimed file left")
elif case == "L2":
    assert n == 1 and len(reads) == 3 and left == [], (n, len(reads), left)
    print("PASS L2: claimed file unreadable twice (PermissionError) then readable -> one line after 3 reads, no claimed file left")
elif case == "L3":
    assert n == 0 and len(reads) == 5 and left == [claimed.name] and claimed.read_bytes() == raw and dt < 2.0, (n, len(reads), left, dt)   # 0.8.0 T0: 5 tries of 20 ms; 0.5 s failed once on a busy macOS runner (0.504 s), 2 s still catches a wait that does not stop
    print("PASS L3: claimed file unreadable on all 5 tries -> no line, exactly 5 reads, file left with its bytes, wait %.0f ms" % (dt * 1000))
elif case == "L4":
    assert n == 0 and len(reads) == 1 and left == [], (n, len(reads), left)
    print("PASS L4: broken JSON in the claimed file -> no line, one read, claimed file deleted")
elif case == "L5":
    assert n == 0 and len(reads) == 1 and left == [claimed.name] and claimed.read_bytes() == raw, (n, len(reads), left)
    print("PASS L5: claimed file gone (FileNotFoundError: the other hook's rename took it) -> no line, one read, nothing created or deleted")
PY
cat > "$D/hold.py" <<'PY'
import ctypes, ctypes.wintypes as w, sys, time, pathlib
path, ready = sys.argv[1], pathlib.Path(sys.argv[2]); d = pathlib.Path(path).parent
k = ctypes.WinDLL("kernel32", use_last_error=True)
k.CreateFileW.restype = w.HANDLE; k.CreateFileW.argtypes = [w.LPCWSTR, w.DWORD, w.DWORD, w.LPVOID, w.DWORD, w.DWORD, w.HANDLE]
k.CloseHandle.argtypes = [w.HANDLE]
h = k.CreateFileW(path, 0x80000000 | 0x00010000, 7, None, 3, 0x80, None)   # read + delete access, share read/write/delete, open existing: what a rename in progress holds
if h in (None, ctypes.c_void_p(-1).value):
    sys.exit("cannot open " + path)
ready.write_text("held")
end = time.time() + 20
while time.time() < end and (d / "pending.json").exists() and not list(d.glob("pending.*.claimed")):   # a claimed name appears (pending.json is gone too: the hook may delete a claimed file between two polls)
    time.sleep(0.001)
time.sleep(0.03)   # let go about 30 ms after a claimed name appears: the hook's first read comes within microseconds, so a busy machine still sees 2 or more reads (the retry waits 20 ms)
k.CloseHandle(h)
sys.exit(0 if time.time() < end else 2)
PY
if [ "$(py -c 'import os; print(os.name)')" = nt ]; then
  py "$D/l.py" "$H/ledger.py" L1 "$(wp "$D/hold.py")" || { echo "FAIL L1 (see the assertion above)"; exit 1; }   # in process, with the real handle from hold.py and a counting wrapper on Path.read_text
else
  echo "SKIP L1 held handle: Windows only"
fi
for c in L2 L3 L4 L5 L6 L7; do py "$D/l.py" "$H/ledger.py" $c || { echo "FAIL $c (see the assertion above)"; exit 1; }; done
# --- ledger.py --view (0.7.7 V1): look B = --report's table, then the --receipts block of each run-plan run shown, each read from that run's
# own archive (runs/<started_at>_<task>.json in the state dir its project_path gives), or `steps: not kept (<archive>)`; a last block `running now`
# while this project's routing.json is active. Read only. The ledger is anyone's data: a line it cannot print is skipped and counted, a printed field is
# cleaned. Own temp HOMEs (one per case) and a small invented fixture (vbuild.py: three projects, tokens invented, the steps of the repo's public
# example run); the paths in the output are made stable by norm.py (the HOME shown as ~, the sample-repo state key as <key>).
EXJ="$H/../../../bench/results-example/2026-10-21-csv-export/routing-archived.json"; [ -f "$EXJ" ] || { echo "FAIL the repo's example run is not at $EXJ"; exit 1; }; EXJ=$(wp "$EXJ")
mkdir -p "$D/vp/sample-repo" "$D/vp/shop-api" "$D/vp/docs-site"; VKEY=$(key "$(wp "$D/vp/sample-repo")")
cat > "$D/norm.py" <<'PY'
import sys
t = sys.stdin.read().replace("\r", "").replace("\\", "/")
for a, b in ((sys.argv[1], "~"), (sys.argv[2], "<key>")):
    t = t.replace(a, b)
sys.stdout.buffer.write(t.encode("utf-8"))   # bytes: no CRLF on Windows
PY
cat > "$D/vbuild.py" <<'PY'
"""Fixture builder for the --view cases of ledger-test.sh. usage: vbuild.py <mode> <home> <example routing-archived.json> <dir sample-repo> <dir shop-api> <dir docs-site>
Writes only under <home>/.claude/smartuse/. The data is invented except the steps of the repo's public example run; every token cell is invented."""
import sys, json, re, pathlib, datetime
mode, home, ex = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
proj = dict(zip(("sample-repo", "shop-api", "docs-site"), map(pathlib.Path, sys.argv[4:7])))
SM = home / ".claude" / "smartuse"


def key(p):
    return re.sub(r"[^A-Za-z0-9._-]", "-", str(pathlib.Path(p).resolve())).lstrip("-")


def safe(s):
    return "".join(c if c.isalnum() or c in "-_." else "-" for c in str(s))[:80]


def line(project, task, skill, mode, start, dur_s, calls, t_in, t_out, check, path=None):
    t0 = datetime.datetime.strptime(start, "%Y-%m-%dT%H:%M:%SZ")
    end = (t0 + datetime.timedelta(seconds=dur_s)).strftime("%Y-%m-%dT%H:%M:%SZ")
    cr, cc = int(t_in * 0.82), int(t_in * 0.16)
    tokens = {"claude-fable-5-1": {"input": t_in - cr - cc, "output": t_out, "cache_read": cr, "cache_create": cc, "calls": calls}}
    return {"ts": end, "project": project, "project_path": str(proj[project].resolve()) if path is None else path, "session_id": "s-" + task,
            "skill": skill, "task": task, "mode": mode, "started_at": start, "duration_s": dur_s, "assistant_calls": calls, "tokens": tokens,
            "total_input": t_in, "total_output": t_out, "self_check": check, "corrections": None, "notes": "test fixture"}


def archive(project, task, start, edit=None):
    run = json.loads(ex.read_text(encoding="utf-8"))
    run["task"], run["started_at"] = task, start
    if edit:
        edit(run)
    d = SM / "projects" / key(proj[project]) / "runs"
    d.mkdir(parents=True, exist_ok=True)
    (d / f"{safe(start)}_{safe(task)}.json").write_text(json.dumps(run, indent=2), encoding="utf-8")


def write(rows):
    SM.mkdir(parents=True, exist_ok=True)
    (SM / "ledger.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows), encoding="utf-8")


EX = [line("sample-repo", "csv-export-orders", "make-prompt", "quick", "2026-10-21T15:13:36Z", 144, 6, 186420, 9310, "14/14"),
      line("sample-repo", "csv-export-orders", "run-plan", "safe", "2026-10-21T15:16:00Z", 384, 22, 1203800, 21650, "5/6")]
if mode == "example":      # the repo's example run: its six steps archived, and two ledger lines rebuilt from its README (2.4 and 6.4 minutes)
    archive("sample-repo", "csv-export-orders", "2026-10-21T15:16:00Z")
    write(EX)
elif mode == "nosteps":    # the run-plan run's own archive is gone; another run of the same task has one (another start time)
    archive("sample-repo", "csv-export-orders", "2026-10-22T09:00:00Z", edit=lambda r: r["units"][0].__setitem__("title", "OTHER-RUN-STEP"))
    write(EX + [line("sample-repo", "csv-export-orders", "living-docs", "", "2026-10-21T15:24:00Z", 70, 4, 91200, 3100, "")])
elif mode == "many":       # 14 runs, 5 tasks, 3 projects; three run-plan runs: two keep their steps, one does not
    R = [line("sample-repo", "csv-export-orders", "make-prompt", "quick", "2026-10-21T15:13:36Z", 144, 6, 186420, 9310, "14/14"),
         line("sample-repo", "csv-export-orders", "run-plan", "safe", "2026-10-21T15:16:00Z", 384, 22, 1203800, 21650, "5/6"),
         line("sample-repo", "csv-export-orders", "living-docs", "", "2026-10-21T15:24:00Z", 70, 4, 91200, 3100, ""),
         line("shop-api", "invoice-pdf", "make-prompt", "full", "2026-10-22T09:02:10Z", 410, 11, 402900, 18700, "13/14"),
         line("shop-api", "invoice-pdf", "run-plan", "aggressive", "2026-10-22T09:10:00Z", 1260, 61, 3980400, 64200, "8/9"),
         line("shop-api", "invoice-pdf", "living-docs", "", "2026-10-22T09:33:00Z", 95, 5, 110300, 4100, ""),
         line("shop-api", "login-rate-limit", "make-prompt", "quick", "2026-10-23T13:40:00Z", 130, 5, 150100, 7200, "14/14"),
         line("shop-api", "login-rate-limit", "run-plan", "safe", "2026-10-23T13:43:00Z", 520, 30, 1700500, 28800, "6/6"),
         line("docs-site", "docs-refresh", "make-prompt", "quick", "2026-10-24T08:00:00Z", 120, 4, 98000, 5200, "12/14"),
         line("docs-site", "docs-refresh", "run-plan", "off", "2026-10-24T08:03:00Z", 300, 18, 905000, 17100, "4/4"),
         line("docs-site", "docs-refresh", "living-docs", "", "2026-10-24T08:10:00Z", 60, 3, 70500, 2600, ""),
         line("docs-site", "nav-cleanup", "make-prompt", "quick", "2026-10-25T10:00:00Z", 100, 4, 88000, 4100, "14/14"),
         line("sample-repo", "csv-export-orders", "living-docs", "", "2026-10-26T11:00:00Z", 55, 3, 64000, 2400, ""),
         line("sample-repo", "nav-cleanup", "make-prompt", "quick", "2026-10-27T10:00:00Z", 90, 3, 80000, 3900, "14/14")]
    archive("sample-repo", "csv-export-orders", "2026-10-21T15:16:00Z")
    archive("shop-api", "invoice-pdf", "2026-10-22T09:10:00Z", edit=lambda r: r["units"].__setitem__(slice(None), r["units"][:5]))
    archive("docs-site", "docs-refresh", "2026-10-24T08:03:00Z", edit=lambda r: r["units"].__setitem__(slice(None), r["units"][:4]))   # login-rate-limit: no archive
    write(R)
elif mode == "paths":      # run-plan lines whose project_path cannot lead to a state folder, and one whose folder has no state folder yet
    gone = str(proj["docs-site"].resolve()) + "-gone"
    P = [("empty", ""), ("relative", "."), ("dotdot", str(proj["sample-repo"].resolve()) + "/../docs-site"), ("gone", gone), ("none", None), ("nostate", str(proj["shop-api"].resolve()))]
    rows = []
    for i, (name, pp) in enumerate(P):
        r = line("sample-repo", "path-" + name, "run-plan", "safe", f"2026-10-21T15:1{i}:00Z", 60, 2, 1000, 100, "1/1", path="x")
        if pp is None:
            del r["project_path"]
        else:
            r["project_path"] = pp
        rows.append(r)
    archive("sample-repo", "path-relative", "2026-10-21T15:11:00Z")   # what "." (the cwd) or ".." would reach, if a line's path were followed
    archive("docs-site", "path-dotdot", "2026-10-21T15:12:00Z")
    write(rows)
else:
    sys.exit("unknown mode " + mode)
PY
vuse() { VH="$D/$1"; mkdir -p "$VH"; VHP=$(HOME="$VH" py -c 'import os,pathlib; print(pathlib.Path(os.environ["HOME"]).as_posix())'); }   # VH: the HOME of this case; VHP: the HOME as the interpreter prints it
vmk() { py "$D/vbuild.py" "$1" "$(wp "$VH")" "$EXJ" "$(wp "$D/vp/sample-repo")" "$(wp "$D/vp/shop-api")" "$(wp "$D/vp/docs-site")"; }
vled() { ( cd "$D/vp/sample-repo" && env -u CLAUDE_PROJECT_DIR HOME="$VH" bash "$H/py.sh" "$H/ledger.py" "$@" < /dev/null ); }   # ledger.py in this case's HOME, as the Bash tool runs it: from the repo, CLAUDE_PROJECT_DIR unset
vexpect() { f="$1"; what="$2"; shift 2; vled "$@" | py "$D/norm.py" "$VHP" "$VKEY" > "$D/vact.txt"; if diff "$f" "$D/vact.txt" > "$D/vdiff.txt"; then echo "PASS $what"; else echo "FAIL $what:"; cat "$D/vdiff.txt"; exit 1; fi; }
vlines() { vled "$@" | tr -d '\r'; }   # the output with LF endings (Windows Python prints CRLF)
# p1, p2 (pins, green before and after the change: their text was taken from 0.7.6's ledger.py): --report and --receipts print what they printed
vuse vh1; vmk example
cat > "$D/pin-report.txt" <<'TXT'
ledger: 2 tasks  (~/.claude/smartuse/ledger.jsonl)
| when | project | skill | mode | task | min | fresh-in | cache-read | out | self-check |
|---|---|---|---|---|---|---|---|---|---|
| 2026-10-21T15:16 | sample-repo | make-prompt | quick | csv-export-orders | 2.4 | 33,556 | 152,864 | 9,310 | 14/14 |
| 2026-10-21T15:22 | sample-repo | run-plan | safe | csv-export-orders | 6.4 | 216,685 | 987,115 | 21,650 | 5/6 |
median total-in 695,110 (mostly cache reads) · median out 15,480 · total out 30,960
by skill/mode (median out): make-prompt/quick 9,310 (n=1) · run-plan/safe 21,650 (n=1)
TXT
vexpect "$D/pin-report.txt" "p1 --report on the fixture: the table and its two closing lines, byte for byte as 0.7.6 printed them (the report is now report_lines, which --view calls too)" --report
cat > "$D/pin-receipts.txt" <<'TXT'
receipts: csv-export-orders · dial safe · started 2026-10-21T15:16:00Z · closed · 6 steps  (~/.claude/smartuse/projects/<key>/runs/2026-10-21T15-16-00Z_csv-export-orders.json)
| # | step | tier | model | override | outcome | esc | verify | calls | in | out | check |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Route decision confirmed (path, colu | judgment | fable |  | pass |  |  |  |  |  | decisions.md: decision line written 2026 |
| 2 | src/routes/orders-export.js: toCsv() | build | fable |  | pass |  | no gaps | 5 | 110.7k | 2.7k | npm run lint: clean (exit 0); sanity row |
| 3 | Mount export router in src/server.js | build | fable |  | pass |  | no gaps | 5 | 107.6k | 1.2k | curl export.csv: 200 text/csv, header +  |
| 4 | tests/orders-export.test.js (unit +  | build | fable |  | pass |  | no gaps | 3 | 64.6k | 1.6k | npm test: Tests 6 passed, 6 total (2 sui |
| 5 | Docs: DEV.md + USER.md + README line | mechanical | haiku |  | pass |  |  | 3 | 72.8k | 4.5k | grep 'orders/export.csv' README.md:5 hit |
| 6 | Commit by path, move task folder, /l | judgment | fable |  | blocked |  |  |  |  |  | blocked: run-plan never commits; user's  |
steps 5 pass · 1 blocked · 0 open · agent tokens in 355.8k / out 10.0k · delegated out 10.0k (100% of agent output) on claude-fable-5-1, claude-haiku-5-5, claude-sonnet-5-5
TXT
vexpect "$D/pin-receipts.txt" "p2 --receipts <task> on the fixture: header, six step rows, closing line, byte for byte as 0.7.6 printed them (run_block is shared with --view)" --receipts csv-export-orders
# w1: look B on the fixture = the repo's example run as S1 rendered it
cat > "$D/gold-b.txt" <<'TXT'
ledger: 2 tasks  (~/.claude/smartuse/ledger.jsonl)
| when | project | skill | mode | task | min | fresh-in | cache-read | out | self-check |
|---|---|---|---|---|---|---|---|---|---|
| 2026-10-21T15:16 | sample-repo | make-prompt | quick | csv-export-orders | 2.4 | 33,556 | 152,864 | 9,310 | 14/14 |
| 2026-10-21T15:22 | sample-repo | run-plan | safe | csv-export-orders | 6.4 | 216,685 | 987,115 | 21,650 | 5/6 |
median total-in 695,110 (mostly cache reads) · median out 15,480 · total out 30,960
by skill/mode (median out): make-prompt/quick 9,310 (n=1) · run-plan/safe 21,650 (n=1)

receipts: csv-export-orders · dial safe · started 2026-10-21T15:16:00Z · closed · 6 steps  (~/.claude/smartuse/projects/<key>/runs/2026-10-21T15-16-00Z_csv-export-orders.json)
| # | step | tier | model | override | outcome | esc | verify | calls | in | out | check |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Route decision confirmed (path, colu | judgment | fable |  | pass |  |  |  |  |  | decisions.md: decision line written 2026 |
| 2 | src/routes/orders-export.js: toCsv() | build | fable |  | pass |  | no gaps | 5 | 110.7k | 2.7k | npm run lint: clean (exit 0); sanity row |
| 3 | Mount export router in src/server.js | build | fable |  | pass |  | no gaps | 5 | 107.6k | 1.2k | curl export.csv: 200 text/csv, header +  |
| 4 | tests/orders-export.test.js (unit +  | build | fable |  | pass |  | no gaps | 3 | 64.6k | 1.6k | npm test: Tests 6 passed, 6 total (2 sui |
| 5 | Docs: DEV.md + USER.md + README line | mechanical | haiku |  | pass |  |  | 3 | 72.8k | 4.5k | grep 'orders/export.csv' README.md:5 hit |
| 6 | Commit by path, move task folder, /l | judgment | fable |  | blocked |  |  |  |  |  | blocked: run-plan never commits; user's  |
steps 5 pass · 1 blocked · 0 open · agent tokens in 355.8k / out 10.0k · delegated out 10.0k (100% of agent output) on claude-fable-5-1, claude-haiku-5-5, claude-sonnet-5-5
TXT
vexpect "$D/gold-b.txt" "w1 --view on the fixture = look B: today's --report table, then the --receipts block of the run-plan row" --view
# w2: the block under the table IS what --receipts prints for that run (the same closing line), six step rows; the exit status is 0
vlines --view | sed -n '/^receipts:/,$p' > "$D/v-block.txt"; vlines --receipts csv-export-orders > "$D/r-block.txt"; rc=0; vled --view > /dev/null 2>&1 || rc=$?
[ "$rc" = 0 ] && cmp -s "$D/v-block.txt" "$D/r-block.txt" && [ "$(grep -c '^| [1-6] |' "$D/v-block.txt")" = 6 ] && grep -q '^steps 5 pass · 1 blocked · 0 open' "$D/v-block.txt" && echo "PASS w2 --view's run block equals --receipts <task> for the same run (six step rows, the same closing line), exit 0" || { echo "FAIL w2 (rc $rc):"; diff "$D/v-block.txt" "$D/r-block.txt" || true; exit 1; }
# w3 + w4: a run-plan line whose own archive is gone prints `steps: not kept (<archive>)`; the other run of the same task (another start time, with its own archive) is never shown in its place
vuse vh2; vmk nosteps
cat > "$D/gold-nosteps.txt" <<'TXT'
ledger: 3 tasks  (~/.claude/smartuse/ledger.jsonl)
| when | project | skill | mode | task | min | fresh-in | cache-read | out | self-check |
|---|---|---|---|---|---|---|---|---|---|
| 2026-10-21T15:16 | sample-repo | make-prompt | quick | csv-export-orders | 2.4 | 33,556 | 152,864 | 9,310 | 14/14 |
| 2026-10-21T15:22 | sample-repo | run-plan | safe | csv-export-orders | 6.4 | 216,685 | 987,115 | 21,650 | 5/6 |
| 2026-10-21T15:25 | sample-repo | living-docs |  | csv-export-orders | 1.2 | 16,416 | 74,784 | 3,100 |  |
median total-in 186,420 (mostly cache reads) · median out 9,310 · total out 34,060
by skill/mode (median out): make-prompt/quick 9,310 (n=1) · run-plan/safe 21,650 (n=1) · living-docs/ 3,100 (n=1)

steps: not kept (2026-10-21T15-16-00Z_csv-export-orders.json)
TXT
vexpect "$D/gold-nosteps.txt" "w3 a run-plan line with no archive of its own -> 'steps: not kept (<archive name>)' under the table, no block, nothing else changes" --view
vlines --view | grep -q '^steps: not kept' && ! vlines --view | grep -q "OTHER-RUN-STEP" && [ -f "$VH/.claude/smartuse/projects/$VKEY/runs/2026-10-22T09-00-00Z_csv-export-orders.json" ] && echo "PASS w4 a second archived run of the same task with another start time exists and is not shown under the first line (never the nearest run, never a guess)" || { echo "FAIL w4 the other run's step was shown"; exit 1; }
# w5: a half line, a line that is a list, a line with no task: the readable ones are shown (the line with no task too), `2 lines unreadable`, no traceback, exit 0
vuse vh3; vmk example
printf '%s\n' '{"ts":"2026-10-21T15:2' '[1, 2]' '{"ts":"2026-10-22T08:00:00Z","project":"sample-repo","skill":"living-docs","mode":"","started_at":"2026-10-22T08:00:00Z","duration_s":60,"tokens":{},"total_input":10,"total_output":5}' >> "$VH/.claude/smartuse/ledger.jsonl"
rc=0; vled --view > "$D/vo.txt" 2> "$D/ve.txt" || rc=$?; tr -d '\r' < "$D/vo.txt" > "$D/vo2.txt"
[ "$rc" = 0 ] && [ ! -s "$D/ve.txt" ] && grep -qx '2 lines unreadable' "$D/vo2.txt" && [ "$(grep -c '^| 2026' "$D/vo2.txt")" = 3 ] && grep -qF '| 2026-10-22T08:00 | sample-repo | living-docs |  |  | 1.0 | 0 | 0 | 5 |  |' "$D/vo2.txt" && [ "$(grep -c '^receipts:' "$D/vo2.txt")" = 1 ] && ! grep -q Traceback "$D/vo2.txt" "$D/ve.txt" && echo "PASS w5 a half line and a list line -> '2 lines unreadable'; the two runs and the line with no task are shown, the run's block too; no traceback, exit 0" || { echo "FAIL w5 (rc $rc):"; cat "$D/vo2.txt" "$D/ve.txt"; exit 1; }
printf '%s\n' '{"ts":"2026-10-22T08:05:00Z","project":"sample-repo","skill":"living-docs","task":"t","duration_s":"60","total_input":10,"total_output":5}' '{"ts":"2026-10-22T08:06:00Z","skill":"living-docs","task":"t","duration_s":60,"tokens":{"m":{"input":"x"}},"total_input":10,"total_output":5}' >> "$VH/.claude/smartuse/ledger.jsonl"
vlines --view | grep -qx '4 lines unreadable' && echo "PASS w5b a line whose duration is a string and a line whose tokens cannot be added are counted as unreadable too (not a traceback)" || { echo "FAIL w5b:"; vlines --view; exit 1; }
printf '%s\n' '{"ts":"2026-10-22T08:07:00Z","project":"sample-repo","skill":"living-docs","task":"t","duration_s":60,"total_input":10,"total_output":NaN}' >> "$VH/.claude/smartuse/ledger.jsonl"
vlines --view | grep -qx '5 lines unreadable' && echo "PASS w5c a NaN count is unreadable (the median would raise), not a traceback" || { echo "FAIL w5c:"; vlines --view; exit 1; }
# w5d (0.8.2): --report on the same ledger (five bad lines) skips and counts them in --view's words: no traceback, exit 0, the same table rows, `5 lines unreadable`
rc=0; vled --report > "$D/ro.txt" 2> "$D/re.txt" || rc=$?; tr -d '' < "$D/ro.txt" > "$D/ro2.txt"
[ "$rc" = 0 ] && [ ! -s "$D/re.txt" ] && grep -qx '5 lines unreadable' "$D/ro2.txt" && [ "$(grep -c '^| 2026' "$D/ro2.txt")" = "$(vlines --view | grep -c '^| 2026')" ] && ! grep -q Traceback "$D/ro2.txt" "$D/re.txt" && echo "PASS w5d --report skips and counts bad ledger lines like --view ('5 lines unreadable'), same table rows, no traceback, exit 0" || { echo "FAIL w5d (rc $rc):"; cat "$D/ro2.txt" "$D/re.txt"; exit 1; }
# w6: a task name of 300 characters with an escape character and a newline: one row, the escape and the newline become spaces, the cap holds
vuse vh4; vmk example
py - "$VH/.claude/smartuse/ledger.jsonl" <<'PY'
import json, sys
r = json.loads(open(sys.argv[1], encoding="utf-8").read().splitlines()[0])
r.update(ts="2026-10-22T08:00:00Z", skill="living-docs", mode="", task="x" * 30 + "\x1b[31m\nred" + "y" * 262, project="sample\x1b[0m-repo")
open(sys.argv[1], "a", encoding="utf-8").write(json.dumps(r) + "\n")
PY
vlines --view > "$D/vo2.txt"
[ "$(grep -c '^| 2026' "$D/vo2.txt")" = 3 ] && ! grep -q "$(printf '\033')" "$D/vo2.txt" && grep -qF '| sample [0m-repo | living-docs |  | xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx [31m redy | 2.4 |' "$D/vo2.txt" && echo "PASS w6 a 300-character task with an escape and a newline: one row, escape and newline are spaces, cut at 40 characters; a project name is cleaned the same way" || { echo "FAIL w6:"; cat -A "$D/vo2.txt" | head -12; exit 1; }
# w7: --view N, --view <word>, --view all, both together; a word that matches nothing; a bad N or option is refused
vuse vh5; vmk many
rows() { vlines "$@" | grep -c '^| 2026'; }
[ "$(rows --view)" = 10 ] && [ "$(vlines --view | grep -E '^(receipts:|steps: not kept)' | cut -d' ' -f1-3)" = "$(printf '%s\n' 'receipts: invoice-pdf ·' 'steps: not kept' 'receipts: docs-refresh ·')" ] && vlines --view | grep -qx 'steps: not kept (2026-10-23T13-43-00Z_login-rate-limit.json)' && echo "PASS w7 --view: the last 10 of 14 runs; a block per run-plan row shown, in table order (two kept, one not kept)" || { echo "FAIL w7 default:"; vlines --view | cut -c1-120; exit 1; }
[ "$(rows --view 3)" = 3 ] && [ "$(vlines --view 3 | grep -c '^receipts:')" = 0 ] && [ "$(rows --view invoice-pdf)" = 3 ] && [ "$(vlines --view invoice-pdf | grep -c '^receipts: invoice-pdf')" = 1 ] && [ "$(rows --view all)" = 14 ] && [ "$(vlines --view all | grep -c '^receipts:')" = 3 ] && [ "$(vlines --view all | grep -c '^steps: not kept')" = 1 ] && [ "$(rows --view 2 docs)" = 2 ] && [ "$(vlines --view 2 docs | grep -c '^receipts: docs-refresh')" = 1 ] && echo "PASS w7 --view 3 (the last three rows) · --view <task word> (only that task's three rows and its block) · --view all (14 rows, three blocks, one 'not kept') · --view 2 docs (the last two runs of tasks holding 'docs')" || { echo "FAIL w7 N / word / all"; exit 1; }
OUT=$(vlines --view nonesuch); rc=0; vled --view 0 > /dev/null 2> "$D/ve0.txt" || rc=$?; rc2=0; vled --view --json > /dev/null 2> "$D/ve1.txt" || rc2=$?
echo "$OUT" | grep -qx 'no run of a task holding "nonesuch"' && [ "$rc" = 1 ] && [ "$rc2" = 1 ] && grep -q '^view refused: N must be 1 or more' "$D/ve0.txt" && grep -q '^view refused: unknown option' "$D/ve1.txt" && echo "PASS w7 a word that matches nothing says so; --view 0 and an option it does not know are refused (exit 1, one line on stderr)" || { echo "FAIL w7 refusals (rc $rc $rc2):"; echo "$OUT"; cat "$D/ve0.txt" "$D/ve1.txt"; exit 1; }
# w8: an empty and a missing ledger print today's two lines, as --report does; nothing is made
vuse vh6; OUT=$(vlines --view); [ "$OUT" = "ledger: empty (no task recorded yet)" ] && [ "$OUT" = "$(vlines --report)" ] && [ -z "$(ls -A "$VH")" ] || { echo "FAIL w8 missing ledger: '$OUT'"; exit 1; }
vuse vh7; mkdir -p "$VH/.claude/smartuse"; : > "$VH/.claude/smartuse/ledger.jsonl"; OUT=$(vlines --view); [ "$OUT" = "ledger: empty" ] && [ "$OUT" = "$(vlines --report)" ] && echo "PASS w8 a missing and an empty ledger print --report's own two lines (ledger: empty (no task recorded yet) / ledger: empty); nothing is made" || { echo "FAIL w8 empty ledger: '$OUT'"; exit 1; }
# w9: a run in progress (this project's routing.json, active) and no ledger line for it yet: a last block `running now`; a word that does not name it leaves it out
vuse vh8; vled --put routing.json '{"active":true,"task":"live-task","dial":"safe","started_at":"2026-10-28T10:00:00Z","units":[{"id":1,"title":"decide","tier":"judgment","model":"session","status":"pass"},{"id":2,"title":"build it","tier":"build","model":"opus","status":"running"},{"id":3,"title":"test it","tier":"build","model":"opus","status":"pending"}]}' > /dev/null
vlines --view > "$D/vo2.txt"
[ "$(sed -n 1,3p "$D/vo2.txt" | tr '\n' '|')" = 'ledger: empty (no task recorded yet)||running now|' ] && grep -q '^receipts: live-task · dial safe · started 2026-10-28T10:00:00Z · active · 3 steps' "$D/vo2.txt" && [ "$(grep -c '^| [1-3] |' "$D/vo2.txt")" = 3 ] && grep -q '^steps 1 pass · 0 blocked · 2 open' "$D/vo2.txt" && ! vlines --view nomatch | grep -q 'running now' && vlines --view live | grep -qx 'running now' && echo "PASS w9 an active routing.json and no ledger line: 'running now' and its three steps; a word that does not name the run leaves the block out, one that does keeps it" || { echo "FAIL w9:"; cat "$D/vo2.txt"; exit 1; }
# w10 + w11: --view writes nothing (every file under the HOME and the projects keeps its bytes; no folder is made for a project_path that has none), and a project_path that is empty, missing, relative, holds `..`, or names a folder that is gone gives `steps: not kept`
vuse vh9; vmk paths; NOSTATE="$VH/.claude/smartuse/projects/$(key "$(wp "$D/vp/shop-api")")"
vled --view > /dev/null; S0=$(snap "$VH"); S1=$(snap "$D/vp")   # the first call may write py.sh's interpreter hint; the snapshots come after it
vlines --view > "$D/vo2.txt"; vlines --view all > /dev/null; vlines --view path-gone > /dev/null; vlines --view 2 > /dev/null; rc=0; vled --view > /dev/null 2>&1 || rc=$?
grep -q '^ledger: 6 tasks' "$D/vo2.txt" && [ "$(snap "$VH")" = "$S0" ] && [ "$(snap "$D/vp")" = "$S1" ] && [ ! -e "$NOSTATE" ] && echo "PASS w10 five --view calls: every file under the HOME and the projects has the same hash, and no state folder was made for a project_path that had none" || { echo "FAIL w10 something was written or made"; exit 1; }
[ "$rc" = 0 ] && [ "$(grep -c '^steps: not kept' "$D/vo2.txt")" = 6 ] && ! grep -q '^receipts:' "$D/vo2.txt" && ! grep -q Traceback "$D/vo2.txt" && echo "PASS w11 a project_path that is empty, missing, '.', holds '..', is gone, or has no state folder -> 'steps: not kept' (6 of 6), never another project's run; no exception, exit 0" || { echo "FAIL w11 (rc $rc):"; cat "$D/vo2.txt"; exit 1; }
# w12: a dict KEY in a run (the model names under agent_by_model) is as much the model's words as a value: escape codes and a newline in a key print as
# spaces, a key is cut at 200 characters like the strings inside a run; the finished run's steps and the `running now` block alike (T3 finding 1, 0.7.7)
vuse vh11; vmk example
py - "$VH/.claude/smartuse/projects/$VKEY" <<'PY'
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
p = next((d / "runs").glob("*.json")); r = json.loads(p.read_text(encoding="utf-8"))
r["units"][1]["agent_by_model"] = {"claude-x\x1b]0;PWNED\x07\x1b[2J": {"calls": 1, "input": 10, "output": 5000}, "claude-y\nFORGED-LINE": {"calls": 1, "input": 10, "output": 4000},
                                    "k" * 500: {"calls": 1, "input": 10, "output": 3000}}
p.write_text(json.dumps(r), encoding="utf-8")
(d / "routing.json").write_text(json.dumps({"active": True, "task": "live", "dial": "safe", "started_at": "2026-10-28T10:00:00Z", "units": [
    {"id": 1, "title": "t", "status": "running", "agent_output": 5, "agent_by_model": {"m\x1b[5m\nLIVE-FORGED": {"calls": 1, "input": 1, "output": 5}}}]}), encoding="utf-8")
PY
rc=0; vled --view > "$D/vo.txt" 2> "$D/ve.txt" || rc=$?; tr -d '\r' < "$D/vo.txt" > "$D/vo2.txt"
[ "$rc" = 0 ] && ! grep -q "$(printf '\033')" "$D/vo2.txt" && ! grep -q "$(printf '\007')" "$D/vo2.txt" && grep -qF 'x ]0;PWNED  [2J 50%' "$D/vo2.txt" && grep -qF 'y FORGED-LINE 40%' "$D/vo2.txt" && ! grep -q '^FORGED-LINE' "$D/vo2.txt" \
  && grep -qE 'k{200} 30%' "$D/vo2.txt" && ! grep -qE 'k{201}' "$D/vo2.txt" && grep -qx 'running now' "$D/vo2.txt" && grep -qF 'm [5m LIVE-FORGED' "$D/vo2.txt" && ! grep -q '^LIVE-FORGED' "$D/vo2.txt" && [ ! -s "$D/ve.txt" ] \
  && echo "PASS w12 an escape code, a BEL and a newline in a model key print as spaces (no forged line), a 500-character key is cut at 200; the finished run's steps and the 'running now' block alike; exit 0" || { echo "FAIL w12 (rc $rc):"; cat -A "$D/vo2.txt" | grep -i 'agent out by model' | cut -c1-300; cat "$D/ve.txt"; exit 1; }
# w13: one bad record does not blank the view: a count too large to add (10**400, 10**16: past 1e15) is an unreadable line, and the other runs print with exit 0; a lone
# surrogate in a run (as a key) cannot make the final print raise (T3 finding 2, 0.7.7)
vuse vh12; vmk example
py - "$VH/.claude/smartuse/ledger.jsonl" 400 <<'PY'
import json, sys
f = sys.argv[1]; rows = [json.loads(l) for l in open(f, encoding="utf-8").read().splitlines()]
rows[0]["total_input"] = 10 ** int(sys.argv[2])         # two lines: the median of two adds them and halves the sum
open(f, "w", encoding="utf-8").write("".join(json.dumps(r) + "\n" for r in rows))
PY
rc=0; vled --view > "$D/vo.txt" 2> "$D/ve.txt" || rc=$?; tr -d '\r' < "$D/vo.txt" > "$D/vo2.txt"
[ "$rc" = 0 ] && [ ! -s "$D/ve.txt" ] && grep -qx '1 line unreadable' "$D/vo2.txt" && grep -q '^ledger: 1 tasks' "$D/vo2.txt" && [ "$(grep -c '^| 2026' "$D/vo2.txt")" = 1 ] && grep -q '^| 2026-10-21T15:22 .* run-plan ' "$D/vo2.txt" && grep -q '^receipts: csv-export-orders' "$D/vo2.txt"   && echo "PASS w13a a line whose total_input is 10**400 is counted unreadable; the other run and its steps print, exit 0 (the median of two did not overflow)" || { echo "FAIL w13a (rc $rc):"; head -5 "$D/vo2.txt"; cat "$D/ve.txt"; exit 1; }
vuse vh12b; vmk example
py - "$VH/.claude/smartuse/ledger.jsonl" 16 <<'PY'
import json, sys
f = sys.argv[1]; rows = [json.loads(l) for l in open(f, encoding="utf-8").read().splitlines()]
rows[0]["total_input"] = 10 ** int(sys.argv[2])
open(f, "w", encoding="utf-8").write("".join(json.dumps(r) + "\n" for r in rows))
PY
vlines --view > "$D/vo2.txt"
grep -qx '1 line unreadable' "$D/vo2.txt" && grep -q '^ledger: 1 tasks' "$D/vo2.txt" && echo "PASS w13a2 a count of 10**16 (past the 1e15 bound) is an unreadable line as well" || { echo "FAIL w13a2:"; head -5 "$D/vo2.txt"; exit 1; }
vuse vh13; vmk example
py - "$VH/.claude/smartuse/projects/$VKEY" <<'PY'
import json, sys, pathlib
p = next((pathlib.Path(sys.argv[1]) / "runs").glob("*.json")); r = json.loads(p.read_text(encoding="utf-8"))
r["units"][1]["agent_by_model"] = {"\ud800": {"calls": 1, "input": 10, "output": 5}}   # JSON "\ud800": a lone surrogate, which a UTF-8 print cannot encode
p.write_text(json.dumps(r), encoding="utf-8")
PY
rc=0; vled --view > "$D/vo.txt" 2> "$D/ve.txt" || rc=$?; tr -d '\r' < "$D/vo.txt" > "$D/vo2.txt"
[ "$rc" = 0 ] && [ ! -s "$D/ve.txt" ] && grep -q '^ledger: 2 tasks' "$D/vo2.txt" && grep -q '^receipts: csv-export-orders' "$D/vo2.txt" && grep -q '^steps 5 pass' "$D/vo2.txt" \
  && echo "PASS w13b a run whose model key is a lone surrogate: the table and the run's block print, exit 0" || { echo "FAIL w13b (rc $rc):"; head -5 "$D/vo2.txt"; cat "$D/ve.txt"; exit 1; }
cat > "$D/w13c.py" <<'PY'
import os, sys, io, pathlib, tempfile, json
ns = {}; exec(compile(open(sys.argv[1], encoding="utf-8").read().replace("\nmain()\n", "\n"), "ledger", "exec"), ns)
tmp = pathlib.Path(tempfile.mkdtemp(dir=os.environ["HOME"])); ns["PROJECTS"] = tmp / "projects"; ns["LEDGER"] = tmp / "ledger.jsonl"; os.environ["CLAUDE_PROJECT_DIR"] = str(tmp)
ns["LEDGER"].write_text(json.dumps({"ts": "2026-10-21T15:16:00Z", "project": "p", "skill": "make-prompt", "task": "t", "duration_s": 60, "tokens": {}, "total_input": 10, "total_output": 5}) + "\n", encoding="utf-8")
ns["report_lines"] = lambda rows, shown: iter(["table line", "bad\ud800line"])   # whatever slips past the cleaning: the print itself must not raise
buf = io.BytesIO(); sys.stdout = io.TextIOWrapper(buf, encoding="utf-8", newline="\n")
rc = ns["view"]([]); sys.stdout.flush(); out = buf.getvalue()
sys.stdout = sys.__stdout__
assert rc == 0, rc
assert b"table line" in out and b"bad\\ud800line" in out, out
print("ok")
PY
[ "$(py "$D/w13c.py" "$H/ledger.py" 2>&1 | tail -1)" = ok ] && echo "PASS w13c a lone surrogate that reaches the final print is written as \\ud800 (backslashreplace), not an exception: rc 0 and the lines around it print" || { echo "FAIL w13c:"; py "$D/w13c.py" "$H/ledger.py" 2>&1 | tail -4; exit 1; }
# w14: a project_path that is a share or a device path (\\host\share, //host/share, \\?\..., \\.\...) is refused by its text: `steps: not kept`, and no file system call is made on it
# (a spy on os.stat / os.path.realpath / Path.resolve / Path.stat / listdir ... raises and records any call whose path holds the marker; the spy is proved on a direct call first) (T3 finding 3, 0.7.7)
cat > "$D/w14.py" <<'PY'
import os, sys, io, pathlib, tempfile, json, contextlib
B, MARK = chr(92), "spyhost"
ns = {}; exec(compile(open(sys.argv[1], encoding="utf-8").read().replace("\nmain()\n", "\n"), "ledger", "exec"), ns)
tmp = pathlib.Path(tempfile.mkdtemp(dir=os.environ["HOME"])); ns["PROJECTS"] = tmp / "projects"; ns["LEDGER"] = tmp / "ledger.jsonl"; os.environ["CLAUDE_PROJECT_DIR"] = str(tmp)
seen = []
def spy(orig, name):
    def f(*a, **k):
        if any(MARK in str(x).lower() for x in a):
            seen.append(name); raise OSError(53, "spy: the share was touched")
        return orig(*a, **k)
    return f
for mod, names in ((os, ("stat", "lstat", "listdir", "scandir")), (os.path, ("realpath", "exists", "isdir", "isfile", "samefile")),
                   (pathlib.Path, ("resolve", "stat", "exists", "is_dir", "is_file", "read_text", "glob", "iterdir")), (sys.modules.get("ntpath"), ("_getfinalpathname",))):
    for n in names:
        if mod is not None and hasattr(mod, n):
            setattr(mod, n, spy(getattr(mod, n), f"{mod.__name__}.{n}"))
unc = B + B + MARK + ".invalid" + B + "share" + B + "proj"
try:
    pathlib.Path(unc).resolve()
except OSError:
    pass
assert seen, "the spy did not see a direct resolve() of a share path: the harness proves nothing"
seen.clear()
paths = [unc, "//" + MARK + ".invalid/share/proj", B + B + "?" + B + "UNC" + B + MARK + ".invalid" + B + "share", B + B + "." + B + "pipe" + B + MARK]
rows = [{"ts": f"2026-10-21T15:1{i}:00Z", "project": "p", "project_path": pp, "skill": "run-plan", "task": f"t{i}", "mode": "safe", "started_at": f"2026-10-21T15:1{i}:00Z",
         "duration_s": 60, "tokens": {}, "total_input": 10, "total_output": 5, "self_check": "1/1"} for i, pp in enumerate(paths)]
ns["LEDGER"].write_text("".join(json.dumps(r) + "\n" for r in rows), encoding="utf-8")
out = io.StringIO()
with contextlib.redirect_stdout(out):
    rc = ns["view"]([])
text = out.getvalue()
assert rc == 0, rc
assert not seen, ("the view touched a share or device path through", seen)
assert text.count("steps: not kept (") == 4 and "receipts:" not in text, text
print("ok")
PY
[ "$(py "$D/w14.py" "$H/ledger.py" 2>&1 | tail -1)" = ok ] && echo "PASS w14 a UNC (\\\\host\\share and //host/share), a \\\\?\\ and a \\\\.\\ project_path: four 'steps: not kept', rc 0, and not one file system call carried the path (spy on stat, realpath, resolve, listdir ...)" || { echo "FAIL w14:"; py "$D/w14.py" "$H/ledger.py" 2>&1 | tail -4; exit 1; }
# v2: the ledger skill's own `!` line (read from its SKILL.md, $ARGUMENTS filled in as the shell would) through the launcher on the example fixture: no words and `2` both start with look B's first line, exit 0
vuse vh10; vmk example; SK="$H/../skills/ledger/SKILL.md"
BANG=$(sed -n 's/^!`\(.*\)`$/\1/p' "$SK" | tr -d '\r')
vbang() { ( cd "$D/vp/sample-repo" && env -u CLAUDE_PROJECT_DIR HOME="$VH" CLAUDE_PLUGIN_ROOT="$(cd "$H/.." && pwd)" ARGUMENTS="$1" bash -c "ARGUMENTS=\"\$ARGUMENTS\"; set -f; eval \"\${BANG_CMD}\"" < /dev/null ); }
case "$BANG" in *'hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.py" --view $ARGUMENTS || true') ;; *) echo "FAIL v2 the ledger skill's ! line is not 'py.sh ledger.py --view \$ARGUMENTS || true': $BANG"; exit 1;; esac
export BANG_CMD="$BANG"; V0=$(vbang "" | tr -d '\r'); V2=$(vbang "2" | tr -d '\r'); export -n BANG_CMD
[ "$(printf '%s\n' "$V0" | sed -n 1p | cut -c1-18)" = "ledger: 2 tasks  (" ] && [ "$(printf '%s\n' "$V2" | sed -n 1p | cut -c1-18)" = "ledger: 2 tasks  (" ] && printf '%s\n' "$V0" | grep -q '^receipts: csv-export-orders' && printf '%s\n' "$V2" | grep -q '^| 2026-10-21T15:22 ' && echo "PASS v2 the ledger skill's ! line, with no words and with 2, through py.sh on the example fixture: look B's first line, then the run-plan run's steps block" || { echo "FAIL v2 ! line run:"; printf '%s\n' "$V0" | head -5; printf '%s\n' "$V2" | head -5; exit 1; }
# r105 finding 7: a started_at with no zone is read as UTC (as recall.py does): the receipt is written, nothing stays claimed. Own HOME and project, so no count above moves.
HZ="$D/homez"; PZW=$(wp "$D/projz"); mkdir -p "$HZ" "$D/projz"
PZ="$HZ/.claude/smartuse/projects/$(key "$PZW")"; mkdir -p "$PZ"
echo '{"skill":"make-prompt","task":"zoneless","mode":"quick","started_at":"2026-01-01T00:00:00"}' > "$PZ/pending.json"
echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"sz\",\"transcript_path\":\"$TW\",\"cwd\":\"$PZW\"}" | HOME="$HZ" CLAUDE_PROJECT_DIR="$PZW" py "$H/ledger.py"
if grep -q '"task": "zoneless"' "$HZ/.claude/smartuse/ledger.jsonl" 2>/dev/null && [ -z "$(ls "$PZ" | grep claimed)" ] && [ ! -f "$PZ/pending.json" ]; then echo "PASS r105 f7 started_at with no zone -> read as UTC: one ledger line, no pending.<pid>.claimed left"; else echo "FAIL r105 f7 a zoneless started_at lost the receipt or left a claim: $(ls "$PZ")"; exit 1; fi
# 1.0.6 (audit hooks finding 3): keyed_full is one text in the seven hooks; two paths that clean to one name get two state folders, a clean path keeps its key, an existing old folder is kept, a long path keeps its hash (keyed-full-probe.py, read with ast)
KF=$(bash "$H/py.sh" "$H/tests/keyed-full-probe.py" "$H" ledger.py </dev/null 2>&1); case "$KF" in OK*) echo "PASS 1.0.6 state key hashed when cleaning changed a character, ledger.py: $KF";; *) echo "FAIL 1.0.6 state key, ledger.py: $KF"; exit 1;; esac
# --- fixes from the review of 1.0.8. Each case has its own HOME and project, so no count above moves.
H9="$D/h9"; P9W=$(wp "$D/p9"); mkdir -p "$H9" "$D/p9"; P9="$H9/.claude/smartuse/projects/$(key "$P9W")"; mkdir -p "$P9"; L9="$H9/.claude/smartuse/ledger.jsonl"
l9() { ( cd "$D/p9" && HOME="$H9" CLAUDE_PROJECT_DIR="$P9W" py "$H/ledger.py" "$@" ); }
stop9() { echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"$1\",\"transcript_path\":\"${2:-$TW}\",\"cwd\":\"$P9W\"}" | HOME="$H9" CLAUDE_PROJECT_DIR="$P9W" py "$H/ledger.py"; }
# r1: a started_at with an offset is written in UTC (12:55:18+08:00 -> 04:55:18Z, not 12:55:18Z), and --view finds that run's archive (named from routing.json's
# own started_at) through the name the line records; the same for fractional seconds (04:55:18.123Z -> 04:55:18Z, archive ...18.123Z_...)
for c in "tz-run|2026-01-01T12:55:18+08:00" "frac-run|2026-01-01T04:55:18.123Z"; do
  t=${c%%|*}; sa=${c#*|}
  echo "{\"active\":true,\"task\":\"$t\",\"dial\":\"safe\",\"started_at\":\"$sa\",\"units\":[{\"id\":1,\"title\":\"step of $t\",\"tier\":\"build\",\"status\":\"pass\"}]}" > "$P9/routing.json"
  echo "{\"skill\":\"run-plan\",\"task\":\"$t\",\"mode\":\"safe\",\"started_at\":\"$sa\"}" > "$P9/pending.json"; stop9 "s-$t"
done
py - "$L9" <<'PY2'
import json,sys; rows=[json.loads(l) for l in open(sys.argv[1],encoding="utf-8")]
assert [r["started_at"] for r in rows]==["2026-01-01T04:55:18Z","2026-01-01T04:55:18Z"], rows
assert rows[0]["archive"]=="2026-01-01T12-55-18-08-00_tz-run.json" and rows[1]["archive"]=="2026-01-01T04-55-18.123Z_frac-run.json", rows
PY2
OUT=$(l9 --view | tr -d '\r')
echo "$OUT" | grep -q '^receipts: tz-run · dial safe · started 2026-01-01T12:55:18+08:00' && echo "$OUT" | grep -q '^receipts: frac-run · dial safe' && echo "$OUT" | grep -q '| 1 | step of tz-run |' && ! echo "$OUT" | grep -q 'steps: not kept' \
  && echo "PASS r1 started_at +08:00 -> ledger 04:55:18Z (UTC, not the wall clock labelled Z), fractional seconds -> 04:55:18Z; --view shows both runs' steps from the archive name the line records" || { echo "FAIL r1 --view:"; echo "$OUT"; exit 1; }
# r2: make-prompt then run-plan for the same session and task within 60 s are two lines, and the run-plan close is archived; a second run-plan line
# for them within 60 s is the duplicate (no third line) and the archive is still written
rm -rf "$P9/runs"; : > "$L9"
echo '{"skill":"make-prompt","task":"same","mode":"quick","started_at":"2026-01-01T00:00:00Z"}' > "$P9/pending.json"; stop9 s-same
echo '{"active":true,"task":"same","dial":"safe","started_at":"2026-01-01T00:00:00Z","units":[{"id":1,"status":"pass"}]}' > "$P9/routing.json"
echo '{"skill":"run-plan","task":"same","mode":"safe","started_at":"2026-01-01T00:00:00Z"}' > "$P9/pending.json"; stop9 s-same
[ "$(wc -l < "$L9" | tr -d ' ')" = 2 ] && [ -f "$P9/runs/2026-01-01T00-00-00Z_same.json" ] || { echo "FAIL r2 make-prompt + run-plan: $(cat "$L9"; ls "$P9/runs" 2>&1)"; exit 1; }
rm -rf "$P9/runs"; echo '{"skill":"run-plan","task":"same","mode":"safe","started_at":"2026-01-01T00:00:00Z"}' > "$P9/pending.json"; stop9 s-same
[ "$(wc -l < "$L9" | tr -d ' ')" = 2 ] && [ -f "$P9/runs/2026-01-01T00-00-00Z_same.json" ] && [ ! -f "$P9/pending.json" ] && echo "PASS r2 the 60 s de-dupe needs the same skill too: make-prompt + run-plan for one task are two lines and the run is archived; a repeated run-plan line is dropped but still archived" || { echo "FAIL r2 duplicate run-plan: $(cat "$L9"; ls "$P9/runs" 2>&1)"; exit 1; }
# r3: sum_usage skips one bad row, not the rest of the file: a (out 10), a bad row, b (out 20) -> out 30 in 2 calls, for each kind of bad row
py - "$H/ledger.py" "$D/su.jsonl" <<'PY2'
import json,sys; ns={}; exec(compile(open(sys.argv[1],encoding="utf-8").read().replace("\nmain()\n","\n"),"ledger","exec"),ns)
a='{"type":"assistant","message":{"id":"a","model":"m","usage":{"output_tokens":10}}}'; b='{"type":"assistant","message":{"id":"b","model":"m","usage":{"output_tokens":"20"}}}'
bad=['null','[1]','"text"','{"type":"assistant","message":"a string"}','{"type":"assistant","message":{"id":"x","model":"m","usage":[5]}}',
     '{"type":"assistant","message":{"id":"x","model":"m","usage":{"output_tokens":"n/a"}}}','{"type":"assistant","message":{"id":"x","model":"m","usage":{"input_tokens":[1],"output_tokens":5}}}',
     '{"type":"assistant","message":{"id":{"k":1},"model":["m"],"usage":{"output_tokens":true}}}','{"type":"assistant","message":{"id":"x","model":"m","usage":{"output_tokens":NaN}}}']
for row in bad:
    open(sys.argv[2],"w",encoding="utf-8").write(a+"\n"+row+"\n"+b+"\n")
    t,n=ns["sum_usage"](sys.argv[2]); f=ns["flat"](t)
    assert f["output"]==30 and n==2 and t["m"]["calls"]==2, (row,t,n)
PY2
echo "PASS r3 sum_usage: a row that is null, a list, text, a message or usage that is not an object, or a counter that is not a number (n/a, a list, true, NaN) is skipped alone: out 10 + 20 = 30 in 2 calls"
# r4: a unit whose override is text (--unit 1 'override=mechanical to build') prints in --receipts, no traceback
echo '{"active":true,"task":"ovr","dial":"safe","started_at":"2026-01-01T00:00:00Z","units":[{"id":1,"title":"one","status":"pass"},{"id":2,"title":"two","status":"pass"}]}' > "$P9/routing.json"
l9 --unit 1 'override=mechanical to build' > /dev/null; l9 --unit 2 'override=["a"]' > /dev/null
RC=0; OUT=$(l9 --receipts 2>&1 | tr -d '\r') || RC=$?
[ "$RC" = 0 ] && echo "$OUT" | grep -q '^| 1 | one |  |  | mechanical to build | pass |' && echo "$OUT" | grep -q '^| 2 | two |  |  | \["a"\] | pass |' && ! echo "$OUT" | grep -q Traceback && echo "PASS r4 --receipts with an override that is text or a list: shown as text in the override column, exit 0, no traceback" || { echo "FAIL r4 (rc $RC):"; echo "$OUT"; exit 1; }
# r5: --report N: 0, a negative number and a word are refused (exit 1, one line, no traceback); 1 shows one row
for a in 0 00; do RC=0; ERR=$(l9 --report "$a" 2>&1 >/dev/null) || RC=$?; [ "$RC" = 1 ] && [ "$ERR" = "report refused: N must be 1 or more" ] || { echo "FAIL r5 --report $a (rc $RC): $ERR"; exit 1; }; done
for a in -1 abc 2x ' 3' ３; do RC=0; ERR=$(l9 --report "$a" 2>&1 >/dev/null) || RC=$?; [ "$RC" = 1 ] && [ "$ERR" = "report refused: N must be a whole number; use --report [N]" ] || { echo "FAIL r5 --report '$a' (rc $RC): $ERR"; exit 1; }; done
[ "$(l9 --report 1 | grep -c '^| 2026')" = 1 ] && [ "$(l9 --report | grep -c '^| 2026')" = 2 ] && echo "PASS r5 --report 0 / 00 -> 'report refused: N must be 1 or more', -1 / abc / 2x / ' 3' / a full-width digit -> 'N must be a whole number', exit 1, no traceback; --report 1 shows one row, no N the default" || { echo "FAIL r5 --report 1:"; l9 --report; exit 1; }
# r6: --recompute counts the session's subagents/agent-*.jsonl as the Stop hook does: main out 100 + subagent out 900 = 1000, before and after
H10="$D/h10"; mkdir -p "$H10/.claude/projects/x/sid10/subagents"; T10="$H10/.claude/projects/x/sid10.jsonl"
echo '{"type":"assistant","timestamp":"2026-01-01T00:00:10Z","message":{"id":"m1","model":"m","usage":{"output_tokens":100}}}' > "$T10"
echo '{"type":"assistant","timestamp":"2026-01-01T00:00:20Z","message":{"id":"s1","model":"m","usage":{"output_tokens":900}}}' > "$H10/.claude/projects/x/sid10/subagents/agent-1.jsonl"
P10="$H10/.claude/smartuse/projects/$(key "$P9W")"; mkdir -p "$P10"
echo '{"skill":"make-prompt","task":"rec","mode":"quick","started_at":"2026-01-01T00:00:00Z"}' > "$P10/pending.json"
echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"sid10\",\"transcript_path\":\"$(wp "$T10")\",\"cwd\":\"$P9W\"}" | HOME="$H10" CLAUDE_PROJECT_DIR="$P9W" py "$H/ledger.py"
B=$(py -c "import json,sys; r=json.loads(open(sys.argv[1]).read().splitlines()[-1]); print(r['total_output'], r['assistant_calls'])" "$H10/.claude/smartuse/ledger.jsonl")
( cd "$D/p9" && HOME="$H10" py "$H/ledger.py" --recompute ) > /dev/null
A=$(py -c "import json,sys; r=json.loads(open(sys.argv[1]).read().splitlines()[-1]); print(r['total_output'], r['assistant_calls'], 'recomputed' in r)" "$H10/.claude/smartuse/ledger.jsonl")
[ "$B" = "1000 2" ] && [ "$A" = "1000 2 True" ] && echo "PASS r6 --recompute keeps the subagent tokens: main out 100 + subagents/agent-1.jsonl out 900 = 1000 in 2 calls, before and after" || { echo "FAIL r6 before '$B' after '$A'"; exit 1; }
# r7: reply-state.py --show reads outputStyle with any spacing around the colon (a space before it, a tab after it) and prints the same line as before
RS="$D/rs"; mkdir -p "$RS/home" "$RS/p/.claude"
for c in '{"outputStyle" : "Explanatory"}|Explanatory' "$(printf '{"outputStyle":\t"Learning"}')|Learning" '{"outputStyle": "Explanatory"}|Explanatory' '{"a": 1, "outputStyle":"Plain", // not JSON
}|Plain' '{"outputStyle": null}|Default' '{}|Default'; do
  printf '%s' "${c%|*}" > "$RS/p/.claude/settings.json"; want="- Active style: \"outputStyle\": \"${c##*|}\""
  got=$( cd "$RS/p" && HOME="$RS/home" py "$H/reply-state.py" --show | tr -d '\r' | sed -n 1p )
  [ "$got" = "$want" ] || { echo "FAIL r7 settings '${c%|*}': got '$got', want '$want'"; exit 1; }
done
echo "PASS r7 reply-state.py --show: {\"outputStyle\" : \"Explanatory\"}, a tab after the colon, the plain spelling and a file that is not JSON all read the style; null and none -> Default; the line's format unchanged"
# r7b: reply-state.py's other branches: which settings file wins (project local > project > user), a value that is not a string or a
# top level that is not an object falls through to the next file, bytes that are not UTF-8 still read, a settings path that is a folder
# is skipped; the two output-styles folders (missing, empty, sorted names); the hand-written reply section check; no --show prints nothing
RB="$D/rb"; mkdir -p "$RB/home/.claude" "$RB/p/.claude"
rs() { ( cd "$RB/p" && HOME="$RB/home" USERPROFILE="$RB/home" py "$H/reply-state.py" "$@" | tr -d '\r' ); }
rs1() { rs --show | sed -n "${1}p"; }
st() { [ "$(rs1 1)" = "- Active style: \"outputStyle\": \"$1\"" ] || { echo "FAIL r7b $2: got '$(rs1 1)', want $1"; exit 1; }; }
st Default "no settings file anywhere"
printf '{"outputStyle": "Home"}' > "$RB/home/.claude/settings.json"; st Home "only the user's settings.json"
printf '{"outputStyle": "Proj"}' > "$RB/p/.claude/settings.json"; st Proj "the project's settings.json beats the user's"
printf '{"outputStyle": "Local"}' > "$RB/p/.claude/settings.local.json"; st Local "settings.local.json beats settings.json"
printf '{"outputStyle": 7}' > "$RB/p/.claude/settings.local.json"; st Proj "a number for outputStyle falls through to the next file"
printf '["outputStyle"]' > "$RB/p/.claude/settings.local.json"; st Proj "a top-level list falls through"
printf '\377\376{"outputStyle": "Bytes"}' > "$RB/p/.claude/settings.local.json"; st Bytes "bytes that are not UTF-8 before the object: replaced, the pattern still reads the style"
rm "$RB/p/.claude/settings.local.json"; mkdir "$RB/p/.claude/settings.local.json"; st Proj "a settings.local.json that is a folder is skipped"
[ "$(rs1 2)" = "- Installed custom styles (user): none · (project): none" ] || { echo "FAIL r7b no styles folders: '$(rs1 2)'"; exit 1; }
mkdir -p "$RB/home/.claude/output-styles" "$RB/p/.claude/output-styles"
[ "$(rs1 2)" = "- Installed custom styles (user): none · (project): none" ] || { echo "FAIL r7b empty styles folders: '$(rs1 2)'"; exit 1; }
: > "$RB/home/.claude/output-styles/zeta.md"; : > "$RB/home/.claude/output-styles/alpha.md"; : > "$RB/p/.claude/output-styles/mine.md"
[ "$(rs1 2)" = "- Installed custom styles (user): alpha.md zeta.md · (project): mine.md" ] || { echo "FAIL r7b styles listed sorted: '$(rs1 2)'"; exit 1; }
[ "$(rs1 3)" = "- CLAUDE.md already has a hand-written reply section: no" ] || { echo "FAIL r7b no CLAUDE.md: '$(rs1 3)'"; exit 1; }
printf '# notes\nnothing about replies\n' > "$RB/p/CLAUDE.md"
[ "$(rs1 3)" = "- CLAUDE.md already has a hand-written reply section: no" ] || { echo "FAIL r7b a CLAUDE.md with no reply section: '$(rs1 3)'"; exit 1; }
printf '## Reply Style\nshort\n' > "$RB/p/CLAUDE.md"
[ "$(rs1 3)" = "- CLAUDE.md already has a hand-written reply section: CLAUDE.md" ] || { echo "FAIL r7b 'Reply Style' (any case) in the project CLAUDE.md: '$(rs1 3)'"; exit 1; }
printf 'REPLY CONTRACT\n' > "$RB/home/.claude/CLAUDE.md"
case "$(rs1 3)" in "- CLAUDE.md already has a hand-written reply section: "*.claude?CLAUDE.md" CLAUDE.md") ;; *) echo "FAIL r7b both CLAUDE.md files, the user's first: '$(rs1 3)'"; exit 1;; esac
[ -z "$(rs)" ] && [ -z "$(rs --other)" ] || { echo "FAIL r7b without --show it must print nothing: '$(rs)'"; exit 1; }
echo "PASS r7b reply-state.py --show: settings.local.json > settings.json > ~/.claude/settings.json; a non-string value, a top-level list and a folder fall through; non-UTF-8 bytes still read; styles folders missing/empty -> none, names sorted; the reply-section check (any case, user file first); no --show -> no output"
# r8: the routing.json lock. 12 agents of one step end at the same moment: every receipt lands on the step (agent_calls 12,
# 12 agents listed), where unlocked read-modify-writes dropped some; then a stale lock (20 s old) is removed and a held fresh one is
# waited for at most about 2 s, never forever, and left in place; --unit / --run take the lock too and drop no receipt
P11W=$(wp "$D/p11"); mkdir -p "$D/p11"; P11="$HOME/.claude/smartuse/projects/$(key "$P11W")"; mkdir -p "$P11"
T11="$D/t11.jsonl"; echo '{"type":"assistant","timestamp":"2026-01-01T00:00:10Z","message":{"id":"x","model":"m","usage":{"input_tokens":1,"output_tokens":1}}}' > "$T11"
echo '{"active":true,"task":"lock","started_at":"2026-01-01T00:00:00Z","units":[{"id":1,"title":"one","status":"running"}]}' > "$P11/routing.json"
for i in $(seq 1 12); do echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"c$i\",\"agent_transcript_path\":\"$(wp "$T11")\",\"cwd\":\"$P11W\"}" | CLAUDE_PROJECT_DIR="$P11W" py "$H/ledger.py" & done; wait
py -c "import json,sys; u=json.load(open(sys.argv[1]))['units'][0]; assert u['agent_calls']==12 and len(u['agents'])==12 and len(set(u['agents']))==12, u" "$P11/routing.json" && [ ! -e "$P11/routing.json.lock" ] && echo "PASS r8 12 agents of one step ending together: agent_calls 12, 12 agents on the step, no lock left behind" || { echo "FAIL r8 parallel receipts: $(cat "$P11/routing.json")"; exit 1; }
l11() { ( cd "$D/p11" && py "$H/ledger.py" "$@" ); }
echo x > "$P11/routing.json.lock"; touch -d '-20 seconds' "$P11/routing.json.lock" 2>/dev/null || py -c "import os,sys,time; t=time.time()-20; os.utime(sys.argv[1],(t,t))" "$P11/routing.json.lock"
l11 --unit 1 status=pass > /dev/null && grep -q '"status": "pass"' "$P11/routing.json" && [ ! -e "$P11/routing.json.lock" ] && echo "PASS r8 a stale lock (20 s old) is removed and --unit writes" || { echo "FAIL r8 stale lock: $(ls "$P11")"; exit 1; }
echo x > "$P11/routing.json.lock"; S0=$(date +%s)
l11 --run note=held > /dev/null; S1=$(date +%s)
grep -q '"note": "held"' "$P11/routing.json" && [ -e "$P11/routing.json.lock" ] && [ $((S1 - S0)) -ge 1 ] && [ $((S1 - S0)) -le 6 ] && echo "PASS r8 a held fresh lock: --run waits about 2 s ($((S1 - S0)) s), then writes; the other writer's lock is left in place" || { echo "FAIL r8 held lock: $((S1 - S0)) s, $(ls "$P11")"; exit 1; }
rm -f "$P11/routing.json.lock"
echo '{"active":true,"task":"lock","started_at":"2026-01-01T00:00:00Z","units":[{"id":1,"title":"one","status":"running"},{"id":2,"title":"two","status":"pending"}]}' > "$P11/routing.json"; rm -f "$P11"/receipt.*.done
for i in $(seq 1 8); do echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"d$i\",\"agent_transcript_path\":\"$(wp "$T11")\",\"cwd\":\"$P11W\"}" | CLAUDE_PROJECT_DIR="$P11W" py "$H/ledger.py" & l11 --unit 2 "note=n$i" > /dev/null & done; wait
py -c "import json,sys; r=json.load(open(sys.argv[1])); u=r['units'][0]; assert u['agent_calls']==8 and len(u['agents'])==8, u; assert r['units'][1]['note'].startswith('n'), r" "$P11/routing.json" && echo "PASS r8 8 receipts and 8 --unit writes at once: all 8 receipts kept on step 1" || { echo "FAIL r8 receipts vs --unit: $(cat "$P11/routing.json")"; exit 1; }
# r9: a receipt with routing.json units it cannot read: null -> the receipt is kept unattached; an entry that is not an object
# beside the one running step -> the receipt still lands on that step (the junk entry made the whole attach fail)
rm -f "$P11"/receipt.*.done "$P11/receipts.jsonl"
echo '{"active":true,"task":"odd","started_at":"2026-01-01T00:00:00Z","units":null}' > "$P11/routing.json"
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"n1\",\"agent_transcript_path\":\"$(wp "$T11")\",\"cwd\":\"$P11W\"}" | CLAUDE_PROJECT_DIR="$P11W" py "$H/ledger.py"
py -c "import json,sys; r=[json.loads(l) for l in open(sys.argv[1])][-1]; assert r['agent_id']=='n1' and r.get('unit') is None, r" "$P11/receipts.jsonl" && echo "PASS r9 units null: the receipt is written, attached to no step" || { echo "FAIL r9 units null: $(cat "$P11/receipts.jsonl" 2>&1)"; exit 1; }
echo '{"active":true,"task":"odd","started_at":"2026-01-01T00:00:00Z","units":["junk",{"id":5,"title":"five","status":"running"}]}' > "$P11/routing.json"
echo "{\"hook_event_name\":\"SubagentStop\",\"session_id\":\"s\",\"agent_id\":\"j1\",\"agent_transcript_path\":\"$(wp "$T11")\",\"cwd\":\"$P11W\"}" | CLAUDE_PROJECT_DIR="$P11W" py "$H/ledger.py"
py -c "import json,sys; r=json.load(open(sys.argv[1])); u=r['units'][1]; assert r['units'][0]=='junk' and u.get('agent_calls')==1 and u.get('agents')==['j1'], r" "$P11/routing.json" && echo "PASS r9 an entry that is not an object is skipped: the receipt lands on the one running step (#5), the entry is left as it was" || { echo "FAIL r9 junk entry: $(cat "$P11/routing.json")"; exit 1; }
echo "ALL PASS"
