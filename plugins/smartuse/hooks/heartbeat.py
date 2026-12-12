#!/usr/bin/env python3
"""heartbeat.py — smartuse heartbeat: "is Claude working, waiting on an agent, waiting on me, or stalled?" in ONE line.
Deterministic, 0 model tokens, no network, stdlib only.

Hook (stdin = the event JSON; prints nothing; exit 0 always): SessionStart · UserPromptSubmit · PreToolUse · PostToolUse ·
PostToolUseFailure (treated as PostToolUse) · SubagentStart · SubagentStop · Notification (idle_prompt | permission_prompt) · Stop · StopFailure ·
Interrupt · SessionEnd. Every event updates
~/.claude/smartuse/projects/<key>/status.json (same state dir as ledger.py and until-done.py; atomic tmp + os.replace — on
Windows the replace is retried 5 x 20 ms while another reader holds the file, then the tmp file is dropped, never an error).
<key> is the repo's full resolved path with every character outside [A-Za-z0-9._-] replaced by "-" and a leading "-"
dropped (/home/u/proj -> home-u-proj, C:/Users/u/proj -> C--Users-u-proj), the way Claude Code keys ~/.claude/projects/, so
two repos that share a folder name no longer share one status file. A path too long for the platform gets a shortened key (see fit_key). status.json is read and written, and routing.json (for
the line and the Stop rule below) read, in that keyed dir only: the 0.3.0 dir keyed by the folder name alone, projects/<folder
name>/, is shared by every repo of that name and is never used, even while the keyed dir does not exist. The file holds:
  session_id · started (first event of the session) · updated (every event) · source (SessionStart's source) ·
  turn (UserPromptSubmit count) · prompt_at (the time of the last UserPromptSubmit) ·
  turn_ended (Stop, StopFailure and Interrupt set it; UserPromptSubmit / PreToolUse / PostToolUse clear it, except a main-thread PostToolUse /
  PostToolUseFailure that lands after the turn's end: late, it leaves turn_ended, waiting_since and notification as they are) ·
  turn_end_reason (1.0.9: why the turn ended when it was not a Stop: "api error: <error>" (StopFailure, `error` as Claude Code sends it,
  e.g. rate_limit) or "interrupted: <reason>" (Interrupt: stop | permission_denied | rewind | other); a field that is missing or not a
  string leaves just "api error" / "interrupted"; Stop and every resume of the work set it back to null) ·
  waiting_since (when the wait on the human began: Stop, StopFailure, Interrupt, idle_prompt or permission_prompt; cleared when work resumes) ·
  tool_calls (this turn, reset on UserPromptSubmit) · tool_running {name, tool_use_id, since} (PreToolUse sets, any
  PostToolUse / PostToolUseFailure clears) · done (the last 32 tool_use_ids a PostToolUse / PostToolUseFailure saw; UserPromptSubmit
  empties it: the tool-event handlers run in the background, so a PreToolUse whose id is in `done` landed after its own "after"
  and is counted but does not set tool_running) · last_tool {name, at} · agents {agent_id: {type, since}} (SubagentStart adds, SubagentStop removes;
  entries older than 3 h are ignored when rendering) · agents_done · notification (idle_prompt | permission_prompt | null;
  Notification sets, UserPromptSubmit / PreToolUse / PostToolUse / Stop / StopFailure / Interrupt clear) · ended + end_reason (SessionEnd).
SessionStart resets the file for the new session (counters at 0) — except source "compact" of the same session, which
keeps the state (an agent may be mid-flight). Since 1.0.5 (m1) each session also has its own file beside it, status-<first 12 characters of
its id>.json: an event continues its own session's file, and status.json is written as before with the same state, so it holds the last
writer's session (for older readers and for a reader with no session id). `--statusline` (the session_id on stdin) and `--line <sid>` /
`--json <sid>` read their own session's file and fall back to status.json; a file not written for 7 days is removed at the next SessionStart.
SessionStart also keeps ~/.claude/smartuse/statusline.sh (a fixed launcher: it runs the current plugin folder, none found -> one empty
line, exit 0) and plugin-root (this plugin folder) current, written only when the bytes differ (M7). `--doctor` adds a `statusline: WARN`
line when the owner's status line command names heartbeat.py by a plugin folder's path (it reads the user settings file, never writes it).
An event of a session that has no file of its own yet starts fresh when status.json belongs to another session.
A SessionEnd of another session never overwrites the live one. Stop sets turn_ended unless the until-done gate will
refuse the stop (active until_done run with units pending / running / fail, no needs_human, blocks < max_blocks;
stop_hook_active plays no part, the gate ignores it too) — then the turn continues and the line stays "working".
1.0.9: Stop does not run when a turn ends on an API error (StopFailure runs instead) or on an interrupt such as Esc (Interrupt runs);
before, the line then kept saying "working" and later "stalled?". Both now end the turn the way Stop does (tool_running and
notification cleared, turn_ended set, waiting_since kept or set; agents still listed stay, as on Stop: SubagentStop or the 3 h rule
removes them) and record turn_end_reason. Neither can be refused, so the until-done gate plays no part: the turn really ended. Claude
Code ignores both events' output and exit code. Like SessionEnd, a StopFailure or Interrupt of another session never overwrites the
live one: it updates that session's own file only (and nothing when it has none). Interrupt needs Claude Code 2.1.335; the plugin
supports 2.1.332, and an older Claude Code ignores an event it does not know in the plugin hooks file with a warning in its debug log
while the rest loads (measured for PreSkillShellCommand on 2.1.331 and 2.1.300, docs/REFERENCE.md): there an Esc still leaves "working".
Parallel tool calls share one tool_running slot (the latest PreToolUse wins); the counters are best-effort under a lock.

The wait gate's outcome (wait.json, written by wait-gate.py at every Stop that finds a hand-off open; see docs/notes/one-session-design.md,
M2 / M3) is read at render time only, never by the hooks: when the turn is over (the "waiting on you" rule below) and wait.json is from
this session (its session_id, when both have one, equals status.json's) and not older than the last UserPromptSubmit (status.json
`prompt_at`, set on every UserPromptSubmit; a wait.json older than the owner's latest prompt is last turn's), its state decides the line:
"stopped" / "blocked" -> "STOPPED · handed off <HH:MM> (<what>) — nothing will wake this session" (the session handed work to another one
and nothing is armed to wake it: it is stopped, not waiting); "watching" -> "waiting on <what> · watcher armed <HH:MM>". HH:MM is the
local clock. Anything else in wait.json (a state this file does not know, a file it cannot read) is ignored: the line says "waiting on you".

Render (no model tokens):
  --line                 one line, first rule wins: NEEDS YOU (routing.json needs_human) · session ended · waiting on you:
                         permission prompt · working · waiting on agent · working · <tool> running · STOPPED / waiting on <what>
                         (turn ended or idle_prompt, and a current wait.json says so) · waiting on you (turn ended,
                         idle_prompt, or no prompt yet; 1.0.9: after a StopFailure or Interrupt it ends " · <turn_end_reason>") · working · last <tool> (prefixed "stalled? " + "no activity <ago>" after SMARTUSE_STALL_MIN
                         minutes, default 5, without any event). Then "· step <id>/<n> <tier>·<model> "<title>"" when
                         routing.json has a running unit and "· loop block <blocks>/<max>" in an until-done run.
                         Then " · squeezed N× (last HH:MM)" while the session has been compacted (SessionStart source "compact" of the
                         same session adds one: status.json compactions + compact_at).
                         Then " · N unfiled" when the repo tracks (0.8.0): track.json, written by track.py at each prompt and Stop, read here as wait.json is
                         (a dict with a readable "at" and a whole "unfiled"; any other file is ignored). A repo without `track:` has no such file: the line is byte for byte as before.
  --json                 status.json + "project" (folder name), "project_path", "state_dir", the derived "state" (needs_human |
                         ended | waiting_on_you | waiting_on_agent | working | stopped | waiting_on_handoff | stalled | none) and "line".
  --doctor               (0.6.1 F7, /smartuse:doctor) eight lines or so, read-only, then up to three `try next:` lines (1.0.8): the Python it runs on · the plugin version (plugin.json) · the
                         events hooks.json registers · the age of this repo's last event ("no event: the hooks are not firing, restart Claude
                         Code") · the level, the rules off and any unknown name (the stored `config`) · whether the state folder can be
                         written. A failing line says FAIL and carries its fix. It never creates the state folder. A `tracking: off | on | PASS | FAIL` line
                         (0.8.0) is read from track.json as above: the summary of track.py's nine checks; it is not one of the five checks of /smartuse:doctor.
                         1.0.8: after it, up to three `try next:` lines, one for each of the status line, track and a first make-prompt run not set up yet.
  --statusline           for ~/.claude/settings.json statusLine: reads Claude Code's status JSON on stdin and prints
                         "[<model>] ctx <used>% · $<cost> · <line without the smartuse prefix>".
  --subagent-statusline  for the plugin's subagentStatusLine: one JSON line per task {"id", "content"}.
                         (1.0.9: the plugin no longer ships that setting; Claude Code removed it in 2.1.323. Kept for a user's own copy.)
Windows: Git Bash converts POSIX paths in arguments and environment variables for a Windows program, never inside the JSON on
stdin, so a "cwd" taken from it goes through native_path() ("/c/Users/x" -> "C:/Users/x"); stdin is read as bytes and decoded
as UTF-8 (Windows Python would decode a pipe in the ANSI code page and raise on the first non-ASCII byte, losing the event);
the renderers print UTF-8 ("·") whatever the console code page (stdout is reconfigured in main()).
The owner's switches (0.6.1 F5b): SessionStart stores `config` {strict, rules_off, wait_gate} in status.json, the CLAUDE_PLUGIN_OPTION_*
texts as this hook sees them (None = not set). While valid rule names are off and strict is not on (a strict text that is not off /
false / no / 0 counts as strict), --line ends " · N rule(s) off" and SessionStart prints one {"systemMessage": "smartuse: rules off: a, b"}
(not for source "compact"). Unknown names and the floor rules do not count. This is the one thing a hook run prints.
1.0.8: the first SessionStart with source "startup" after install also prints a four-line welcome in that same systemMessage (shown to the user, never
to the model), once ever: the marker ~/.claude/smartuse/welcome-shown is written after the text went out; a folder that cannot be written skips it.
Never blocks a turn. Any error -> exit 0 silently (a heartbeat must never stop the work).
"""
import json, os, sys, re, time, datetime, pathlib, posixpath, stat

HOME = pathlib.Path(os.environ.get("HOME") or os.path.expanduser("~"))   # HOME first: on Windows expanduser("~") reads USERPROFILE and ignores HOME (the tests and users who set HOME need it)
EVENTS = {"SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "SubagentStart", "SubagentStop",
          "Notification", "Stop", "StopFailure", "Interrupt", "SessionEnd"}
TURN_ENDS = ("StopFailure", "Interrupt")   # 1.0.9: a turn that ends without Stop (an API error, an interrupt); neither can be refused
WAITS = ("idle_prompt", "permission_prompt")
DONE_KEEP = 32   # finished tool_use_ids kept in status.json (`done`)
# The rule names bash-guard.py knows (its RULE_NAMES), copied here because hooks never import each other. This copy MUST match
# bash-guard.py's RULE_NAMES plus its GATE_NAMES (the named checks that are not rules: `paid`, which light can name in Rules off);
# heartbeat-test.sh reads both files as text and compares them. FLOOR_RULES are on whatever the owner types.
# The last name, "paid", is the gate. It stays inside the one literal because the test reads this tuple with ast.literal_eval.
KNOWN_RULES = ("pipe-to-shell", "download-exec", "sudo", "rm-root", "chmod-open", "credential-file", "claude-json", "secrets-dir",
               "sql-destructive", "force-push", "force-with-lease", "human-only", "fake-tty", "trust-pin", "svn-revert", "config-switch",
               "settings-file", "owner-file", "ps-download-exec", "ps-rm-root", "owner-folder", "settings-staged", "git-discard", "paid")
FLOOR_RULES = ("human-only", "trust-pin", "config-switch", "settings-file", "owner-file", "owner-folder", "settings-staged")
STALE_AGENT_S = 3 * 3600
PREFIX = "smartuse · "
SESSION_KEEP_S = 7 * 86400   # a per-session status file (status-<sid>.json) not written for 7 days is pruned at the next SessionStart
LAUNCHER = """# smartuse status line launcher. The heartbeat hook rewrites this file at every session start: do not edit it.
# It runs the current smartuse plugin folder, so a plugin update needs no change in the owner's settings. No folder found: one empty line, exit 0.
case "$0" in */*) d=${0%/*};; *) d=.;; esac
r=
[ -f "$d/plugin-root" ] && IFS= read -r r < "$d/plugin-root"
r=${r%$'\\r'}
if [ ! -f "$r/hooks/heartbeat.py" ]; then
  r=
  for c in "$HOME"/.claude/plugins/cache/*/smartuse/*; do [ -f "$c/hooks/heartbeat.py" ] && r=$c; done
fi
[ -n "$r" ] || { echo; exit 0; }
exec bash "$r/hooks/py.sh" "$r/hooks/heartbeat.py" --statusline
"""


def utcnow():
    return datetime.datetime.now(datetime.timezone.utc)


def iso(t):
    return t.strftime("%Y-%m-%dT%H:%M:%SZ")


def parse_ts(s):
    try:
        t = datetime.datetime.fromisoformat(str(s).replace("Z", "+00:00"))
        return t if t.tzinfo else t.replace(tzinfo=datetime.timezone.utc)
    except Exception:
        return None


def native_path(p):
    """A path string from the event JSON as this interpreter can open it. On Windows the hook runs through Git Bash, which
    converts POSIX paths in arguments and environment variables for a Windows program but not inside JSON strings: given
    "/c/Users/x/t.jsonl", Windows Python looks under <current drive>:/c/Users/x/ and finds nothing. So when the string starts
    with "/" and nothing exists there, the MSYS drive form "/c/..." becomes "C:/..."; "/tmp/..." has no drive letter and stays
    as it is. Anything else, and everything on other platforms, comes back unchanged. Never raises."""
    try:
        s = str(p or "")
        if os.name == "nt" and s.startswith("/") and not os.path.exists(s):
            if len(s) >= 2 and "a" <= s[1].lower() <= "z" and (len(s) == 2 or s[2] == "/"):
                return s[1].upper() + ":" + (s[2:] or "/")
    except Exception:
        pass
    return p


def fmt_dur(seconds):
    """8s · 4m12s · 1h03m"""
    s = max(0, int(seconds))
    if s < 60:
        return f"{s}s"
    if s < 3600:
        return f"{s // 60}m{s % 60:02d}s"
    return f"{s // 3600}h{(s % 3600) // 60:02d}m"


def age_s(ts, now):
    t = parse_ts(ts)
    return (now - t).total_seconds() if t else 0


def since(ts, now):
    return fmt_dur(age_s(ts, now))


def oneline(text, n):
    return " ".join(str(text or "").split())[:n]


def hhmm(ts):
    """The local wall-clock time HH:MM of a stamp (the owner's clock, not UTC); "" when it cannot be read."""
    t = parse_ts(ts)
    if t is None:
        return ""
    try:
        return t.astimezone().strftime("%H:%M")
    except Exception:
        return t.strftime("%H:%M")


def to_int(v, default=0):
    try:
        return int(v)
    except Exception:
        return default


def max_blocks_of(r):
    """The until-done loop's bound, read as the gate reads it: an int >= 1, else the default 6 (never 0, a negative, a fraction, text or true)."""
    v = r.get("max_blocks")
    return v if type(v) is int and v >= 1 else 6


def project_dir(data=None):
    return pathlib.Path(os.environ.get("CLAUDE_PROJECT_DIR") or native_path((data or {}).get("cwd")) or os.getcwd())


def fit_key(full, base, nt):
    """The state-dir name to use for the project key `full` (the whole resolved path, as project_key() has always built it), under `base`
    (<HOME>/.claude/smartuse/projects); nt = os.name == "nt". `full` itself while the folder and its longest file name fit (a whole path may hold
    259 characters on Windows, E1; one name 255 elsewhere), else the last 40 characters of it, "-", and 12 hex of the sha1 of the whole key. A folder
    that already exists under the full key is kept while a file fits in it (D7a), or whatever its length when Windows long paths are on (D8: the
    LongPathsEnabled switch is read, only when the length test fails), unless the short-key folder already holds paid-runs.json and the full-key folder
    does not: that counter wins, so a made full-key folder cannot restart a paid count (0.7.2 F2); a counter in both folders keeps the full key and
    the paid check denies (D9: a folder copy can plant one, so neither alone may win). Reads folder and file names and one registry value, never content. Never raises:
    any error returns `full`.
    The same text is copied into heartbeat.py, ledger.py, recall.py, until-done.py, wait-gate.py and bash-guard.py (the tests assert it equal)."""
    try:
        WIN_PATH_MAX = 259   # the longest whole file path on Windows without long-path support (MAX_PATH 260 with its NUL, measured by E1)
        NAME_ROOM = 64       # the longest fixed file name in the folder (paid.<tool_use_id>.<8>.done, 49) plus room
        KEPT_ROOM = 26       # status.json.<pid>.tmp with a 10-digit pid: the bound for status.json, the file every hook start writes (not the longest name: paid-runs.json.<pid>.tmp is 29, a claim marker 40 to 49)
        KEY_MAX = 255        # one name on Linux and macOS (the key is ASCII, so characters = bytes)
        TAIL = 40            # characters of the full key kept in the short key
        HASH = 12            # hex digits of the sha1 of the whole key

        def long_paths():    # Windows long paths on? (only asked when the length test fails; any error -> no)
            try:
                import winreg
                with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"SYSTEM\CurrentControlSet\Control\FileSystem") as k:
                    return winreg.QueryValueEx(k, "LongPathsEnabled")[0] == 1
            except Exception:
                return False

        def short():         # built only when returned: no hashlib import or sha1 on the common path; never starts with "-"
            import hashlib
            return (full[-TAIL:] + "-" + hashlib.sha1(full.encode()).hexdigest()[:HASH]).lstrip("-")

        dirlen = len(base) + 1 + len(full)
        too_long = len(full) > KEY_MAX or (nt and dirlen + 1 + NAME_ROOM > WIN_PATH_MAX)
        if not too_long:
            return full
        s = short()
        if (os.path.isdir(base + os.sep + full) and (not nt or dirlen + 1 + KEPT_ROOM <= WIN_PATH_MAX or long_paths())
                and (os.path.isfile(base + os.sep + full + os.sep + "paid-runs.json")
                     or not os.path.isfile(base + os.sep + s + os.sep + "paid-runs.json"))):
            return full
        return s
    except Exception:
        return full


def keyed_full(real, base, nt):
    """The whole key of the project whose resolved path is `real`: every character outside [A-Za-z0-9._-] -> "-", a leading "-" dropped (the key of
    1.0.5 and before). Separators and a drive colon do not count as changed: a path made only of them keeps that key. Any other changed character
    (a space, "+", a non-ASCII letter) adds "-" and the first 8 hex of the sha256 of `real`, so two paths that clean to the same text get two keys
    (1.0.6). The hash is in the key before fit_key cuts it, and sits in the last 40 characters fit_key keeps. A folder under `base` that the 1.0.5
    key made, while the hashed one does not exist yet, is kept (nothing is moved or merged). Never raises: any error returns the old key.
    The same text is copied into heartbeat.py, ledger.py, recall.py, until-done.py, wait-gate.py, track.py and bash-guard.py (the tests assert it equal)."""
    old = re.sub(r"[^A-Za-z0-9._-]", "-", real).lstrip("-") or "root"
    try:
        if not re.sub(r"^[A-Za-z]:|[/\\]|[A-Za-z0-9._-]", "", real):
            return old
        import hashlib
        new = old + "-" + hashlib.sha256(real.encode("utf-8", "surrogatepass")).hexdigest()[:8]
        if not os.path.isdir(base + os.sep + fit_key(new, base, nt)) and os.path.isdir(base + os.sep + fit_key(old, base, nt)):
            return old
        return new
    except Exception:
        return old


def key_variants(real):
    """(the 1.0.5 key of the resolved path `real`, the hashed key of keyed_full or "" when cleaning changed no character other than a separator or a
    drive colon). The two names a project's state may sit under; with fit_key's short names they are the folders the paid check reads (1.0.6).
    The same text is in heartbeat.py and bash-guard.py (the tests assert it equal)."""
    old = re.sub(r"[^A-Za-z0-9._-]", "-", real).lstrip("-") or "root"
    try:
        if not re.sub(r"^[A-Za-z]:|[/\\]|[A-Za-z0-9._-]", "", real):
            return old, ""
        import hashlib
        return old, old + "-" + hashlib.sha256(real.encode("utf-8", "surrogatepass")).hexdigest()[:8]
    except Exception:
        return old, ""


def full_key(project, base=None):
    """The whole key of a project (keyed_full of its full resolved path); `base` is the state base folder (default: this user's)."""
    return keyed_full(str(pathlib.Path(project).resolve()), base if base is not None else str(HOME / ".claude" / "smartuse" / "projects"), os.name == "nt")


def project_key(project):
    """The state-dir name of a project: its full resolved path with every character outside [A-Za-z0-9._-] replaced by "-"
    and a leading "-" dropped (/home/u/proj -> home-u-proj, C:/Users/u/proj -> C--Users-u-proj), the way Claude Code keys
    ~/.claude/projects/. Two repos that share a folder name get two state dirs. A path too long for a state folder to hold its files
    is shortened by fit_key() (0.7.1)."""
    base = str(HOME / ".claude" / "smartuse" / "projects")
    return fit_key(full_key(project, base), base, os.name == "nt")


def state_dir(project, create=False):
    """~/.claude/smartuse/projects/<project_key()>/ — under the user's home, never inside the repo (same rule as ledger.py and
    until-done.py). The only dir the heartbeat reads and writes, whether or not it exists yet: there is no fallback to the
    0.3.0 folder-name dir (shared by every repo of that name). create=True makes it (mkdir -p)."""
    d = HOME / ".claude" / "smartuse" / "projects" / project_key(project)
    if create:
        d.mkdir(parents=True, exist_ok=True)
    return d


def sid_file(sid):
    """status-<sid>.json, the file of one session: the first 12 characters of its id, any character outside [A-Za-z0-9_-] -> "-" (short enough
    for the 49-character bound of fit_key). "" when the event has no usable session id."""
    return ("status-" + re.sub(r"[^A-Za-z0-9_-]", "-", sid)[:12] + ".json") if isinstance(sid, str) and sid else ""


def read_status(sdir, sid=None):
    """status.json, unless it belongs to another session than `sid` and `sid` has a file of its own that holds that same session_id (m1, 1.0.5)."""
    shared, name = read_dict(sdir / "status.json"), sid_file(sid)
    if name and isinstance(shared, dict) and shared.get("session_id") != sid:
        own = read_dict(sdir / name)
        if own is not None and own.get("session_id") == sid:
            return own
    return shared


def prune_sessions(sdir, now_ts):
    try:
        for f in sdir.glob("status-*.json"):
            try:
                if now_ts - f.stat().st_mtime > SESSION_KEEP_S:
                    f.unlink()
            except OSError:
                pass
    except Exception:
        pass


def write_launcher():
    """M7 (1.0.5): the fixed launcher statusline.sh and plugin-root (this plugin folder, forward slashes) in the state root, written only when the
    bytes differ, as bytes with a plain newline (a text write would put CR LF in a bash script on Windows). Never raises."""
    try:
        base = HOME / ".claude" / "smartuse"
        root = pathlib.Path(__file__).resolve().parent.parent.as_posix()
        for name, text in (("statusline.sh", LAUNCHER), ("plugin-root", root + "\n")):
            data, f = text.encode("utf-8"), base / name
            try:
                if f.read_bytes() == data:
                    continue
            except OSError:
                pass
            base.mkdir(parents=True, exist_ok=True)
            tmp = f.with_name(f.name + f".{os.getpid()}.tmp")
            tmp.write_bytes(data)
            try:
                os.replace(tmp, f)
            except OSError:
                tmp.unlink()
    except Exception:
        pass


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return None


def read_dict(path):
    d = read_json(path)
    return d if isinstance(d, dict) else None


def stdin_json():
    """stdin as JSON, read as bytes and decoded as UTF-8: Windows Python decodes a piped stdin in the ANSI code page, where a
    non-ASCII byte in a tool argument raises and the event would be lost; a bad byte becomes U+FFFD instead."""
    raw = sys.stdin.buffer.read() if hasattr(sys.stdin, "buffer") else sys.stdin.read().encode("utf-8", "replace")
    return json.loads(raw.decode("utf-8", "replace"))


def write_json(path, obj):
    """Atomic: tmp file + os.replace. On Windows the replace raises PermissionError while another hook or the status line has
    the file open: retry 5 times, 20 ms apart; still failing -> drop the tmp file and give up (last writer wins). Never raises."""
    tmp = path.with_name(path.name + f".{os.getpid()}.tmp")
    try:
        tmp.write_text(json.dumps(obj, indent=2, ensure_ascii=False), encoding="utf-8")
        for attempt in range(5):
            try:
                os.replace(tmp, path)
                return True
            except OSError:
                if attempt < 4:
                    time.sleep(0.02)
    except Exception:
        pass
    try:
        tmp.unlink()
    except Exception:
        pass
    return False


def lock(sdir):
    """Best-effort exclusive lock so two hooks firing at once (parallel tool calls; the tool-event handlers run in the background)
    do not lose each other's update. POSIX: fcntl.flock. Windows (no fcntl): one byte of status.lock through msvcrt.locking,
    tried every 10 ms for at most 1 s, then the hook goes on unlocked (last writer wins), as it did before the lock existed.
    Released when the fd closes."""
    try:
        fd = os.open(str(sdir / "status.lock"), os.O_CREAT | os.O_RDWR, 0o644)
        try:
            import fcntl
        except ImportError:
            fcntl = None
        if fcntl is not None:
            fcntl.flock(fd, fcntl.LOCK_EX)
            return fd
        import msvcrt
        end = time.monotonic() + 1.0
        while True:
            try:
                os.lseek(fd, 0, 0)   # msvcrt.locking locks from the current position
                msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
                return fd
            except OSError:
                if time.monotonic() >= end:
                    return fd   # waited long enough: go on unlocked
                time.sleep(0.01)
    except Exception:
        return None


def unlock(fd):
    try:
        if fd is not None:
            try:
                import msvcrt
                os.lseek(fd, 0, 0)
                msvcrt.locking(fd, msvcrt.LK_UNLCK, 1)   # a no-op error when this hook went on unlocked
            except Exception:
                pass
            os.close(fd)
    except Exception:
        pass


# ---------------------------------------------------------------- the owner's switches (plugin options, read from the hook's own environment)

def config_now():
    """The three plugin options as this hook process sees them: the CLAUDE_PLUGIN_OPTION_<KEY> texts (None = not set)."""
    out = {}
    for key in ("strict", "rules_off", "wait_gate"):
        v = os.environ.get("CLAUDE_PLUGIN_OPTION_" + key.upper())
        out[key] = v[:500] if isinstance(v, str) else None
    return out


def strict_on(v):
    """Strict is off for off / false / no / 0 and for nothing; any other text (on, true, yes, 1 or one that cannot be read) counts as strict."""
    t = str(v if v is not None else "").strip().lower()
    return t not in ("", "off", "false", "no", "0")


def rules_off(cfg):
    """The valid rule names the owner has switched off, in the order typed: none while strict is on. Names are separated by commas or blanks;
    a name this file does not know and the floor rules (always on) do not count."""
    if not isinstance(cfg, dict) or strict_on(cfg.get("strict")):
        return []
    out = []
    for n in re.split(r"[,\s]+", str(cfg.get("rules_off") or "").lower()):
        if n in KNOWN_RULES and n not in FLOOR_RULES and n not in out:
            out.append(n)
    return out


# ---------------------------------------------------------------- state machine

def fresh(sid, now):
    return {"session_id": sid, "started": iso(now), "updated": iso(now), "source": None, "turn": 0, "prompt_at": None, "turn_ended": False,
            "waiting_since": None, "tool_calls": 0, "tool_running": None, "last_tool": None, "agents": {},
            "agents_done": 0, "notification": None, "ended": False, "end_reason": None, "done": [], "turn_end_reason": None}


def live_agents(st, now):
    """The agents still counted: SubagentStop missed for 3 h (crash, kill) -> the entry is ignored."""
    out = {}
    for aid, a in (st.get("agents") or {}).items():
        if isinstance(a, dict):
            t = parse_ts(a.get("since"))
            if t is None or (now - t).total_seconds() <= STALE_AGENT_S:
                out[aid] = a
    return out


def running_units(r):
    units = [u for u in (r.get("units") or []) if isinstance(u, dict)] if r else []
    return units, [u for u in units if u.get("status") == "running"]


def active_routing(sdir):
    r = read_dict(sdir / "routing.json")
    return r if r and r.get("active") else None


def gate_will_block(sdir):
    """Mirror of until-done.py's unit rule: the Stop gate refuses the stop while an active until_done run has units
    pending / running / fail, no needs_human and blocks < max_blocks. stop_hook_active plays no part: Claude Code sets it
    on every Stop after a block and the gate holds until done or max_blocks. The gate's check command cannot be predicted
    here: when only the check fails the line says "waiting on you" until the next tool call clears it."""
    r = active_routing(sdir)
    if not r or not r.get("until_done") or r.get("needs_human"):
        return False
    if to_int(r.get("blocks")) >= max_blocks_of(r):
        return False
    units, _ = running_units(r)
    return any((u.get("status") or "pending") in ("pending", "running", "fail") for u in units)


def done_ids(st):
    """The tool_use_ids a PostToolUse / PostToolUseFailure saw, oldest first, at most DONE_KEEP (a state file without the key, or with a
    bad one, has none)."""
    d = st.get("done")
    return [x for x in d if isinstance(x, str)] if isinstance(d, list) else []


def resume(st):
    st["turn_ended"] = False
    st["waiting_since"] = None
    st["notification"] = None
    st["turn_end_reason"] = None


def turn_end_reason(ev, data):
    """1.0.9: why a turn ended without Stop. StopFailure -> "api error: <error>", Interrupt -> "interrupted: <reason>"; a field that is
    missing, empty or not a string leaves the bare words (the input is never trusted to be well formed)."""
    word, v = ("api error", data.get("error")) if ev == "StopFailure" else ("interrupted", data.get("reason"))
    v = oneline(v, 40) if isinstance(v, str) else ""
    return f"{word}: {v}" if v else word


def apply(st, ev, data, now, sdir):
    """One event -> the new status (None = leave the file alone)."""
    sid = data.get("session_id")
    if ev == "SessionStart":
        if not (st and data.get("source") == "compact" and st.get("session_id") == sid):
            st = fresh(sid, now)
        elif data.get("source") == "compact":   # a squeeze of the same session: counted, shown by --line as "squeezed N×" (recall.py, F2)
            st["compactions"] = to_int(st.get("compactions")) + 1
            st["compact_at"] = iso(now)
        st["source"] = data.get("source")
        st["config"] = config_now()
    elif st is None or st.get("session_id") != sid:
        if (ev == "SessionEnd" or ev in TURN_ENDS) and st is not None:
            return None   # a dying session never overwrites the live one; nor does another session's turn end (1.0.9)
        st = fresh(sid, now)   # hooks installed mid-session, or another session in this repo: last writer wins
    st["updated"] = iso(now)
    if ev == "UserPromptSubmit":
        st["turn"] = to_int(st.get("turn")) + 1
        st["prompt_at"] = iso(now)
        st["tool_calls"] = 0
        st["tool_running"] = None
        st["done"] = []
        resume(st)
    elif ev == "PreToolUse":
        st["tool_calls"] = to_int(st.get("tool_calls")) + 1
        tid = data.get("tool_use_id")
        if tid and tid in done_ids(st):
            pass   # the tool-event handlers run in the background: this "before" landed after its own "after"; it is counted, but must not undo it
        else:
            st["tool_running"] = {"name": data.get("tool_name") or "tool", "tool_use_id": tid, "since": iso(now)}
            resume(st)
    elif ev in ("PostToolUse", "PostToolUseFailure"):   # a failed call ends in PostToolUseFailure (fields: tool_name, tool_use_id, error, is_interrupt), not PostToolUse
        name = data.get("tool_name") or (st.get("tool_running") or {}).get("name") or "tool"
        st["last_tool"] = {"name": name, "at": iso(now)}
        st["tool_running"] = None
        if data.get("tool_use_id"):
            st["done"] = (done_ids(st) + [data["tool_use_id"]])[-DONE_KEEP:]
        if not (st.get("turn_ended") and not data.get("agent_id")):   # a main-thread "after" that lands after Stop (the handler runs in the background) is late: it must not reopen the turn
            resume(st)
    elif ev == "SubagentStart":
        agents = live_agents(st, now)
        agents[str(data.get("agent_id") or f"agent-{int(now.timestamp())}")] = {"type": data.get("agent_type") or "agent", "since": iso(now)}
        st["agents"] = agents
    elif ev == "SubagentStop":
        agents = st.get("agents") or {}
        agents.pop(str(data.get("agent_id")), None)
        st["agents"] = agents
        st["agents_done"] = to_int(st.get("agents_done")) + 1
    elif ev == "Notification":
        nt = data.get("notification_type")
        if nt in WAITS:
            st["notification"] = nt
            st["waiting_since"] = st.get("waiting_since") or iso(now)
    elif ev == "Stop":
        st["tool_running"] = None
        st["notification"] = None
        st["turn_end_reason"] = None
        if not gate_will_block(sdir):
            st["turn_ended"] = True
            st["waiting_since"] = st.get("waiting_since") or iso(now)
    elif ev in TURN_ENDS:   # 1.0.9: Stop does not run after an API error or an interrupt; the turn ended all the same, and no gate can refuse it
        st["tool_running"] = None
        st["notification"] = None
        st["turn_ended"] = True
        st["waiting_since"] = st.get("waiting_since") or iso(now)
        st["turn_end_reason"] = turn_end_reason(ev, data)
    elif ev == "SessionEnd":
        st["ended"] = True
        st["end_reason"] = data.get("reason")
        st["tool_running"] = None
    return st


def on_event():
    try:
        data = stdin_json()
        if not isinstance(data, dict):
            return
        ev = data.get("hook_event_name") or ""
        if ev not in EVENTS:
            return
        now = utcnow()
        sdir = state_dir(project_dir(data), create=True)
        path = sdir / "status.json"
        sid = data.get("session_id")
        own_path = sdir / sid_file(sid) if sid_file(sid) else None
        fd = lock(sdir)
        msg = ""
        try:
            shared = read_dict(path)
            own = read_dict(own_path) if own_path else None
            if own is not None and own.get("session_id") != sid:
                own = None
            # status.json stays the first source (as before); another session's line in it hands this session over to its own file
            st = apply(own if own is not None and isinstance(shared, dict) and shared.get("session_id") != sid else shared, ev, data, now, sdir)
            if st is not None:
                if own_path:
                    write_json(own_path, st)   # m1: this session's own state, whoever else writes in this repo
                if not (own is not None and (ev == "SessionEnd" or ev in TURN_ENDS) and shared is not None and shared.get("session_id") != sid):   # a dying session never overwrites the live one; nor does another session's turn end (1.0.9)
                    write_json(path, st)
                if ev == "SessionStart":
                    prune_sessions(sdir, now.timestamp())
                    write_launcher()
                if ev == "SessionStart" and data.get("source") != "compact":   # the one line a hook run may print: which rules the owner has switched off
                    off = rules_off(st.get("config"))
                    msg = ("smartuse: rules off: " + ", ".join(off)) if off else ""
        finally:
            unlock(fd)
        claimed = False
        if ev == "SessionStart" and data.get("source") == "startup" and welcome_claim():   # 1.0.8: once ever, on a new session only; the claim comes first
            msg, claimed = WELCOME + ("\n" + msg if msg else ""), True
        if msg:
            try:
                print(json.dumps({"systemMessage": msg}))
                sys.stdout.flush()
            except Exception:
                if claimed:
                    welcome_release()   # the text did not go out: the next startup may show it
                raise
    except Exception:
        pass


# 1.0.8: the one-time welcome. `systemMessage` is shown to the user and never reaches the model (additionalContext does), so it costs 0 model tokens.
WELCOME = ("smartuse is on. It denies dangerous shell commands and has Claude reopen your job's files after a compaction.\n"
           "Type /smartuse:make-prompt <one line> when you have a big job and want a ready kickoff.\n"
           "Type /smartuse:reply-style when Claude's replies are too long or too technical.\n"
           "Type /smartuse:doctor to check that smartuse is working.")
WELCOME_MARK = "welcome-shown"


def welcome_claim():
    """True when this run now owns the welcome: no marker in the state root, the folder takes a file (a probe file is made and removed), and the marker was
    created by this run with an exclusive create (O_EXCL), which only one of two runs starting at once can win. The caller prints only then. A folder that
    cannot be written, or a marker path that exists as anything at all, says False: no welcome, never a second one. Never raises."""
    try:
        base = HOME / ".claude" / "smartuse"
        if os.path.lexists(base / WELCOME_MARK) or not can_write(base)[0]:
            return False
        fd = os.open(str(base / WELCOME_MARK), os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o644)
        try:
            os.write(fd, ("shown " + iso(utcnow()) + "\n").encode("utf-8"))
        finally:
            os.close(fd)
        return True
    except Exception:
        return False


def welcome_release():
    """Take the marker back when the welcome could not be printed. Never raises."""
    try:
        os.remove(HOME / ".claude" / "smartuse" / WELCOME_MARK)
    except Exception:
        pass


# ---------------------------------------------------------------- rendering

def stall_min():
    try:
        return max(0.0, float(os.environ.get("SMARTUSE_STALL_MIN") or 5))
    except Exception:
        return 5.0


def routing_suffix(r):
    if not r:
        return ""
    units, running = running_units(r)
    s = ""
    if running:
        u = running[0]
        tm = "·".join(str(x) for x in (u.get("tier"), u.get("model")) if x)
        s += f" · step {u.get('id')}/{len(units)}" + (f" {tm}" if tm else "") + (f' "{oneline(u["title"], 30)}"' if u.get("title") else "")
    if r.get("until_done"):
        s += f" · loop block {to_int(r.get('blocks'))}/{max_blocks_of(r)}"
    return s


def armed_at(w):
    """HH:MM the watcher in wait.json was armed: its "watcher" is {kind, id, armed, state} (an ISO stamp under armed; at / since / started are
    read too) or the stamp itself; a plain "HH:MM" string is shown as it is. "" when wait.json does not say."""
    v = w.get("watcher")
    if isinstance(v, dict):
        v = next((v[k] for k in ("armed", "at", "since", "started") if v.get(k)), None)
    if isinstance(v, str) and re.fullmatch(r"\d{1,2}:\d{2}", v.strip()):
        return v.strip()
    return hhmm(v) if isinstance(v, str) else ""


def live_wait(sdir, st):
    """wait.json (the wait gate's outcome) when it still describes this turn, else None: it must be a dict with a state this file knows
    ("watching" | "stopped" | "blocked") and a readable "at", from this session (session_id, when both sides have one) and not older than
    the last UserPromptSubmit (prompt_at; when status.json has none the stamp cannot say otherwise and the file counts)."""
    w = read_dict(sdir / "wait.json")
    if not w or w.get("state") not in ("watching", "stopped", "blocked"):
        return None
    at, sid, wsid = parse_ts(w.get("at")), st.get("session_id"), w.get("session_id")
    if at is None or (sid and wsid and sid != wsid):
        return None
    pa = parse_ts(st.get("prompt_at"))
    return None if pa is not None and at < pa else w


# ---- 0.8.0 P4 review: which repo tracks, and where its state is. Copied from track.py (no import between hooks; the tests compare them): the main checkout of a worktree (its key holds track.json), the
# adapter's `track:` line and the folder it names. A repo with no valid `track:` line has no `unfiled` and no `tracking:` result, whatever track.json holds.

OFF_WORDS = frozenset(("off", "no", "false", "disabled", "none"))   # a `track:` value that means off, any case


DEFAULT_TRACK = "docs/track"


def is_link_stat(st):
    """True when an lstat result is a link: a symlink, or on Windows a link-like reparse point (a symlink, a junction or mount
    point: a junction is not a symlink to os.path.islink on 3.9). A reparse point is link-like when its tag has the name-surrogate
    bit (0x20000000); cloud-sync placeholders carry a reparse point with another tag and are ordinary files and folders."""
    if stat.S_ISLNK(st.st_mode):
        return True
    if getattr(st, "st_file_attributes", 0) & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0x400):
        return bool(getattr(st, "st_reparse_tag", 0) & 0x20000000)
    return False


def path_kind(p):
    """What a path is, decided with os.lstat so that a link is never followed: "missing", "link" (see is_link_stat), "file", "dir"
    or "other". A path that cannot be looked at is "link": refused, never read. A link inside a project (or one that arrives with
    a cloned repo or an archive) can lead to a share or to a file the owner never named, so links are refused, whatever they
    point at."""
    try:
        st = os.lstat(p)
    except (FileNotFoundError, NotADirectoryError):
        return "missing"
    except (OSError, ValueError):
        return "link"
    if is_link_stat(st):
        return "link"
    return "file" if stat.S_ISREG(st.st_mode) else "dir" if stat.S_ISDIR(st.st_mode) else "other"


def is_net_path(s):
    """True for text that starts with two path separators (//host/share, \\\\host\\share, //?/..., \\\\?\\...). Decided on the text alone,
    before any filesystem call: on Windows merely looking at such a path can send the user's credentials to that host."""
    s = str(s or "")
    return len(s) >= 2 and s[0] in "/\\" and s[1] in "/\\"


DEVICE_FORMS = re.compile(r"\\\?\?\\|\\\\\?\\|\\\\\.\\|//\?/|//\./|GLOBALROOT", re.I)   # \??\  \\?\  \\.\  //?/  //./  GLOBALROOT (bash-guard.py's list, copied)


AUTOMOUNT = re.compile(r"/(?:net|Network)(?:/|$)", re.I)


def automount_text(s):
    """True when the text, with its `.` and `..` parts folded away, starts with an automount prefix (/net/host/..., /Network/...):
    those reach a remote host by name. Text only, no filesystem call."""
    return bool(AUTOMOUNT.match(posixpath.normpath(str(s).replace("\\", "/"))))


def plain_local_target(s):
    """A gitdir: value in a plain local spelling, decided on the text before any filesystem call: X:\\... or X:/... (not X://),
    /... (not // or /\\), or relative with no leading separator and no drive (`..` allowed: git may write a relative gitdir).
    The \\\\?\\ \\??\\ \\\\.\\ //?/ //./ and GLOBALROOT forms are refused anywhere in the value: they can reach a share or a device."""
    s = str(s or "")
    if not s or "\x00" in s or DEVICE_FORMS.search(s):
        return False
    if re.match(r"/(?:net|Network)(?:[/\\]|$)", s, re.I) or (s[:1] in ("/", "\\") and automount_text(s)):
        return False   # the automount prefixes of some systems (/net/host/..., /Network/...) reach a remote host by name, also spelled with . and .. parts
    drive = bool(re.match(r"[A-Za-z]:[\\/](?![\\/])", s))
    if drive or re.match(r"/(?![/\\])", s):
        parts = re.split(r"[\\/]", s)[1 if drive else 0:]   # a drive path: the first part is the drive letter
        return not any(":" in p for p in parts)   # a ":" in a later part is a drive letter mid-path or a stream name: refused by text, no file call
    return not (s[:1] in ("/", "\\") or re.match(r"[A-Za-z]:", s) or any(":" in p for p in re.split(r"[\\/]", s)))


def odd_part(p):   # only dots and spaces before any :stream, and not exactly "", "." or ".." (file-guard.py's rule, copied)
    return p not in ("", ".", "..") and p.split(":")[0].strip(". ") == ""


def read_small(path, limit):
    """The first `limit` bytes of a regular file (a link or another kind of entry is never opened), decoded as UTF-8; "" when unreadable."""
    try:
        if path_kind(str(path)) != "file":
            return ""
        with open(path, "rb") as fh:
            return fh.read(limit).decode("utf-8", "replace")
    except (OSError, ValueError):
        return ""


def main_checkout(project):
    """The main checkout of `project`: itself, unless its `.git` is a FILE `gitdir: <path>` that leads back. It leads back when the target is a plain
    local spelling (decided on the text before any filesystem call), is a real folder (not a link) named <something>/.git/worktrees/<name>, whose
    own `gitdir` file names this project's .git file; then the main checkout is the folder that holds that .git. A submodule's .git file
    (.git/modules/...), a target that does not name us back, an odd spelling or any error: the project itself, as for every other hook. Reads the
    two small files only, no subprocess. A resolved Path, always."""
    try:
        proj = pathlib.Path(project).resolve()
    except Exception:
        return pathlib.Path(project)
    try:
        g = proj / ".git"
        if path_kind(str(g)) != "file":
            return proj
        m = re.match(r"gitdir:[ \t]*(.+)", read_small(g, 4096).strip())
        if not m or not plain_local_target(m.group(1).strip()):
            return proj
        gd = pathlib.Path(m.group(1).strip())
        gd = pathlib.Path(os.path.normpath(str(gd if gd.is_absolute() else proj / gd)))
        if path_kind(str(gd)) != "dir":
            return proj
        real = pathlib.Path(os.path.realpath(str(gd)))
        if real.parent.name != "worktrees" or real.parent.parent.name != ".git" or path_kind(str(real.parent.parent)) != "dir":
            return proj
        back = read_small(gd / "gitdir", 4096).strip()
        if not back or not plain_local_target(back):
            return proj
        bp = pathlib.Path(back)
        bp = bp if bp.is_absolute() else gd / bp
        if os.path.normcase(os.path.realpath(str(bp))) != os.path.normcase(os.path.realpath(str(g))):
            return proj
        return real.parent.parent.parent
    except Exception:
        return proj


def adapter_track(project):
    """None when the adapter has no `track:` line; False when its first value is off, no, false, disabled or none (any case: the line says off); else the
    first value of the first such line ("" for an empty value: the default folder). The adapter is read the way recall.py reads its keys: `track:` at the
    start of a line, the first wins, wherever it is in the file."""
    try:
        with open(pathlib.Path(project) / ".claude" / "smartuse.local.md", "rb") as fh:   # opened as recall.py opens it (a linked adapter file is read too)
            text = fh.read(262144).decode("utf-8-sig", "replace")
        m = re.search(r"^track:[ \t]*(.*?)[ \t\r]*$", text, re.M)
        if not m:
            return None
        vals = [v for v in (x.strip().strip("'\"").strip() for x in m.group(1).split(",")) if v]
        if vals and vals[0].lower() in OFF_WORDS:
            return False
        return vals[0] if vals else ""
    except Exception:
        return None


def folder_text(project, rel):
    """The track folder as relative text: `.` and empty parts dropped, `/` as the separator; the default for an empty value."""
    return "/".join(p for p in re.split(r"[/\\]+", str(rel or "").strip()) if p not in ("", ".")) or DEFAULT_TRACK


def track_folder(project, rel):
    """-> ("ok", Path or None) or ("denied", None). Checked the way recall.py's handoff_target() checks `handoff:`: as text first (relative, no `..` part,
    no drive letter, no leading separator, no network or device spelling, no `:`, no part of only dots and spaces), then every part below the project
    is looked at with lstat: a link (symlink, junction) or an entry that is not a folder is refused, even when it points inside the project; then the resolved
    path must lie inside the resolved project. A folder that does not exist (yet) is fine: ("ok", None); it is never made here."""
    s = str(rel or "").strip()
    if (s and ("\x00" in s or is_net_path(s) or DEVICE_FORMS.search(s) or s[0] in "/\\" or re.match(r"[A-Za-z]:", s) or os.path.isabs(s)
               or ".." in re.split(r"[/\\]+", s) or ":" in s or any(odd_part(p) for p in re.split(r"[/\\]+", s))
               or any(p.lower() in (".git", ".claude") for p in re.split(r"[/\\]+", s)))):   # the record never goes into git's own folder or the plugin's settings folder
        return "denied", None
    s = folder_text(project, s)
    try:
        cur = str(project)
        for part in s.split("/"):
            cur = os.path.join(cur, part)
            kind = path_kind(cur)
            if kind == "missing":
                return "ok", None
            if kind != "dir":
                return "denied", None
        base = os.path.realpath(str(project))
        real = os.path.realpath(os.path.join(base, s))
        nbase = os.path.normcase(base)
        if os.path.commonpath([nbase, os.path.normcase(real)]) != nbase or os.path.normcase(real) == nbase:
            return "denied", None
        return "ok", pathlib.Path(real)
    except (ValueError, OSError):
        return "denied", None


def switched_full(project):
    """-> (True, track folder Path or None, the project the adapter line was read in, the line's value) when the adapter has a `track:` line whose value is a
    plain folder inside the project, else (False, None, None, None). A linked worktree with no `track:` line of its own (no adapter, or none with the line)
    uses the main checkout's adapter and folder."""
    v = adapter_track(project)
    if v is None:   # .claude/*.local.md is gitignored, so a worktree never has one; its own `track:` line, good or bad, wins over the main checkout's
        main = main_checkout(project)
        if main != pathlib.Path(project).resolve():
            project, v = main, adapter_track(main)
    if v is None or v is False:
        return False, None, None, None
    st, folder = track_folder(project, v)
    return (True, folder, pathlib.Path(project), v) if st == "ok" else (False, None, None, None)


def track_sdir(project):
    """The state folder that holds track.json for `project` (the main checkout's: a worktree's session shares it), or None when the repo does not track (no `track:` line, or one that is off or bad)."""
    try:
        return state_dir(main_checkout(project)) if project is not None and switched_full(project)[0] else None
    except Exception:
        return None


def live_track(sdir):
    """track.json (track.py, 0.8.0: written at each prompt and each Stop of a repo whose adapter has a `track:` line) when it is a dict with a readable "at" and a whole,
    non-negative "unfiled"; else None (no file, a file this code cannot read, a bad field: the line and doctor then say nothing about tracking, as in a repo without `track:`)."""
    t = read_dict(sdir / "track.json") if sdir is not None else None
    if not t or parse_ts(t.get("at")) is None:
        return None
    u = t.get("unfiled")
    return t if isinstance(u, int) and not isinstance(u, bool) and u >= 0 else None


def render(sdir, now=None, name=None, project=None, sid=None):
    """-> {"state", "line" (with the smartuse prefix), "short" (without), "status"}; name = the repo folder name for the
    "no activity" line (the state dir's name by default, which is the path key)."""
    now = now or utcnow()
    r = active_routing(sdir)
    st = read_status(sdir, sid)
    flag, state = "", ""
    if r and r.get("needs_human"):
        state, body = "needs_human", "NEEDS YOU: " + oneline(r["needs_human"], 80)
    elif st is None:
        state, body = "none", f"no activity recorded for {name or sdir.name}"
    elif st.get("ended"):
        state, body = "ended", f"session ended {since(st.get('updated'), now)} ago"
    elif st.get("notification") == "permission_prompt":
        state, body = "waiting_on_you", f"waiting on you: permission prompt · {since(st.get('waiting_since') or st.get('updated'), now)}"
    else:
        agents = sorted(live_agents(st, now).items(), key=lambda kv: str(kv[1].get("since") or ""))
        tr = st.get("tool_running") if isinstance(st.get("tool_running"), dict) else None
        lt = st.get("last_tool") if isinstance(st.get("last_tool"), dict) else None
        calls = to_int(st.get("tool_calls"))
        n_calls = f"{calls} call{'' if calls == 1 else 's'} this turn"
        if agents:
            a = agents[0][1]
            state, body = "waiting_on_agent", f"working · waiting on agent: {a.get('type') or 'agent'} {since(a.get('since'), now)}"
            if len(agents) > 1:
                body += f", {len(agents) - 1} more"
        elif tr:
            state, body = "working", f"working · {tr.get('name') or 'tool'} running {since(tr.get('since'), now)}"
        elif st.get("turn_ended") or st.get("notification") == "idle_prompt":
            w = live_wait(sdir, st)
            what = oneline(w.get("what"), 60) if w else ""
            if w and w["state"] in ("stopped", "blocked"):   # a hand-off is open and nothing is armed: not waiting, stopped
                state = "stopped"
                body = f"STOPPED · handed off {hhmm(w.get('since') or w.get('at')) or 'earlier'}" + (f" ({what})" if what else "") + " — nothing will wake this session"
            elif w:
                armed = armed_at(w)
                state, body = "waiting_on_handoff", f"waiting on {what or 'the hand-off'} · watcher armed" + (f" {armed}" if armed else "")
            else:
                state, body = "waiting_on_you", f"waiting on you · {since(st.get('waiting_since') or st.get('updated'), now)}"
                why = st.get("turn_end_reason")
                if st.get("turn_ended") and isinstance(why, str) and why.strip():   # 1.0.9: a turn ended by StopFailure / Interrupt says why; after a Stop the line is as before
                    body += " · " + oneline(why, 60)
        elif not to_int(st.get("turn")) and not calls and not lt:
            state, body = "waiting_on_you", f"waiting on you · no prompt yet · {since(st.get('started') or st.get('updated'), now)}"
        else:
            quiet = age_s(st.get("updated"), now)
            if quiet > stall_min() * 60:
                flag, state = "stalled? ", "stalled"
                body = f"no activity {fmt_dur(quiet)}" + (f" · last {lt.get('name')}" if lt and calls else "") + f" · {n_calls}"
            else:
                state = "working"
                body = "working · " + (f"last {lt.get('name')} {since(lt.get('at'), now)}" if lt and calls else f"thinking {fmt_dur(quiet)}") + f" · {n_calls}"
    body += routing_suffix(r)
    n_off = len(rules_off(st.get("config"))) if st else 0
    if n_off:
        body += f" · {n_off} rule{'' if n_off == 1 else 's'} off"
    if st and to_int(st.get("compactions")) > 0:
        body += f" · squeezed {to_int(st.get('compactions'))}×" + (f" (last {hhmm(st.get('compact_at'))})" if hhmm(st.get("compact_at")) else "")
    tr = live_track(track_sdir(project))
    if tr:   # only a repo that tracks (0.8.0): the messages nobody has filed yet
        body += f" · {tr['unfiled']} unfiled"
    return {"state": state, "line": flag + PREFIX + body, "short": flag + body, "status": st}


def cli_sdir():
    return state_dir(project_dir())


LONG_FOLDER = "path too long"   # can_write's `why` when the short throwaway works but the 49-character one (the longest claim marker of a paid run) does not (0.7.2 F3)
LONG_NAME = 49                  # the longest fixed file name a paid run keeps in the state folder: paid.<30-character id>.<8>.done (bash-guard.py, the second script's marker)
WIN_PATH_MAX = 259              # the longest whole file path on Windows without long-path support (the same as fit_key's)
LEFT_RM_OVER = 244              # 0.7.4 F2c: a folder longer than this is removed by rm -rf in Git Bash only (E1e: rd and Windows PowerShell 5.1 left it)


def long_form(p, nt):
    """The extended-length spelling of an absolute Windows path, by text alone (no file call, never raises). Empty when nt is false or the path has
    no such spelling: relative, drive-relative, a device path, a share with no name after it, or an empty, "." or ".." part. "/" counts as a
    backslash; a path already in the long form is returned as it is."""
    BS = "\\"
    EXT = BS * 2 + "?" + BS
    if not nt or not isinstance(p, str):
        return ""
    s = p.replace("/", BS)
    if s.startswith(EXT):
        return s
    if s.startswith(BS * 2):
        rest = s[2:]
        parts = rest.split(BS)
        if s.startswith(BS * 2 + "." + BS) or len(parts) < 3 or any(x in ("", ".", "..") for x in parts):
            return ""
        return EXT + "UNC" + BS + rest
    if len(s) >= 3 and s[0].isascii() and s[0].isalpha() and s[1] == ":" and s[2] == BS:
        if any(x in ("", ".", "..") for x in s[3:].split(BS)):
            return ""
        return EXT + s
    return ""


def counter_in(base, name, nt):
    """True when base/name/paid-runs.json is a file, looked for by its plain path first, then by its long form when it has one (a path past 259
    characters is not reached by a plain call on Windows with long paths off). Names only."""
    p = base + os.sep + name + os.sep + "paid-runs.json"
    if os.path.isfile(p):
        return True
    x = long_form(p, nt)
    return bool(x) and os.path.isfile(x)


def state_family(project, base):
    """Every folder name under `base` that this project's counter may sit under (1.0.6): the hashed key and the 1.0.5 key, each in full and as fit_key
    shortens it (a "?" run as long as the real base, so no folder is looked at). Two names when cleaning changed no character and the key fits. Names only."""
    names = []
    for k in key_variants(str(pathlib.Path(project).resolve())):
        for n in ((k, fit_key(k, "?" * len(base), os.name == "nt")) if k else ()):
            if n not in names:
                names.append(n)
    return names


def two_counters(project, base):
    """(first folder, second folder) when two of the project's folders under `base` (state_family: the hashed key and the 1.0.5 key, full and short) each
    hold paid-runs.json (0.7.2 D9, 1.0.6: a folder copy can plant one, and a folder made beside the one that holds the count would restart it, so the paid
    check denies and doctor names both), else None. Names only."""
    try:
        held = [n for n in state_family(project, base) if counter_in(base, n, os.name == "nt")]
        if len(held) >= 2:
            return held[0], held[1]
    except Exception:
        pass
    return None


def counter_left(project, sdir):
    """(the folder holding the counter, the folder in use) when the folder in use is one of the project's two (full key, short key), the other one holds
    paid-runs.json and the one in use does not (0.7.3 F2: fit_key sends a project with a too-long full-key folder to the short key whatever the short folder
    holds, so a counter in the full-key folder is left behind and the paid check refuses every paid run, "two state folders hold a counter", while the
    folder in use is writable). The paid check's own test (bash-guard.py paid_count, `other`), copied, so doctor and the refusal name the same layouts;
    a counter in both folders is two_counters', not this. Names only, else None."""
    try:
        base, used = str(pathlib.Path(sdir).parent), pathlib.Path(sdir).name
        names = state_family(project, base)
        if used in names and not counter_in(base, used, os.name == "nt"):
            other = next((n for n in names if n != used and counter_in(base, n, os.name == "nt")), "")
            if other:
                return other, used
    except Exception:
        pass
    return None


def can_write(d):
    """(ok, why): can a file be created in the state folder d, or, while d does not exist yet, in the nearest folder above it that does (what the
    hooks' mkdir -p needs)? A throwaway file is made there and removed at once; a folder that is really a file reads as "not a folder"."""
    try:
        p = str(d)
        while not os.path.exists(p) and os.path.dirname(p) != p:
            p = os.path.dirname(p)
        if not os.path.isdir(p):
            return False, f"{p} is not a folder"
        probe = os.path.join(p, f".doctor-{os.getpid()}.tmp")
        with open(probe, "w", encoding="utf-8") as fh:
            fh.write("x")
        os.remove(probe)
        if p == str(d) and os.name == "nt":   # 0.7.2 F3: the folder exists. A paid run keeps claim markers there up to 49 characters (paid.<30-character id>.<8>.done): a second throwaway of that length
            probe = os.path.join(p, (f".doctor-{os.getpid()}-" + "x" * LONG_NAME)[:LONG_NAME - 4] + ".tmp")
            try:
                with open(probe, "w", encoding="utf-8") as fh:
                    fh.write("x")
                os.remove(probe)
            except Exception:
                return False, LONG_FOLDER
        return True, ""
    except Exception as e:
        return False, getattr(e, "strerror", None) or type(e).__name__


def doctor_lines(sdir, now=None, project=None):
    """--doctor: at most eight lines, read-only (the one write is the throwaway file of can_write). A failing line says FAIL and carries its fix.
    python · plugin (plugin.json beside this file's folder, no import) · hooks registered (hooks.json) · heartbeat (age of status.json's
    `updated`) · level, rules off and unknown names (status.json's stored `config`) · state folder. 1.0.8: then up to three `try next:` lines (try_next_lines),
    on top of the eight, for what is not set up yet."""
    now = now or utcnow()
    out = []
    v = sys.version_info
    iso = sys.flags.isolated and sys.flags.no_site   # 0.7.5 F4 (D-YK41): how py.sh started this Python; a tail, never a FAIL (the hooks run either way)
    out.append(f"python: {v[0]}.{v[1]}.{v[2]} · {sys.executable} · " + ("isolated" if iso else "not isolated (this Python did not start with -I -S: its site folders are read, and any PYTHON* variable that reaches it; the hooks still run)") if v >= (3, 9)
               else f"python: FAIL · {v[0]}.{v[1]}.{v[2]} is older than 3.9: install Python 3.9 or newer and restart Claude Code")
    here = pathlib.Path(__file__).resolve().parent
    meta = read_dict(here.parent / ".claude-plugin" / "plugin.json")
    out.append(f"plugin: {meta.get('name') or 'smartuse'} {meta['version']}" if meta and meta.get("version")
               else "plugin: FAIL · plugin.json cannot be read: reinstall the plugin")
    hooks = (read_dict(here / "hooks.json") or {}).get("hooks")
    out.append("hooks registered: " + ", ".join(hooks) if isinstance(hooks, dict) and hooks
               else "hooks registered: FAIL · hooks.json cannot be read: reinstall the plugin")
    st = read_dict(sdir / "status.json")
    if st is None or st.get("ended") or parse_ts(st.get("updated")) is None:
        out.append("heartbeat: FAIL · no event: the hooks are not firing, restart Claude Code")
    else:
        a, limit = age_s(st.get("updated"), now), stall_min() * 60
        out.append(f"heartbeat: FAIL · last event {fmt_dur(a)} ago, older than {limit / 60:g} min: the hooks may have stopped, restart Claude Code" if a > limit
                   else f"heartbeat: live · last event {fmt_dur(a)} ago")
    cfg = st.get("config") if st else None
    if isinstance(cfg, dict):
        typed = [n for n in re.split(r"[,\s]+", str(cfg.get("rules_off") or "").lower()) if n]
        bad = [n for i, n in enumerate(typed) if n not in KNOWN_RULES and n not in typed[:i]]
        line = "level: " + ("strict" if strict_on(cfg.get("strict")) else "light") + " · rules off: " + (", ".join(rules_off(cfg)) or "none")
        out.append(line + (f" · unknown name{'' if len(bad) == 1 else 's'}: {', '.join(bad)}" if bad else ""))
    else:
        out.append("level: unknown · no options recorded for this session: restart Claude Code")
    ok, why = can_write(sdir)
    too_long = why == LONG_FOLDER and len(str(sdir)) + 1 + LONG_NAME > WIN_PATH_MAX   # the length claim only when the path really is over 209 characters
    # 210 to 218 characters: a single script's 40-character marker still fits, only a two-script command (49) fails, so the line says "some paid runs"
    if why == LONG_FOLDER and not too_long:
        why = f"a {LONG_NAME}-character test file could not be made there"
    out.append("state folder: writable" if ok
               else f"state folder: FAIL · {'paid runs' if len(str(sdir)) + 1 + 40 > WIN_PATH_MAX else 'some paid runs (two scripts in one command)'} cannot be counted here: its path is {len(str(sdir))} characters, too long for the {LONG_NAME}-character files a paid run keeps in it: turn on Windows long paths, or delete this folder so smartuse uses a short name (only if it holds no paid-runs.json; its old receipts go with it)" if too_long
               else f"state folder: FAIL · cannot be written ({why}): the heartbeat cannot save its state; check that ~/.claude/smartuse is a folder you may write to")
    two = two_counters(project_dir(), str(pathlib.Path(sdir).parent))   # 0.7.2 D9
    if two:
        out.append(f"state folder: FAIL · two state folders hold a paid counter: {two[0]} and {two[1]}: the paid check refuses every paid run until you delete the one that is wrong (its count and receipts go with it)")
    left = counter_left(project_dir(), sdir)   # 0.7.3 F2: one counter, in the folder no longer used (never together with the two-counters line)
    if left:
        n_left = len(str(pathlib.Path(sdir).parent / left[0]))
        gone = (f"delete ~/.claude/smartuse/projects/{left[0]} with rm -rf in Git Bash (Windows PowerShell 5.1 and rd left a folder that long in place)"
                if n_left > LEFT_RM_OVER else f"delete {left[0]}")   # 0.7.4 F2c (E1e): past 244 characters only rm -rf in Git Bash took such a folder away
        out.append(f"state folder: FAIL · the paid counter is in {left[0]} ({n_left} characters), but smartuse now uses {left[1]}, which holds none: the paid check refuses every paid run: turn Windows long paths back on (the count carries on), or {gone} (the count starts again; its receipts go with it)")
    sl = statusline_warn()
    if sl:
        out.append(sl)
    out.append(tracking_line(track_sdir(project)))
    out.extend(try_next_lines(project))
    return out


def has_statusline(project):
    """1.0.8: True when the statusLine in effect runs smartuse (the launcher statusline.sh, or heartbeat.py named directly). In effect = the first of the project's
    settings.local.json, the project's settings.json and the user settings file that has a statusLine key, the order Claude Code uses (a higher level
    overrides a lower one; docs: settings, "Settings precedence"); only that one is judged. Managed settings and the command line are not read. A file that
    cannot be read or parsed (a BOM is allowed) counts as having no key. Read only."""
    files = [HOME / ".claude" / "settings.json"]
    if project is not None:
        files = [pathlib.Path(project) / ".claude" / "settings.local.json", pathlib.Path(project) / ".claude" / "settings.json"] + files
    for f in files:
        try:
            with open(f, "rb") as fh:
                d = json.loads(fh.read(1048576).decode("utf-8-sig", "replace"))
        except Exception:
            continue
        if isinstance(d, dict) and "statusLine" in d:
            sl = d["statusLine"]
            cmd = sl.get("command") if isinstance(sl, dict) else None
            return isinstance(cmd, str) and ("smartuse/statusline.sh" in cmd.replace("\\", "/") or "heartbeat.py" in cmd)
    return False


def ran_skill(skill):
    """1.0.8: True when ledger.jsonl (one JSON object a line, `skill` = the skill's name, see ledger.py) holds a run of `skill`. Read only. A ledger that cannot be
    read counts as yes (unknown is not a nag); no ledger yet counts as no."""
    try:
        with open(HOME / ".claude" / "smartuse" / "ledger.jsonl", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                if skill in line:
                    try:
                        d = json.loads(line)
                    except Exception:
                        continue
                    if isinstance(d, dict) and d.get("skill") == skill:
                        return True
        return False
    except FileNotFoundError:
        return False
    except Exception:
        return True


def try_next_lines(project):
    """1.0.8: up to three `try next:` lines, one for each of these not set up yet, each with its exact command: the status line, track in this repo, a
    first make-prompt run. Read only, 0 model tokens; nothing when all three are set up. Not one of doctor's five checks."""
    out = []
    try:
        if not has_statusline(project):
            out.append("try next: no smartuse status line yet. Type /smartuse:status install and paste the line it prints into your settings")
    except Exception:
        pass
    try:
        if no_track_line(project):
            out.append("try next: track is off in this repo (it keeps every idea you give; its digest adds up to 9,000 characters at each session start). "
                       "Type in your own terminal (Git Bash or another bash shell): "
                       "mkdir -p .claude && echo 'track: docs/track' >> .claude/smartuse.local.md && echo '.claude/*.local.md' >> .gitignore")
    except Exception:
        pass
    try:
        if not ran_skill("make-prompt"):
            out.append("try next: no make-prompt run yet. Type /smartuse:make-prompt <one line about the work>")
    except Exception:
        pass
    return out[:3]


def no_track_line(project):
    """1.0.8: True when the repo's adapter (or, in a linked worktree with none of its own, the main checkout's) has no `track:` line at all. A line that says off,
    or a bad folder, is the owner's word and gets no suggestion (adapter_track reads only the first such line, so a command could never clear it)."""
    v = adapter_track(project)
    if v is None:
        main = main_checkout(project)
        if main != pathlib.Path(project).resolve():
            v = adapter_track(main)
    return v is None


def statusline_warn():
    """M7 (1.0.5): the owner's status line (the Claude Code user settings file, read only) runs heartbeat.py by a plugin folder's path: an update leaves that folder behind. "" otherwise."""
    cmd = ((read_dict(HOME / ".claude" / "settings.json") or {}).get("statusLine") or {})
    cmd = cmd.get("command") if isinstance(cmd, dict) else None
    if isinstance(cmd, str) and "heartbeat.py" in cmd:
        return "statusline: WARN · your status line runs heartbeat.py from one plugin folder, and a plugin update leaves that folder behind (old code or a blank line): run /smartuse:status install and paste the line it prints"
    return ""


def tracking_line(tsdir):
    """0.8.0: `tracking: off` (no track.json: no `track:` line in the adapter, or no prompt or Stop yet) · `tracking: on` (a prompt came, no Stop has checked yet) · `tracking: PASS` · `tracking: FAIL` with the first failed check, from the
    summary track.py stores in track.json at each Stop (`tsdir` = track_sdir(): None when the repo does not track). Not one of doctor's five checks, and it never changes `All five PASS`."""
    t = live_track(tsdir)
    if not t:
        return "tracking: off"
    ck = t.get("checks") if isinstance(t.get("checks"), dict) else {}
    fails = [f for f in (ck.get("fails") or []) if isinstance(f, dict)]
    if not isinstance(ck.get("of"), int) or isinstance(ck.get("of"), bool):
        return "tracking: on · messages are captured; the first Stop makes the checks"
    ms = t.get("stop_ms")
    tail = f" · last Stop {ms} ms" if isinstance(ms, int) and not isinstance(ms, bool) else ""
    if fails:
        f = fails[0]
        who = "ask the session to fix it (/smartuse:track shows all nine checks)" if f.get("fixable") else "see /smartuse:track for all nine checks"
        return f"tracking: FAIL · check {f.get('n')} ({str(f.get('name') or '')[:60]}): {oneline(f.get('detail'), 110)} · {len(fails)} of {ck.get('of') or 9} failed · {who}{tail}"
    return f"tracking: PASS · {ck.get('of') or 9} of {ck.get('of') or 9} checks{tail} · {t['unfiled']} unfiled"


def statusline():
    try:
        data = stdin_json()
    except Exception:
        data = {}
    data = data if isinstance(data, dict) else {}
    ws = data.get("workspace") if isinstance(data.get("workspace"), dict) else {}
    cwd = native_path(ws.get("project_dir") or ws.get("current_dir") or data.get("cwd")) or os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()
    proj = pathlib.Path(str(cwd))
    hb = render(state_dir(proj), name=proj.name, project=proj, sid=data.get("session_id"))
    head = []
    model = data.get("model") if isinstance(data.get("model"), dict) else {}
    if model.get("display_name"):
        head.append(f"[{model['display_name']}]")
    cw = data.get("context_window") if isinstance(data.get("context_window"), dict) else {}
    if isinstance(cw.get("used_percentage"), (int, float)):
        head.append(f"ctx {cw['used_percentage']:.0f}%")
    parts = [" ".join(head)] if head else []
    cost = data.get("cost") if isinstance(data.get("cost"), dict) else {}
    if isinstance(cost.get("total_cost_usd"), (int, float)):
        parts.append(f"${cost['total_cost_usd']:.2f}")
    parts.append(hb["short"])
    print(" · ".join(parts))


def elapsed(start, now):
    try:
        if isinstance(start, (int, float)):
            t = datetime.datetime.fromtimestamp(start / 1000 if start > 1e11 else start, datetime.timezone.utc)
        else:
            t = parse_ts(start)
        return fmt_dur((now - t).total_seconds()) if t else ""
    except Exception:
        return ""


def subagent_statusline():
    try:
        data = stdin_json()
        tasks = data.get("tasks") if isinstance(data, dict) else None
        if not isinstance(tasks, list):
            return
        now, steps = utcnow(), {}
        for t in tasks:
            if not isinstance(t, dict) or t.get("id") is None:
                continue
            cwd = str(native_path(t.get("cwd")) or os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd())
            if cwd not in steps:
                steps[cwd] = ""
                _, running = running_units(active_routing(state_dir(pathlib.Path(cwd))))
                if running:
                    u = running[0]
                    tm = "·".join(str(x) for x in (u.get("tier"), u.get("model")) if x)
                    steps[cwd] = f"step {u.get('id')}" + (f" {tm}" if tm else "") + " · "
            bits = [str(t.get("agentType") or t.get("type") or "agent")]
            el = elapsed(t.get("startTime"), now)
            if el:
                bits.append(el)
            if isinstance(t.get("tokenCount"), (int, float)):
                bits.append(f"{t['tokenCount'] / 1000:.1f}k tok")
            print(json.dumps({"id": t["id"], "content": steps[cwd] + " · ".join(bits)}, ensure_ascii=False))
    except Exception:
        pass


def main():
    for stream in (sys.stdout, sys.stderr):   # the renderers print "·": on Windows a pipe defaults to cp1252, which the reader shows as mojibake
        try:
            stream.reconfigure(encoding="utf-8")
        except Exception:
            pass
    args = sys.argv[1:]
    def sid_arg(opt):   # `--line <session id>`: the id after the option, when it is one word and not another option
        i = args.index(opt) + 1
        return args[i] if i < len(args) and args[i] and not args[i].startswith("-") else None
    if "--line" in args:
        print(render(cli_sdir(), name=project_dir().name, project=project_dir(), sid=sid_arg("--line"))["line"])
    elif "--doctor" in args:
        print("\n".join(doctor_lines(cli_sdir(), project=project_dir())))
    elif "--json" in args:
        proj, sdir = project_dir(), cli_sdir()
        hb = render(sdir, name=proj.name, project=proj, sid=sid_arg("--json"))
        print(json.dumps({**(hb["status"] or {}), "project": proj.name, "project_path": str(proj.resolve()), "state_dir": str(sdir),
                          "state": hb["state"], "line": hb["line"]}, indent=2, ensure_ascii=False))
    elif "--statusline" in args:
        statusline()
    elif "--subagent-statusline" in args:
        subagent_statusline()
    else:
        on_event()


try:
    main()
except SystemExit:
    raise
except Exception as e:
    if sys.argv[1:] and sys.argv[1] in ("--line", "--json", "--statusline", "--doctor"):
        print(PREFIX + f"heartbeat error: {type(e).__name__}")   # a renderer still answers; hook events stay silent
