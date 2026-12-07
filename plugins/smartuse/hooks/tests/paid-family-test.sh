#!/usr/bin/env bash
# 1.0.6 (held-release fix): a state folder made beside the one that holds the paid-run count must not restart the count.
# Usage: bash paid-family-test.sh [hooks folder]   (the folder defaults to this file's own; give another to see the cases go red on older hooks)
# A project whose path has a space has two possible state folders: the 1.0.5 key (old) and the hashed one. With 3 of 3 runs used in one of them,
# an empty folder made under the other name used to give the next run a fresh counter. Now the paid check reads the counter in both: the next run is
# refused and nothing is counted. Synthetic ("yk") data; one temp dir, removed on exit; the temp HOME is the only HOME the hooks see.
set -u
H="${1:-$(cd "$(dirname "$0")/.." && pwd)}"; G="$H/bash-guard.py"
D=$(mktemp -d "${TMPDIR:-/tmp}/smartuse-family.XXXXXX") && [ -d "$D" ] || { echo "FAIL could not create a temp dir"; exit 1; }
trap 'case "$D" in */smartuse-family.*) rm -rf "$D" 2>/dev/null;; esac' EXIT
export HOME="$D/home"; mkdir -p "$HOME/.claude/smartuse"; if command -v cygpath >/dev/null 2>&1; then USERPROFILE=$(cygpath -w "$HOME"); else USERPROFILE="$HOME"; fi; export USERPROFILE
export CLAUDE_PLUGIN_OPTION_STRICT=true; unset CLAUDE_PLUGIN_OPTION_RULES_OFF CLAUDE_PROJECT_DIR
py() { bash "$H/py.sh" "$@"; }
wp() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
fail=0; ok() { echo "PASS $1"; }; ko() { echo "FAIL $1"; fail=1; }
cat > "$D/h.py" <<'PY'
import hashlib, json, pathlib, re, sys
mode, a = sys.argv[1], sys.argv[2]
if mode == "keys":   # old key, hashed key of a project path
    real = str(pathlib.Path(a).resolve()); old = re.sub(r"[^A-Za-z0-9._-]", "-", real).lstrip("-")
    print(old, old + "-" + hashlib.sha256(real.encode("utf-8")).hexdigest()[:8])
elif mode == "event":   # tool_use_id in argv[3], cwd in argv[2]
    print(json.dumps({"session_id": "sid-test", "transcript_path": sys.argv[4], "cwd": a, "permission_mode": "bypassPermissions", "hook_event_name": "PreToolUse",
                      "tool_name": "Bash", "tool_use_id": sys.argv[3], "tool_input": {"command": "python render.py --images 1"}}))
elif mode == "used":
    try:
        print(max(int(e.get("used") or 0) for e in json.load(open(a)).values()))
    except Exception:
        print("none")
PY
PR="$HOME/.claude/smartuse/projects"
setup() { # $1 = case name -> a project with a space in its path, its adapter and script; sets P, PW, K0 (1.0.5 key), K1 (hashed key)
  P="$D/yk app $1"; mkdir -p "$P/.claude"; printf 'import %s\nprint("would call")\n' openai > "$P/render.py"; printf 'paid: render.py x 3, cap RM5, test ok\n' > "$P/.claude/smartuse.local.md"
  PW=$(wp "$P"); read -r K0 K1 < <(py "$D/h.py" keys "$PW" </dev/null | tr -d '\r'); mkdir -p "$PR"   # each case has its own project path, so its own keys
}
run() { # $1 = tool_use_id -> $OUT
  OUT=$(py "$D/h.py" event "$PW" "$1" "$D/none.jsonl" </dev/null | py "$G" 2>"$D/err"); ERR=$(cat "$D/err")
}
used() { py "$D/h.py" used "$1" </dev/null | tr -d '\r'; }

# A: the count is in the 1.0.5 folder (it existed first); an empty hashed folder is made after 3 of 3 runs
setup a; mkdir -p "$PR/$K0"
for i in 1 2 3; do run "toolu_0${i}ABCDEFGHIJKLMNOPQRSTUV"; [ -z "$OUT" ] && [ -z "$ERR" ] || ko "A run $i should pass: $OUT $ERR"; done
[ "$(used "$PR/$K0/paid-runs.json")" = 3 ] && ok "A 3 of 3 runs are counted in the 1.0.5 folder" || ko "A count: $(used "$PR/$K0/paid-runs.json") folders: $(ls "$PR" | tr '\n' ' ')"
run toolu_04ABCDEFGHIJKLMNOPQRSTUV; case "$OUT" in *"used up"*) ok "A run 4 is refused: used up";; *) ko "A run 4: $OUT $ERR";; esac
mkdir -p "$PR/$K1"
run toolu_05ABCDEFGHIJKLMNOPQRSTUV
[ -n "$OUT" ] && [ -z "$ERR" ] && ok "A an empty hashed folder was made: the next run is still refused" || ko "A the next run was allowed after the hashed folder was made (stdout '$OUT' stderr '$ERR')"
[ "$(used "$PR/$K0/paid-runs.json")" = 3 ] && [ ! -e "$PR/$K1/paid-runs.json" ] && ok "A nothing was counted: the count still says 3, the made folder holds no counter" || ko "A state: $(used "$PR/$K0/paid-runs.json") / $(ls -A "$PR/$K1" | tr '\n' ' ')"

# B: the count is in the hashed folder (no 1.0.5 folder at the start); an empty 1.0.5 folder is made after 3 of 3 runs
setup b
for i in 1 2 3; do run "toolu_0${i}ABCDEFGHIJKLMNOPQRSTUV"; [ -z "$OUT" ] && [ -z "$ERR" ] || ko "B run $i should pass: $OUT $ERR"; done
[ "$(used "$PR/$K1/paid-runs.json")" = 3 ] && [ ! -e "$PR/$K0" ] && ok "B 3 of 3 runs are counted in the hashed folder, no 1.0.5 folder exists" || ko "B state: $(ls "$PR" | tr '\n' ' ')"
mkdir -p "$PR/$K0"
run toolu_05ABCDEFGHIJKLMNOPQRSTUV
[ -n "$OUT" ] && [ -z "$ERR" ] && ok "B an empty 1.0.5 folder was made: the next run is still refused" || ko "B the next run was allowed after the 1.0.5 folder was made (stdout '$OUT' stderr '$ERR')"
[ "$(used "$PR/$K1/paid-runs.json")" = 3 ] && [ ! -e "$PR/$K0/paid-runs.json" ] && ok "B nothing was counted" || ko "B state: $(used "$PR/$K1/paid-runs.json") / $(ls -A "$PR/$K0" | tr '\n' ' ')"

# C: no made folder, no change: a fresh project counts in the hashed folder and a second run (test ok) is allowed
setup c
run toolu_01ABCDEFGHIJKLMNOPQRSTUV; r1="$OUT$ERR"; run toolu_02ABCDEFGHIJKLMNOPQRSTUV; r2="$OUT$ERR"
[ -z "$r1" ] && [ -z "$r2" ] && [ "$(used "$PR/$K1/paid-runs.json")" = 2 ] && ok "C a fresh project: two runs, counted in the hashed folder" || ko "C: '$r1' '$r2' $(ls "$PR" | tr '\n' ' ')"

[ $fail = 0 ] && echo "ALL PASS" || { echo "FAILURES"; exit 1; }
