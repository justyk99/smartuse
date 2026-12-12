#!/usr/bin/env python3
"""ledger.py — smartuse receipts. Runs as a Stop hook (and SubagentStop). Deterministic, 0 model tokens.

Stop:        if ~/.claude/smartuse/projects/<key>/pending.json exists (written by a skill at hand-off), sum the token usage
             in this session's transcript since pending.started_at, append one line to ~/.claude/smartuse/ledger.jsonl,
             delete pending.json. No pending file -> do nothing.
SubagentStop: if ~/.claude/smartuse/projects/<key>/routing.json exists (written by run-plan) and is active, append one receipt line
             per finished agent to that folder's receipts.jsonl with its model and tokens, and attach those tokens to the plan step
             that is "running" in routing.json (one receipt per plan step: tier, model, why, override, outcome, verify, tokens,
             tokens by model). A closed run (routing.json "active": false) gets no receipt and no receipt.<agent>.done marker.
             When run-plan closes (pending.json skill == run-plan), the Stop hook archives routing.json to runs/<started_at>_<task>.json
             and removes the run's receipt.*.done claim markers.
State dir:   <key> is the repo's full resolved path with every character outside [A-Za-z0-9._-] replaced by "-" and a leading "-"
             dropped (/home/u/proj -> home-u-proj, C:/Users/u/proj -> C--Users-u-proj), the way Claude Code keys ~/.claude/projects/,
             so two repos that share a folder name no longer share receipts (same dir as heartbeat.py and until-done.py). A path too long
             for the platform gets a shortened key (see fit_key). Stop and SubagentStop read pending.json / routing.json and write receipts and archives in that keyed dir only. 0.3.0 keyed the dir
             by the folder name alone: projects/<folder name>/ is shared by every repo of that name, so it is never migrated and never
             written; only --receipts reads it, to list its archived runs after the keyed dir's, marked as shared (legacy_dir()).
             Records keep "project" (the folder name, for readability) and add "project_path" (the resolved path).
Report:      bash py.sh ledger.py --report [N]   -> a table of the last N ledger lines + totals (used by /smartuse:ledger).
             bash py.sh ledger.py --view [N] [task word] [all]  -> --report's table of the last N runs (default 10; a word: every run of
                                                           the tasks holding it; all: every run), then under it the --receipts block of each
                                                           run-plan run shown, read from that run's own archive (runs/<started_at>_<task>.json
                                                           in the state dir its project_path gives), or `steps: not kept (<archive>)`; a last
                                                           block `running now` while this project's routing.json is active. Reads only, writes
                                                           nothing; a ledger line it cannot print is skipped and counted (`N lines unreadable`).
             bash py.sh ledger.py --receipts [task|all]  -> one row per plan step of the latest run (or a named run / every archived run),
                                                           from routing.json + runs/, plus a summary line with the agent-output share
                                                           by model (used by /smartuse:receipts). The keyed dir comes first; the 0.3.0
                                                           folder-name dir's archived runs follow, each under a line saying the dir is
                                                           shared by every repo of that name.
             bash py.sh ledger.py --receipts [task|all] --json -> the same run(s) as JSON for scripts: one object (a list for "all")
                                                           with the steps verbatim, totals {input, output, by_model} and "legacy"
                                                           (true for a run from the 0.3.0 folder-name dir).
             bash py.sh ledger.py --state-dir [--create]  -> the keyed state dir of the current project (CLAUDE_PROJECT_DIR, else the
                                                           cwd), always, with forward slashes, creating nothing; --create makes it
                                                           (mkdir -p) first. The skills' live context runs it with --create, so a skill
                                                           writes pending.json / routing.json where the hooks read them; bench/ab.sh
                                                           runs it to find a run's archive.
             (py.sh = the plugin's launcher: python3, else python, else py -3 — on stock Windows python3 is only the Store stub.)
State:       the skills write pending.json / routing.json ONLY through these commands, never with the Write / Edit tools: the state
             dir is under ~/.claude/, which Claude Code treats as a sensitive path (Write / Edit there prompt every time in default
             and acceptEdits mode and are denied headless), while each skill's launcher rule (py.sh, this script, one option) runs it. Each one
             resolves the project like --state-dir (CLAUDE_PROJECT_DIR, else the cwd) and touches the keyed dir only.
             bash py.sh ledger.py --put pending.json|routing.json '<one JSON object>'      (the skills' form)
             bash py.sh ledger.py --put pending.json|routing.json < file / <<'JSON' … JSON   (scripts, a human)
                 -> ONE JSON object, from the one argument after the name, else from stdin (read as bytes, decoded as UTF-8);
                    written atomically into the keyed dir (created); prints `put <name> → <path>`. Bad JSON ->
                    `put refused: <reason>`, exit 1, nothing written. The skills use the argument: Claude Code's Bash check
                    refuses a command where an unquoted { is followed by a quote ("Contains brace with quote character"), which
                    every JSON heredoc body is, and it masks a { inside quotes (bash-guard treats those quoted arguments as data).
                    routing.json: the hook-owned per-step fields (UNIT_OWNED: agent_* and agents, from SubagentStop), the
                    gate-owned top-level fields (RUN_OWNED: blocks, last_block, check_error, from until-done.py) and the loop's
                    bound (RUN_FIXED: max_blocks, which no skill command sets) are never taken from the new JSON. When the file
                    holds the SAME run (same task and started_at) the stored values stay (a key the file does not hold is
                    dropped); a first put or a new run (another task or started_at) starts clean: an old run's tokens and block
                    count never leak into the next one, and none can be typed in. Exit 0 either way. Two things are named on the
                    put line: a key the JSON held with another value (ignored), and a stored value the put leaves behind (dropped:
                    a step left out, an id renamed, a new task or started_at): `(hook fields are the hooks': ignored agent_calls
                    on unit 2, blocks; dropped agent_output on unit 1)`, six names at most, then `and N more`. A put that
                    names none prints the line it always did. --run refuses these keys too.
             bash py.sh ledger.py --unit <id> key=value [key=value …]
                 -> merge the fields into that plan step of routing.json (a value that parses as JSON is stored as JSON —
                    3, true, null, {"from": …}, ["a.js"] — anything else as the string), atomic write, prints the step's new
                    status line. Unknown id, no routing.json, a hook- or gate-owned key -> `unit refused: …`, exit 1. The
                    skills single-quote the WHOLE word ('override={"from":"a","to":"b"}'): Claude Code refuses a word that
                    joins plain text to a quoted {…,…} (override='{…}') as brace expansion.
             bash py.sh ledger.py --run key=value [key=value …]    -> the same for the run's top-level fields (active=false,
                    until_done=true, needs_human="which rounding rule?"); prints the run's line. `units` is refused (that is
                    --put routing.json, or --unit for one step), as are the gate-owned keys.
             bash py.sh ledger.py --get pending.json|routing.json  -> the file as stored, or {} when there is none (creates nothing).
Windows:     Git Bash converts POSIX paths in arguments and environment variables for a Windows program, never inside the event
             JSON, so every path taken from the JSON goes through native_path() ("/c/Users/x" -> "C:/Users/x"); stdin is read as
             bytes and decoded as UTF-8 (Windows Python would decode a pipe in the ANSI code page and raise on the first non-ASCII
             byte, losing the receipt); the reports print UTF-8 whatever the console code page (stdout is reconfigured in main()).
Lock:        every read-modify-write of routing.json (attach_to_step, --put routing.json, --unit, --run, and the until-done
             gate's block counter) runs under RoutingLock (routing.json.lock), so concurrent writers keep each other's fields.
Never blocks a turn. As a hook, any error -> exit 0 silently (a receipt must never stop the work). The State commands are
the exception: they are run by a skill, not by Claude Code, and a refusal exits 1 so the skill knows nothing was written.
"""
import json, os, sys, re, time, datetime, pathlib, statistics

HOME = pathlib.Path(os.environ.get("HOME") or os.path.expanduser("~"))   # HOME first: on Windows expanduser("~") reads USERPROFILE and ignores HOME (the tests and users who set HOME need it)
LEDGER = HOME / ".claude" / "smartuse" / "ledger.jsonl"
PROJECTS = HOME / ".claude" / "smartuse" / "projects"
LEGACY_NOTE = "(from the 0.3.0 folder-name dir ~/.claude/smartuse/projects/{name}/ — shared by every repo of that name)"
STATE_FILES = ("pending.json", "routing.json")   # the files a skill writes, through --put / --unit / --run only
UNIT_OWNED = ("agent_calls", "agent_input", "agent_output", "agent_models", "agent_by_model", "agents")   # per plan step, by SubagentStop (attach_to_step)
RUN_OWNED = ("blocks", "last_block", "check_error")   # top level of routing.json, by the until-done gate
RUN_FIXED = ("max_blocks",)   # top level of routing.json: the loop's bound. No skill command sets it (--put drops it, --run refuses it); until-done.py and heartbeat.py read an int >= 1, else 6


def iso_now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def parse_ts(s):
    try:
        t = datetime.datetime.fromisoformat(s.replace("Z", "+00:00"))
        return t if t.tzinfo else t.replace(tzinfo=datetime.timezone.utc)   # r105 f7: a stamp with no zone is UTC (as recall.py reads it); a naive one raised in the compare with an aware time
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


def count(v):
    """A usage counter as an int: missing or null -> 0, a number or a numeric string -> int; anything else (text such as "n/a",
    true, a list, NaN) raises, and sum_usage skips that row."""
    if v is None:
        return 0
    if isinstance(v, bool) or not isinstance(v, (int, float, str)):
        raise ValueError(f"not a count: {v!r}")
    return int(v)


def sum_usage(transcript, since=None):
    """Per-model token totals from assistant records with message.usage, optionally only after `since`.
    Records that share one message id are partial views of the same API call (streamed content blocks / parallel
    tool calls); the LAST record carries the full counts, so per id we keep the MAX of each counter and count one call."""
    per_id, order = {}, []
    try:
        with open(transcript, encoding="utf-8", errors="ignore") as fh:
            for line in fh:
                try:   # one bad row (not an object, a message or usage that is not an object, a counter that is not a number) is skipped, never the rest of the file
                    r = json.loads(line)
                    if not isinstance(r, dict) or r.get("type") != "assistant":
                        continue
                    m = r.get("message") or {}
                    u = (m.get("usage") or {}) if isinstance(m, dict) else None
                    if not isinstance(u, dict) or not u:
                        continue
                    if since:
                        t = parse_ts(r.get("timestamp") or "")
                        if t and t < since:
                            continue
                    vals = {"input": count(u.get("input_tokens")), "output": count(u.get("output_tokens")),
                            "cache_read": count(u.get("cache_read_input_tokens")), "cache_create": count(u.get("cache_creation_input_tokens"))}
                    mid = m.get("id") or f"_{len(order)}"
                    if not isinstance(mid, str):
                        mid = json.dumps(mid, sort_keys=True)
                    cur = per_id.get(mid)
                    if cur is None:
                        per_id[mid] = {"model": str(m.get("model") or "unknown"), **vals}; order.append(mid)
                    else:
                        for k, v in vals.items():
                            cur[k] = max(cur[k], v)
                except Exception:
                    continue
    except Exception:
        pass
    totals, turns = {}, 0
    for mid in order:
        c = per_id[mid]
        d = totals.setdefault(c["model"], {"input": 0, "output": 0, "cache_read": 0, "cache_create": 0, "calls": 0})
        for k in ("input", "output", "cache_read", "cache_create"):
            d[k] += c[k]
        d["calls"] += 1; turns += 1
    return totals, turns


def sum_session(tp, since=None):
    """sum_usage over a session: its transcript plus every <session>/subagents/agent-*.jsonl next to it (a forked skill or a
    subagent spends its tokens there, not in the main transcript). on_stop and --recompute both count this way."""
    totals, turns = sum_usage(tp, since)
    try:
        sub = pathlib.Path(tp).with_suffix("") / "subagents"
        for af in sorted(sub.glob("agent-*.jsonl")) if sub.is_dir() else []:
            t2, n2 = sum_usage(str(af), since)
            for model, d2 in t2.items():
                d = totals.setdefault(model, {"input": 0, "output": 0, "cache_read": 0, "cache_create": 0, "calls": 0})
                for k in d2:
                    d[k] += d2[k]
            turns += n2
    except Exception:
        pass
    return totals, turns


def flat(totals):
    out = {"input": 0, "output": 0, "cache_read": 0, "cache_create": 0}
    for d in totals.values():
        for k in out:
            out[k] += d[k]
    return out


def by_model(totals):
    """{model: {calls, input, output}} from sum_usage totals; input = fresh + cache reads + cache creation, like total_input."""
    return {m: {"calls": int(d.get("calls") or 0),
                "input": int(d.get("input") or 0) + int(d.get("cache_read") or 0) + int(d.get("cache_create") or 0),
                "output": int(d.get("output") or 0)} for m, d in totals.items()}


def append(path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "a", encoding="utf-8") as fh:
        fh.write(json.dumps(obj, ensure_ascii=False) + "\n")


def write_json(path, obj):
    """Atomic: tmp file + os.replace. On Windows the replace raises PermissionError while another hook or the status line has
    the file open: retry 5 times, 20 ms apart; still failing -> drop the tmp file and give up. Never raises."""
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


LOCK_WAIT = 2.0    # seconds a routing.json writer waits for the lock before it writes unlocked (as before 1.0.9)
LOCK_STALE = 10.0  # a lock file older than this was left by a writer that died: it is removed


class RoutingLock:
    """Advisory lock around a read-modify-write of routing.json: `<file>.lock`, created with O_CREAT|O_EXCL (atomic on POSIX and
    Windows). The SubagentStop receipt (ledger.py attach_to_step), the until-done gate's block counter and the skills' --put /
    --unit / --run all take it, so two writers no longer drop each other's fields (two agents of one step ending together, or a
    receipt landing while the gate ran a long check). Held for milliseconds. Not taken within LOCK_WAIT, or not creatable (a
    read-only dir): the caller goes on unlocked, a hook never waits longer and never fails on it. The same class is in
    until-done.py and ledger.py (each hook is one file)."""
    def __init__(self, path):
        self.lock = path.with_name(path.name + ".lock")
        self.held = False

    def __enter__(self):
        end = time.monotonic() + LOCK_WAIT
        while True:
            try:
                fd = os.open(self.lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
                try:
                    os.write(fd, str(os.getpid()).encode())
                finally:
                    os.close(fd)
                self.held = True
                return self
            except FileExistsError:
                try:
                    if time.time() - self.lock.stat().st_mtime > LOCK_STALE:
                        self.lock.unlink()
                        continue
                except OSError:
                    pass
                if time.monotonic() >= end:
                    return self
                time.sleep(0.02)
            except OSError:
                return self

    def __exit__(self, *exc):
        if self.held:
            try:
                self.lock.unlink()
            except OSError:
                pass
            self.held = False
        return False


def safe_name(s):
    return "".join(c if c.isalnum() or c in "-_." else "-" for c in str(s or ""))[:80] or "run"


def archive_run(sdir, p):
    """run-plan closed: keep its routing.json (the receipt per plan step) under runs/ so /smartuse:receipts can show it later.
    Returns the archive's file name when it was written, else None."""
    routing = sdir / "routing.json"
    if p.get("skill") != "run-plan" or not routing.exists():
        return None
    try:
        r = json.loads(routing.read_text(encoding="utf-8"))
    except Exception:
        return None
    runs = sdir / "runs"; runs.mkdir(exist_ok=True)
    r.setdefault("closed_at", iso_now()); r["active"] = False
    name = f"{safe_name(r.get('started_at') or p.get('started_at'))}_{safe_name(r.get('task') or p.get('task'))}.json"
    written = write_json(runs / name, r)
    for marker in sdir.glob("receipt.*.done"):   # the run's per-agent claim markers go with it
        try:
            marker.unlink()
        except Exception:
            pass
    return name if written else None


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


def project_key(project):
    """The state-dir name of a project: its full resolved path with every character outside [A-Za-z0-9._-] replaced by "-"
    and a leading "-" dropped (/home/u/proj -> home-u-proj, C:/Users/u/proj -> C--Users-u-proj), the way Claude Code keys
    ~/.claude/projects/. Two repos that share a folder name get two state dirs. A path too long for a state folder to hold its files
    is shortened by fit_key() (0.7.1)."""
    base = str(PROJECTS)
    full = keyed_full(str(pathlib.Path(project).resolve()), base, os.name == "nt")
    return fit_key(full, base, os.name == "nt")


def state_dir(project, create=False):
    """~/.claude/smartuse/projects/<project_key()>/ — under the user's home, never inside the repo (team repos stay clean; same
    rule as heartbeat.py and until-done.py). The only dir the hooks read state from and write to, whether or not it exists yet:
    there is no fallback to the 0.3.0 folder-name dir (see legacy_dir()). create=True makes it (mkdir -p)."""
    d = PROJECTS / project_key(project)
    if create:
        d.mkdir(parents=True, exist_ok=True)
    return d


def legacy_dir(project):
    """The 0.3.0 state dir projects/<folder name>/ when it exists and is not the keyed dir, else None. 0.3.0 keyed the dir by
    the folder name alone, so it is shared by every repo of that name and its runs cannot be attributed to one of them: it is
    never migrated and never written. Display only — --receipts lists its archived runs, marked as shared. Never raises."""
    try:
        name = pathlib.Path(project).name
        if name in ("", ".", ".."):
            return None
        d, keyed = PROJECTS / name, state_dir(project)
        if not d.is_dir() or d.name == keyed.name:   # no old dir, or a repo at the file system root (its key is its folder name)
            return None
        if keyed.is_dir() and os.path.samefile(d, keyed):   # the same dir under two spellings (a case-insensitive file system)
            return None
        return d
    except Exception:
        return None


def stdin_json():
    """stdin as JSON, read as bytes and decoded as UTF-8: Windows Python decodes a piped stdin in the ANSI code page, where a
    non-ASCII byte (an agent name, a path) raises and the receipt would be lost; a bad byte becomes U+FFFD instead."""
    raw = sys.stdin.buffer.read() if hasattr(sys.stdin, "buffer") else sys.stdin.read().encode("utf-8", "replace")
    return json.loads(raw.decode("utf-8", "replace"))


def on_stop(data):
    project = pathlib.Path(os.environ.get("CLAUDE_PROJECT_DIR") or native_path(data.get("cwd")) or os.getcwd())
    sdir = state_dir(project)
    pending = sdir / "pending.json"
    if not pending.exists():
        return
    # Two Stop hooks may run at once (a user-level copy and the plugin's): claim the file atomically so only one writes.
    claimed = pending.with_name(f"pending.{os.getpid()}.claimed")
    try:
        os.replace(pending, claimed)   # not os.rename: Windows refuses an existing target, and a claimed file left under this PID (a reused PID, the 5-try path) would block the claim for good; a live PID's name is no other running hook's
    except OSError:
        return
    p = MISSING = object()
    for attempt in range(5):
        try:
            p = json.loads(claimed.read_text(encoding="utf-8"))
            break
        except FileNotFoundError:   # the other hook's rename took the file: that hook writes the line
            return
        except PermissionError:     # still open for the other hook's rename (Windows sharing violation): wait, as write_json does
            if attempt < 4:
                time.sleep(0.02)
        except (ValueError, RecursionError):   # bad JSON or bad bytes, or nesting too deep for the parser ('[' * 100000): the file is garbage, delete it
            claimed.unlink(missing_ok=True)
            return
    if p is MISSING:                # not readable after 5 tries: the file stays with its bytes, nothing is deleted (0.7.3 D-YK24)
        return
    pending = claimed
    since = parse_ts(p.get("started_at") or "")
    now0 = datetime.datetime.now(datetime.timezone.utc)
    if since and since > now0 + datetime.timedelta(seconds=60):
        # a forked skill wrote a local-time clock labelled Z (future) -> count the last 15 minutes instead of nothing
        since = now0 - datetime.timedelta(minutes=15)
        p["notes"] = (p.get("notes") or "") + " [started_at was in the future; window = last 15 min]"
    tp = native_path(data.get("transcript_path") or "")
    totals, turns = sum_session(tp, since)   # the main transcript + this session's subagents/agent-*.jsonl after started_at
    f = flat(totals)
    now = datetime.datetime.now(datetime.timezone.utc)
    rec = {
        "ts": iso_now(),
        "project": project.name,
        "project_path": str(project.resolve()),
        "session_id": data.get("session_id"),
        "skill": p.get("skill"),
        "task": p.get("task"),
        "mode": p.get("mode"),
        "started_at": since.astimezone(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ") if since else None,   # an offset (+08:00) is converted, never relabelled Z
        "duration_s": max(0, int((now - since).total_seconds())) if since else None,
        "assistant_calls": turns,
        "tokens": totals,
        "total_input": f["input"] + f["cache_read"] + f["cache_create"],
        "total_output": f["output"],
        "self_check": p.get("self_check"),
        "corrections": p.get("corrections"),
        "notes": p.get("notes"),
    }
    dup = False
    if LEDGER.exists():
        try:
            last = json.loads(LEDGER.read_text(encoding="utf-8").splitlines()[-1])
            dup = (last.get("session_id") == rec["session_id"] and last.get("task") == rec["task"] and last.get("skill") == rec["skill"]
                   and abs((parse_ts(last["ts"]) - now).total_seconds()) < 60)
        except Exception:
            pass
    try:
        name = archive_run(sdir, p)   # a duplicate line is not written, but a run-plan close is still archived
    except Exception:
        name = None
    if not dup:
        if name:
            rec["archive"] = name     # the archive's own file name: --view finds it even when started_at was written another way
        append(LEDGER, rec)
    pending.unlink(missing_ok=True)


def attach_to_step(sdir, rec):
    """One receipt per plan step: the agent's tokens land on the unit that run-plan marked "running" in routing.json.
    Exactly one running unit -> attach; none or several -> the receipt line stays unattached (never guess).
    The read, the sums and the write happen under RoutingLock, so agents that end together all count."""
    routing = sdir / "routing.json"
    with RoutingLock(routing):
        return _attach(routing, rec)


def _attach(routing, rec):
    try:
        r = json.loads(routing.read_text(encoding="utf-8"))
    except Exception:
        return None
    units = r.get("units") if isinstance(r, dict) else None   # null, or an entry that is not an object, no longer fails the whole attach
    running = [u for u in (units if isinstance(units, list) else []) if isinstance(u, dict) and u.get("status") == "running"]
    if len(running) != 1:
        return None
    u = running[0]
    u["agent_calls"] = int(u.get("agent_calls") or 0) + int(rec["assistant_calls"])
    u["agent_input"] = int(u.get("agent_input") or 0) + int(rec["total_input"])
    u["agent_output"] = int(u.get("agent_output") or 0) + int(rec["total_output"])
    u["agent_models"] = sorted(set(u.get("agent_models") or []) | set(rec["models"]))
    u["agents"] = (u.get("agents") or []) + [rec["agent_id"]]
    bm = u.get("agent_by_model") or {}
    for model, d in (rec.get("by_model") or {}).items():
        t = bm.setdefault(model, {"calls": 0, "input": 0, "output": 0})
        for k in ("calls", "input", "output"):
            t[k] = int(t.get(k) or 0) + int(d.get(k) or 0)
    u["agent_by_model"] = bm
    if not write_json(routing, r):
        return None
    return u.get("id")


def on_subagent_stop(data):
    project = pathlib.Path(os.environ.get("CLAUDE_PROJECT_DIR") or native_path(data.get("cwd")) or os.getcwd())
    sdir = state_dir(project)
    routing = sdir / "routing.json"
    if not routing.exists():
        return
    try:
        r = json.loads(routing.read_text(encoding="utf-8"))
    except Exception:
        r = None
    if isinstance(r, dict) and not r.get("active"):
        return   # the run closed (run-plan set "active": false): a late agent gets no receipt and no marker
    tp = native_path(data.get("agent_transcript_path") or data.get("transcript_path") or "")
    # Two SubagentStop hooks may run (a user-level copy and the plugin's): claim this agent once, atomically.
    aid = data.get("agent_id") or pathlib.Path(tp).stem
    marker = sdir / f"receipt.{aid}.done"
    try:
        fd = os.open(marker, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
        os.close(fd)
    except FileExistsError:
        return
    except Exception:
        pass
    totals, turns = sum_usage(tp)
    f = flat(totals)
    rec = {
        "ts": iso_now(),
        "project": project.name,
        "project_path": str(project.resolve()),
        "session_id": data.get("session_id"),
        "agent_id": data.get("agent_id"),
        "agent_name": data.get("agent_name") or data.get("agent_type"),
        "models": list(totals.keys()),
        "assistant_calls": turns,
        "total_input": f["input"] + f["cache_read"] + f["cache_create"],
        "total_output": f["output"],
        "by_model": by_model(totals),
    }
    try:
        rec["unit"] = attach_to_step(sdir, rec)
    except Exception:
        rec["unit"] = None
    append(sdir / "receipts.jsonl", rec)


def report(n=10):
    if not LEDGER.exists():
        print("ledger: empty (no task recorded yet)")
        return
    rows, bad = [], 0   # a line --view could not print is skipped and counted here too (0.8.2), in --view's words
    for l in LEDGER.read_text(encoding="utf-8", errors="replace").splitlines():
        if not l.strip():
            continue
        try:
            r = json.loads(l)
            ok = view_row(r) is not None   # the test only: the row printed is the one read, as before
        except Exception:
            ok = False
        if ok:
            rows.append(r)
        else:
            bad += 1
    if not rows:
        print("ledger: empty")
    else:
        for line in report_lines(rows, rows[-n:]):
            print(line)
    if bad:
        print(f"{bad} line{'' if bad == 1 else 's'} unreadable")


def report_lines(rows, shown):
    """The lines --report prints: `rows` is every ledger line (the count and the medians), `shown` the table's rows. A generator, so
    a line that cannot be formatted ends the output where it always did. --view prints these same lines (look B), so the two
    cannot disagree."""
    yield f"ledger: {len(rows)} tasks  ({LEDGER})"
    yield "| when | project | skill | mode | task | min | fresh-in | cache-read | out | self-check |"
    yield "|---|---|---|---|---|---|---|---|---|---|"
    for r in shown:
        f = flat(r.get("tokens") or {})
        yield (f"| {str(r.get('ts',''))[:16]} | {r.get('project')} | {r.get('skill')} | {r.get('mode')} | {str(r.get('task',''))[:40]} | "
               f"{(r.get('duration_s') or 0)/60:.1f} | {f['input'] + f['cache_create']:,} | {f['cache_read']:,} | {r.get('total_output',0):,} | {r.get('self_check') or ''} |")
    ins = [r.get("total_input", 0) for r in rows]; outs = [r.get("total_output", 0) for r in rows]
    yield f"median total-in {int(statistics.median(ins)):,} (mostly cache reads) · median out {int(statistics.median(outs)):,} · total out {sum(outs):,}"
    by = {}
    for r in rows:
        k = f"{r.get('skill')}/{r.get('mode')}"; by.setdefault(k, []).append(r.get("total_output", 0))
    yield "by skill/mode (median out): " + " · ".join(f"{k} {int(statistics.median(v)):,} (n={len(v)})" for k, v in by.items())


def fmt_k(n):
    n = int(n or 0)
    return f"{n/1000:.1f}k" if n >= 1000 else str(n)


def short_model(m):
    """claude-fable-5-1 -> fable (summary line only): drop the vendor prefix, a date stamp and the -N-N version."""
    return re.sub(r"(-\d+){1,2}$", "", re.sub(r"-\d{8}$", "", re.sub(r"^claude-", "", str(m)))) or str(m)


def short_models(models):
    """Short names per model; if two would collide (sonnet-4-5 and sonnet-5-5) only the vendor prefix goes."""
    s = {m: short_model(m) for m in models}
    if len(set(s.values())) < len(s):
        s = {m: re.sub(r"^claude-", "", str(m)) for m in models}
    return s


def run_totals(units):
    """Agent tokens over the plan steps: total in/out, the per-model sum of the units' agent_by_model, and the delegated
    (non-judgment) output for runs archived before agent_by_model existed."""
    t = {"input": 0, "output": 0, "by_model": {}}
    del_out = 0
    for u in units:
        ai, ao = int(u.get("agent_input") or 0), int(u.get("agent_output") or 0)
        t["input"] += ai; t["output"] += ao
        if u.get("tier") != "judgment":
            del_out += ao
        for model, d in (u.get("agent_by_model") or {}).items():
            x = t["by_model"].setdefault(model, {"calls": 0, "input": 0, "output": 0})
            for k in x:
                x[k] += int(d.get(k) or 0)
    return t, del_out


def summary_line(r, units, totals, del_out):
    n_done = sum(1 for u in units if u.get("status") in ("pass", "blocked"))
    n_pass = sum(1 for u in units if u.get("status") == "pass")
    line = (f"steps {n_pass} pass · {n_done - n_pass} blocked · {len(units) - n_done} open · "
            f"agent tokens in {fmt_k(totals['input'])} / out {fmt_k(totals['output'])}")
    bm, tot_out = totals["by_model"], totals["output"]
    if bm:
        names = short_models(bm)
        line += " · agent out by model: " + " · ".join(f"{names[m]} {(100 * d['output'] // tot_out) if tot_out else 0}%"
                                                        for m, d in sorted(bm.items(), key=lambda kv: (-kv[1]["output"], kv[0])))
    else:
        # a run archived by 0.3.0 has agent_models but no agent_by_model: keep the old delegated-share line
        models = sorted({m for u in units for m in (u.get("agent_models") or [])})
        if models:
            line += f" · delegated out {fmt_k(del_out)} ({(100 * del_out // tot_out) if tot_out else 0}% of agent output) on {', '.join(models)}"
    if r.get("needs_human"):
        line += f" · needs_human: {r['needs_human']}"
    return line


def read_run(path):
    """A routing.json / archived run as a dict, else None (missing, unreadable, not an object)."""
    try:
        r = json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return None
    return r if isinstance(r, dict) else None


def archive_name(r):
    """The file name archive_run() gives a run under runs/: <started_at>_<task>.json."""
    return f"{safe_name(r.get('started_at'))}_{safe_name(r.get('task'))}.json"


def legacy_runs(ldir):
    """The 0.3.0 folder-name dir's runs as [(archive name, path)], newest first: runs/*.json, plus routing.json when that run
    is closed ("active" false) and not archived under runs/ already (run-plan's close leaves both). An active routing.json
    there is a run the upgrade cut off: no hook reads it any more, and it is not listed. Read only; any error -> [] (a broken
    old dir never hides the keyed runs)."""
    try:
        runs = {p.name: p for p in (ldir / "runs").glob("*.json")} if (ldir / "runs").is_dir() else {}
        r = read_run(ldir / "routing.json")
        if r is not None and not r.get("active") and archive_name(r) not in runs:
            runs[archive_name(r)] = ldir / "routing.json"
        return [(n, runs[n]) for n in sorted(runs, reverse=True)]
    except Exception:
        return []


def pick_runs(which):
    """which: None -> the latest run (routing.json, else newest archived run); a task name -> the newest archived run whose
    file name (<started_at>_<task>) contains it (else the active run); "all" -> every archived run, newest first.
    The keyed dir comes first. The 0.3.0 folder-name dir (legacy_dir) only adds its runs after it: for None when the keyed
    dir holds no run, for a task name when nothing in the keyed dir matches it, for "all" after the keyed runs.
    -> project, keyed dir, [(path, legacy)]."""
    project = pathlib.Path(os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd())
    sdir, ldir = state_dir(project), legacy_dir(project)
    routing = sdir / "routing.json"
    runs = sorted((sdir / "runs").glob("*.json"), reverse=True) if (sdir / "runs").is_dir() else []
    old = legacy_runs(ldir) if ldir else []
    if which == "all":
        picks = [(p, False) for p in runs] + [(p, True) for _, p in old]
    elif which:
        w, cur = which.lower(), read_run(routing)
        picks = [(p, False) for p in runs if w in p.name.lower()][:1]
        if not picks and cur is not None and w in archive_name(cur).lower():
            picks = [(routing, False)]   # the keyed run in progress, named
        if not picks:
            picks = [(p, True) for n, p in old if w in n.lower()][:1]
        if not picks and routing.exists():
            picks = [(routing, False)]
    elif routing.exists():
        picks = [(routing, False)]
    else:
        picks = [(p, False) for p in runs[:1]] or [(p, True) for _, p in old[:1]]
    return project, sdir, picks


def run_block(path, r, legacy=False, project_name=""):
    """The lines --receipts prints for one run (markdown form): the header, the LEGACY_NOTE line for a run from the 0.3.0 dir, one
    row per plan step, then summary_line. A generator, as report_lines. --view prints this same block under its report table."""
    units = r.get("units") or []
    totals, del_out = run_totals(units)
    state = "active" if r.get("active") else "closed"
    yield f"receipts: {r.get('task')} · dial {r.get('dial')} · started {r.get('started_at')} · {state} · {len(units)} steps  ({path})"
    if legacy:
        yield LEGACY_NOTE.format(name=project_name)
    yield "| # | step | tier | model | override | outcome | esc | verify | calls | in | out | check |"
    yield "|---|---|---|---|---|---|---|---|---|---|---|---|"
    for u in units:
        ov = u.get("override")
        ov_s = f"{ov.get('from')}→{ov.get('to')}" if isinstance(ov, dict) and ov else ((ov if isinstance(ov, str) else json.dumps(ov, ensure_ascii=False))[:30] if ov else "")   # an override typed as text (or a list) is shown as it is
        ai, ao = int(u.get("agent_input") or 0), int(u.get("agent_output") or 0)
        yield (f"| {u.get('id')} | {str(u.get('title') or '')[:36]} | {u.get('tier') or ''} | {u.get('model') or ''} | {ov_s} | "
               f"{u.get('status') or u.get('outcome') or 'pending'} | {'yes' if u.get('escalated') else ''} | {u.get('verify') or ''} | "
               f"{u.get('agent_calls') or ''} | {fmt_k(ai) if ai else ''} | {fmt_k(ao) if ao else ''} | {str(u.get('check') or '')[:40]} |")
    yield summary_line(r, units, totals, del_out)


def receipts(which=None, as_json=False):
    """One row per plan step plus a summary line (markdown), or with as_json the run(s) as JSON: one object for a single run,
    a list for "all" — {"task","dial","started_at","closed_at","active","needs_human","path","legacy","steps":[units verbatim],
    "totals":{"input","output","by_model":{model:{calls,input,output}}}}. Nothing else is printed in JSON mode. A run from the
    0.3.0 folder-name dir has "legacy": true, and in markdown a LEGACY_NOTE line under its header."""
    project, sdir, picks = pick_runs(which)
    if not picks:
        if as_json:
            print(json.dumps([] if which == "all" else None)); return
        print(f"receipts: no run-plan run recorded for {project.name} ({sdir})"); return
    out = []
    for path, legacy in picks:
        r = read_run(path)
        if r is None:
            if not as_json:
                print(f"receipts: cannot read {path}")
            continue
        if as_json:
            units = r.get("units") or []
            totals, del_out = run_totals(units)
            out.append({"task": r.get("task"), "dial": r.get("dial"), "started_at": r.get("started_at"), "closed_at": r.get("closed_at"),
                        "active": bool(r.get("active")), "needs_human": r.get("needs_human"), "path": str(path), "legacy": legacy,
                        "steps": units, "totals": totals})
            continue
        for line in run_block(path, r, legacy, project.name):
            print(line)
        if len(picks) > 1:
            print()
    if as_json:
        print(json.dumps(out if which == "all" else (out[0] if out else None), indent=2, ensure_ascii=False))


def clean_text(s, n=60):
    """A field of the ledger or of a run, made safe to print: a control character (C0, DEL, C1), a line or paragraph separator
    and a lone surrogate each become one space, then the text is cut at n characters. Never raises."""
    return "".join(" " if (ord(c) < 32 or 127 <= ord(c) < 160 or c in "\u2028\u2029" or 0xD800 <= ord(c) <= 0xDFFF) else c
                   for c in str(s))[:n]


def clean_deep(v, n=200):
    """A run read from a file with every string in it passed through clean_text, a dict's keys included (a model name under
    agent_by_model is printed); numbers and the shape stay as they are. Two keys that clean to the same text stay two keys
    (the later one gets " (2)", " (3)" ...), so no count is lost."""
    if isinstance(v, str):
        return clean_text(v, n)
    if isinstance(v, list):
        return [clean_deep(x, n) for x in v]
    if isinstance(v, dict):
        out = {}
        for k, x in v.items():
            ck = clean_text(k, n) if isinstance(k, str) else k
            base, i = ck, 1
            while ck in out:
                i += 1
                ck = f"{base} ({i})"
            out[ck] = clean_deep(x, n)
        return out
    return v


VIEW_MAX = 1e15   # --view's bound on duration_s / total_input / total_output: past it (10**400 would overflow the median) the line is unreadable


def view_row(r):
    """A ledger line as --view prints it, or None when it cannot be printed: not a JSON object, a number field that is not a
    number below VIEW_MAX, or tokens that flat() cannot add. A printed text field is cleaned and cut (task and project are the model's
    words). Works on a copy; the ledger is never changed."""
    if not isinstance(r, dict):
        return None
    c = dict(r)
    for k in ("duration_s", "total_input", "total_output"):
        v = c.get(k, 0)
        if not (isinstance(v, (int, float)) and not isinstance(v, bool) and abs(v) < VIEW_MAX):   # NaN, inf and a count too big to add or halve fail too
            return None
    for k in ("ts", "project", "skill", "mode", "task", "self_check"):
        if c.get(k) is not None:
            c[k] = clean_text(c[k], 200 if k == "task" else 80)   # task: not cut below safe_name's 80, so archive_name(c) still names the run's file
    try:
        list(report_lines([c], [c]))   # a dry run of the report's own formatting: a line it cannot print is not shown
    except Exception:
        return None
    return c


def view_args(args):
    """--view's words -> (N or None, task word or None, every run?), or None for an option it does not know. Digits are N (the
    last N runs), `all` every run, any other word a task filter (the first one); order does not matter."""
    n = word = None
    every = False
    for a in args:
        if a.startswith("-"):
            return None
        if a.lower() == "all":
            every = True
        elif a.isascii() and a.isdigit():
            n = n if n is not None else int(a[:9])
        elif word is None:
            word = a.lower()
    return n, word, every


def net_or_device(pp):
    """True for a path that can reach a share or a device: two leading separators (\\\\host\\share, //host/share) or a \\\\?\\, \\\\.\\, \\??\\
    or GLOBALROOT form anywhere in it. Decided on the text alone, before any file system call (recall.py's rule): on Windows merely
    resolving such a path makes an SMB attempt to the host."""
    t = pp.replace("\\", "/")
    return t.startswith("//") or "/??/" in t or "//?/" in t or "//./" in t or "GLOBALROOT" in t.upper()


def line_archive(r):
    """The archive file name of a run-plan ledger line: the name the Stop hook recorded on it ("archive"), else, for a line written
    before it recorded one or holding one that is not a plain file name, archive_name() of the line (its started_at and task)."""
    name = r.get("archive")
    if isinstance(name, str) and re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9._-]{0,199}\.json", name):
        return name
    return archive_name(r)


def view_steps(r):
    """A run-plan ledger line -> (the archived run, its path), else (None, None): the run's own archive only, runs/<line_archive(r)>
    in the state folder the key rule gives for the line's project_path. A project_path that is not an absolute path, holds `..`, or is a
    share or device path (net_or_device: refused by its text, no file system call)
    is never used; nothing is created; a file that is missing or unreadable is None. Never raises."""
    try:
        pp = r.get("project_path")
        if not isinstance(pp, str) or net_or_device(pp) or not os.path.isabs(pp) or ".." in pathlib.PurePath(pp).parts:
            return None, None
        path = state_dir(pathlib.Path(pp)) / "runs" / line_archive(r)
        return read_run(path), path
    except Exception:
        return None, None


def view_block(path, run):
    """The --receipts block of a run for --view, its strings cleaned, as lines; a run that cannot be printed -> one line."""
    try:
        return list(run_block(path, clean_deep(run)))
    except Exception:
        return [f"steps: unreadable ({path.name})"]


def view(args):
    """--view [N] [task word] [all]: the --report table of the last N runs (default 10; a word: every run of the tasks holding it; `all`:
    every run), then, under it, the --receipts block of each run-plan run shown, each read from its own archive (view_steps), or
    `steps: not kept (<archive name>)`; then a block `running now` when this project's routing.json is active. Read only: nothing
    is created or written. The ledger is anyone's data: a line that is not a JSON object, or has a field it cannot print, is
    skipped and counted (`N lines unreadable`), and every printed field is cleaned (clean_text). The table and its closing lines
    are report_lines, the blocks run_block: --view and --report / --receipts cannot disagree."""
    a = view_args(args)
    if a is None:
        return refuse("view", "unknown option; use --view [N] [task word] [all]")
    n, word, every = a
    if n is not None and n < 1:
        return refuse("view", "N must be 1 or more")
    rows, bad, out = [], 0, []
    have = LEDGER.exists()
    if not have:
        out.append("ledger: empty (no task recorded yet)")
    else:
        try:
            text = LEDGER.read_text(encoding="utf-8", errors="replace")
        except OSError:
            return refuse("view", f"cannot read {LEDGER}")
        for l in text.splitlines():
            if not l.strip():
                continue
            try:
                r = view_row(json.loads(l))
            except Exception:
                r = None
            if r is None:
                bad += 1
            else:
                rows.append(r)
    shown = [r for r in rows if word in str(r.get("task") or "").lower()] if word else rows
    cap = n if n is not None else (None if (every or word) else 10)
    shown = shown[-cap:] if cap else shown
    if have:
        out += list(report_lines(rows, shown)) if rows else ["ledger: empty"]
        if rows and word and not shown:
            out.append(f'no run of a task holding "{clean_text(word)}"')
        if bad:
            out.append(f"{bad} line{'' if bad == 1 else 's'} unreadable")
    for r in shown:
        if r.get("skill") != "run-plan":
            continue
        run, path = view_steps(r)
        out.append("")
        out += view_block(path, run) if run is not None else [f"steps: not kept ({line_archive(r)})"]
    cur_path = state_dir(cli_project()) / "routing.json"
    cur = read_run(cur_path)
    if cur is not None and cur.get("active") and (not word or word in archive_name(cur).lower()):
        out += ["", "running now"] + view_block(cur_path, cur)
    print("\n".join(out).encode("utf-8", "backslashreplace").decode("utf-8"))   # a lone surrogate that got past the cleaning prints as \udXXX; the print never raises
    return 0


def recompute():
    """Re-sum every ledger line whose session transcript still exists (used after a counting-rule change)."""
    import glob
    if not LEDGER.exists():
        print("ledger: empty"); return
    rows = [json.loads(l) for l in LEDGER.read_text(encoding="utf-8").splitlines() if l.strip()]
    changed = 0
    for r in rows:
        sid = r.get("session_id"); end = parse_ts(r.get("ts") or "")
        if not sid or not end:
            continue
        hits = glob.glob(str(HOME / ".claude" / "projects" / "*" / f"{sid}.jsonl"))
        if not hits:
            continue
        since = parse_ts(r.get("started_at") or "")
        if not since or since > end:
            dur = int(r.get("duration_s") or 0)
            since = end - datetime.timedelta(seconds=dur + 5 if dur > 0 else 15 * 60)
        totals, turns = sum_session(hits[0], since); f = flat(totals)
        r.update({"tokens": totals, "assistant_calls": turns, "total_input": f["input"] + f["cache_read"] + f["cache_create"], "total_output": f["output"], "recomputed": iso_now()})
        changed += 1
    LEDGER.write_text("".join(json.dumps(x, ensure_ascii=False) + "\n" for x in rows), encoding="utf-8")
    print(f"ledger: recomputed {changed} of {len(rows)} lines")


def print_state_dir(create=False):
    """--state-dir [--create]: print the state dir the hooks use for the current project (CLAUDE_PROJECT_DIR, else the cwd):
    always the keyed dir of state_dir(), never the 0.3.0 folder-name dir, even when only that one exists. Nothing is created
    unless --create (mkdir -p). Forward slashes also on Windows (as_posix): the readers are bash — the skills' `!` lines,
    bench/ab.sh — and Git Bash takes C:/Users/... everywhere, while a backslash path needs quoting."""
    print(state_dir(cli_project(), create=create).as_posix())


def cli_project():
    """The project of a command-line call (--state-dir, --put, --unit, --run, --get): CLAUDE_PROJECT_DIR, else the cwd."""
    return pathlib.Path(os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd())


def refuse(cmd, why):
    """One line on stderr — `<cmd> refused: <why>` — and exit status 1 for the caller to return."""
    print(f"{cmd} refused: {why}", file=sys.stderr)
    return 1


def strict_json(text):
    """json.loads without NaN / Infinity (Python accepts them; they are not JSON and other readers choke on them)."""
    def no_constant(c):
        raise ValueError(f"{c} is not JSON")
    return json.loads(text, parse_constant=no_constant)


def json_or_text(v):
    """A key=value value: the JSON value when it parses (3, 2.5, true, null, {"a": 1}, ["x"], "quoted"), else the text as is."""
    try:
        return strict_json(v)
    except Exception:
        return v


def units_of(r):
    """routing.json's plan steps that are objects (a malformed entry is skipped, never raised on)."""
    units = r.get("units") if isinstance(r, dict) else None
    return [u for u in units if isinstance(u, dict)] if isinstance(units, list) else []


def oneline(s, n=60):
    s = " ".join(str(s).split())
    return s if len(s) <= n else s[:n - 1] + "…"


def unit_line(u, n):
    """unit 2/3 · build·opus · pass · verify no gaps · escalated · override mechanical→build · "build route" """
    tm = "·".join(str(x) for x in (u.get("tier"), u.get("model")) if x)
    bits = [f"unit {u.get('id')}/{n}"] + ([tm] if tm else []) + [str(u.get("status") or "pending")]
    if u.get("verify"):
        bits.append(f"verify {oneline(u['verify'], 40)}")
    if u.get("escalated"):
        bits.append("escalated")
    ov = u.get("override")
    if isinstance(ov, dict) and ov:
        bits.append(f"override {ov.get('from')}→{ov.get('to')}")
    if u.get("title"):
        bits.append(f'"{oneline(u["title"], 40)}"')
    return " · ".join(bits)


def run_line(r):
    """run csv-export · dial safe · active · until-done · steps 1 pass · 0 blocked · 2 open · needs_human: …"""
    units = units_of(r)
    n_pass = sum(1 for u in units if u.get("status") == "pass")
    n_blocked = sum(1 for u in units if u.get("status") == "blocked")
    bits = [f"run {r.get('task')}", f"dial {r.get('dial')}", "active" if r.get("active") else "closed"]
    if r.get("until_done"):
        bits.append("until-done")
    bits.append(f"steps {n_pass} pass · {n_blocked} blocked · {len(units) - n_pass - n_blocked} open")
    if r.get("needs_human"):
        bits.append(f"needs_human: {oneline(r['needs_human'], 80)}")
    return " · ".join(bits)


def arg_text(a):
    """A command-line argument as UTF-8 text: bytes the file-system decoding could not map come back as U+FFFD, never as lone
    surrogates that would make the UTF-8 write fail."""
    try:
        return os.fsencode(a).decode("utf-8", "replace")
    except Exception:
        return a


def put(args):
    """--put <name> ['<json>']: one JSON object -> <keyed state dir>/<name>, atomic. The JSON is the one argument after the
    name (the skills' form: Claude Code's Bash check refuses a command where an unquoted { is followed by a quote, which a
    JSON heredoc body always is, and masks the { inside a single-quoted argument), else stdin. routing.json never takes the
    hook-owned fields from the JSON and says what it ignored or dropped (keep_hook_fields; see the module docstring, State)."""
    name = args[0] if args else ""
    if name not in STATE_FILES:
        return refuse("put", f"{name or 'no file name'}: give one of {' / '.join(STATE_FILES)}")
    if len(args) > 2:
        return refuse("put", f"one JSON argument after {name}, got {len(args) - 1} — single-quote the whole object")
    if len(args) == 2:
        text = arg_text(args[1])
    elif sys.stdin is None or sys.stdin.isatty():
        return refuse("put", f"no JSON: give it as one single-quoted argument after {name}, or on stdin")
    else:
        raw = sys.stdin.buffer.read() if hasattr(sys.stdin, "buffer") else sys.stdin.read().encode("utf-8", "replace")
        text = raw.decode("utf-8-sig", "replace")   # bytes -> UTF-8 whatever the console code page; a BOM is dropped
    if not text.strip():
        return refuse("put", f"no JSON: the argument or stdin is empty — give one JSON object {{…}}")
    try:
        obj = strict_json(text)
    except Exception as e:
        return refuse("put", f"not valid JSON: {e}")
    if not isinstance(obj, dict):
        return refuse("put", f"{name} must be one JSON object {{…}}, got {type(obj).__name__}")
    path = state_dir(cli_project(), create=True) / name
    with RoutingLock(path):   # routing.json: a receipt can't land between the read of the stored run and the write (pending.json takes its own lock, harmlessly)
        if name == "routing.json":
            units = obj.get("units", [])
            if not isinstance(units, list) or not all(isinstance(u, dict) for u in units):
                return refuse("put", '"units" must be a list of objects, one per plan step')
            ids = [str(u.get("id")) for u in units if u.get("id") is not None]
            dup = sorted({i for i in ids if ids.count(i) > 1})
            if dup:
                return refuse("put", f"unit id {', '.join(dup)} appears twice — --unit <id> must name one step")
            old = read_run(path)
            same = old is not None and (old.get("task"), old.get("started_at")) == (obj.get("task"), obj.get("started_at"))
            ignored, dropped = keep_hook_fields(obj, units, old, same)
        else:
            ignored, dropped = [], []
        if not write_json(path, obj):
            return refuse("put", f"cannot write {path.as_posix()}")
    parts = []
    for word, names in (("ignored", ignored), ("dropped", dropped)):
        if names:
            more = len(names) - 6
            parts.append(word + " " + ", ".join(names[:6]) + (f", and {more} more" if more > 0 else ""))
    tail = " (hook fields are the hooks': " + "; ".join(parts) + ")" if parts else ""
    print(f"put {name} → {path.as_posix()}{tail}")
    return 0


def keep_hook_fields(obj, units, old, same):
    """--put routing.json: the hooks' fields are never the input's. `old` = the stored run (None when there is none), `same` = it is
    the SAME run (same task and started_at). Every RUN_OWNED / RUN_FIXED key of `obj` and every UNIT_OWNED key of each step in `units`
    (obj's own list) takes the stored value when `same` (a step is found by its id as text, so 2 and "2" are one step), or is dropped
    when there is none: a new run, a first put and a step with no stored twin start with no tokens and no blocks. Changes obj in place.
    Returns (ignored, dropped), both as text. ignored: a key the input held whose value differs from what now stands (an honest --get,
    edit, --put carries equal values back: nothing to say). dropped: a stored hook value that does not survive the put, because the run
    is a new one or its step was left out or got another id; nothing says so otherwise, and the tokens are real. A unit id is cleaned
    (clean_text, 40) before it is named."""
    def differs(a, b):
        return json.dumps(a, sort_keys=True, default=str) != json.dumps(b, sort_keys=True, default=str)

    def on(uid, n):
        return " on unit " + (clean_text(uid, 40) if uid is not None else "#" + str(n))

    def keep(d, stored, label, out):
        for k in (UNIT_OWNED if label else RUN_OWNED + RUN_FIXED):
            had = k in d
            if stored is not None and k in stored:
                held = d.get(k)
                d[k] = stored[k]
                if had and differs(held, stored[k]):
                    out.append(k + label)
            elif had:
                del d[k]
                out.append(k + label)

    ignored, dropped = [], []
    twins = {str(u.get("id")): u for u in units_of(old) if u.get("id") is not None} if same else {}
    for n, u in enumerate(units, 1):
        uid = u.get("id")
        keep(u, twins.get(str(uid)) if uid is not None else None, on(uid, n), ignored)
    keep(obj, old if same else None, "", ignored)
    if old is not None:
        found = {str(u.get("id")) for u in units if u.get("id") is not None} if same else set()
        for n, o in enumerate(units_of(old), 1):
            oid = o.get("id")
            if oid is None or str(oid) not in found:
                dropped += [k + on(oid, n) for k in UNIT_OWNED if k in o]
        if not same:
            dropped += [k for k in RUN_OWNED + RUN_FIXED if k in old]
    return ignored, dropped


def parse_pairs(cmd, pairs, owned):
    """key=value words -> ({key: value}, None) or (None, exit status after a refusal). `owned` = {key: why it is refused}."""
    fields = {}
    for p in pairs:
        k, eq, v = arg_text(p).partition("=")
        k = k.strip()
        if not eq or not k:
            return None, refuse(cmd, f"{p!r} is not key=value (single-quote the whole word when the value has spaces: 'check=12 passing')")
        if k in owned:
            return None, refuse(cmd, f"{k}: {owned[k]}")
        fields[k] = json_or_text(v)
    if not fields:
        return None, refuse(cmd, "nothing to set — give key=value …")
    return fields, None


def load_routing(cmd):
    """-> (path, routing dict, None) or (None, None, exit status after a refusal)."""
    path = state_dir(cli_project()) / "routing.json"
    if not path.exists():
        return None, None, refuse(cmd, f"no routing.json in {path.parent.as_posix()} — write the plan first: --put routing.json")
    r = read_run(path)
    if r is None:
        return None, None, refuse(cmd, f"{path.as_posix()} is not a JSON object — write the plan again: --put routing.json")
    return path, r, None


def set_unit(args):
    """--unit <id> key=value …: merge into that plan step of routing.json."""
    if not args or "=" in args[0]:
        return refuse("unit", "usage: --unit <id> key=value [key=value …] — the step id comes first")
    uid = args[0]
    fields, rc = parse_pairs("unit", args[1:], {k: "written by the SubagentStop hook (the agents' real tokens), never by a skill"
                                                for k in UNIT_OWNED})
    if fields is None:
        return rc
    with RoutingLock(state_dir(cli_project()) / "routing.json"):
        return _set_unit_locked(uid, fields)


def _set_unit_locked(uid, fields):
    path, r, rc = load_routing("unit")
    if r is None:
        return rc
    units = units_of(r)
    u = next((x for x in units if x.get("id") is not None and str(x.get("id")) == uid), None)
    if u is None:
        return refuse("unit", f"no unit {uid} in routing.json (units: {', '.join(str(x.get('id')) for x in units) or 'none'})")
    u.update(fields)
    if not write_json(path, r):
        return refuse("unit", f"cannot write {path.as_posix()}")
    print(unit_line(u, len(units)) + f"  (set {', '.join(fields)})")
    return 0


def set_run(args):
    """--run key=value …: merge into the top level of routing.json."""
    owned = {"units": "the plan goes in with --put routing.json, one step's fields with --unit <id> key=value",
             **{k: "written by the until-done gate, never by a skill" for k in RUN_OWNED},
             **{k: "the loop's bound is fixed (the gate reads an int >= 1, else 6); no skill sets it" for k in RUN_FIXED}}
    fields, rc = parse_pairs("run", args, owned)
    if fields is None:
        return rc
    with RoutingLock(state_dir(cli_project()) / "routing.json"):
        return _set_run_locked(fields)


def _set_run_locked(fields):
    path, r, rc = load_routing("run")
    if r is None:
        return rc
    r.update(fields)
    if not write_json(path, r):
        return refuse("run", f"cannot write {path.as_posix()}")
    print(run_line(r) + f"  (set {', '.join(fields)})")
    return 0


def get(args):
    """--get <name>: the file as stored, or {} when there is none. Read only: no dir is created."""
    name = args[0] if args else ""
    if name not in STATE_FILES:
        return refuse("get", f"{name or 'no file name'}: give one of {' / '.join(STATE_FILES)}")
    path = state_dir(cli_project()) / name
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except FileNotFoundError:
        text = "{}"
    print(text.rstrip("\n"))
    return 0


def state_cli(cmd, args):
    """--put / --unit / --run / --get -> exit status. Unlike the hooks these fail loudly: the skill must know the write
    did not happen."""
    try:
        return {"--put": put, "--unit": set_unit, "--run": set_run, "--get": get}[cmd](args)
    except Exception as e:
        return refuse(cmd.lstrip("-"), f"{type(e).__name__}: {e}")


def main():
    for stream in (sys.stdout, sys.stderr):   # the renderers print "·": on Windows a pipe defaults to cp1252, which the reader shows as mojibake
        try:
            stream.reconfigure(encoding="utf-8")
        except Exception:
            pass
    if len(sys.argv) > 1 and sys.argv[1] == "--state-dir":
        print_state_dir(create="--create" in sys.argv[2:]); return
    if len(sys.argv) > 1 and sys.argv[1] in ("--put", "--unit", "--run", "--get"):
        sys.exit(state_cli(sys.argv[1], sys.argv[2:]))
    if len(sys.argv) > 1 and sys.argv[1] == "--recompute":
        recompute(); return
    if len(sys.argv) > 1 and sys.argv[1] == "--receipts":
        args = sys.argv[2:]
        receipts(next((a for a in args if a != "--json"), None), as_json="--json" in args); return
    if len(sys.argv) > 1 and sys.argv[1] == "--view":
        try:
            rc = view(sys.argv[2:])
        except Exception as e:   # the view never ends on a traceback
            rc = refuse("view", f"{type(e).__name__}: {e}")
        sys.exit(rc)
    if len(sys.argv) > 1 and sys.argv[1] == "--report":
        a = sys.argv[2] if len(sys.argv) > 2 else ""
        if a and not (a.isascii() and a.isdigit()):
            sys.exit(refuse("report", "N must be a whole number; use --report [N]"))
        if a and int(a[:9]) < 1:
            sys.exit(refuse("report", "N must be 1 or more"))
        report(int(a[:9]) if a else 10)
        return
    try:
        data = stdin_json()
    except Exception:
        return
    if not isinstance(data, dict):
        return
    ev = data.get("hook_event_name") or ""
    try:
        if ev == "SubagentStop":
            on_subagent_stop(data)
        else:
            on_stop(data)
    except Exception:
        pass


main()
