#!/usr/bin/env python3
"""until-done.py — Stop hook: the deterministic half of `run-plan --until-done`.

When the project's routing.json is active with "until_done": true, the turn may NOT end while units are still pending /
running / failed, or while the repo's check command fails. The hook blocks the stop with a reason the model reads ("units
left: 3, 4 · check failed: …"), so the session keeps working. It lets the turn end when:
  - routing.needs_human is set (the model wrote the question it needs answered),
  - every unit is pass / blocked and the check passes (or no check is configured),
  - the hook has blocked `max_blocks` times for this run (default 6, and 6 for any value that is not an int >= 1; the counter `blocks` lives in routing.json),
  - the counter cannot be saved (routing.json is written atomically; a block that is not counted would never reach max_blocks),
  - the run was closed, replaced or answered (needs_human) while the gate worked: the block is counted on routing.json as it is
    at write time, under RoutingLock (routing.json.lock, shared with ledger.py), so a receipt that landed during a long check is kept,
  - routing.active is false,
  - a `command` unit (run-plan's no-model tier: one shell command run as a background task) is running and the Stop input's
    own `background_tasks` (Claude Code 2.1.308: [{id, type, status, …}]) lists a live task: ending the turn is waiting, not
    quitting — the command's end notification wakes the session to record it — and no block is spent (a long render would
    otherwise use up max_blocks and switch the gate off for the rest of the run).
Claude Code sets stop_hook_active=true on EVERY Stop that follows a block, so the gate ignores that flag on purpose:
allowing on it would push exactly once per user prompt. The loop is bounded by `max_blocks` instead.
State dir: ~/.claude/smartuse/projects/<key>/ (shared with heartbeat.py and ledger.py). <key> is the repo's full resolved
path with every character outside [A-Za-z0-9._-] replaced by "-" and a leading "-" dropped (/home/u/proj -> home-u-proj,
C:/Users/u/proj -> C--Users-u-proj), the way Claude Code keys ~/.claude/projects/, so two repos that share a folder name no
longer share routing.json. The gate reads and writes routing.json in that keyed dir only. 0.3.0 keyed the dir by the folder
name alone: projects/<folder name>/ is shared by every repo of that name, so it is never read here and never written — a
0.3.0 run that was in progress at the upgrade is not gated (the gate fails open, its rule for anything it cannot trust).
The check command is NEVER taken from routing.json (the model writes that file). It comes only from the human-authored
adapter `.claude/smartuse.local.md` (`check:`), is screened by the bash-guard rules, must be one of a few exact shapes
(`npm test`, `pytest`, `make test`, `cargo test`, `go test ./...`, `dotnet test`, …) or a `bash <script>` the human pinned by
hash in a ROOT-OWNED file (/etc/smartuse/trusted-checks.json, installed with sudo — `--trust` only prints the commands;
Linux/macOS only: Windows has no root-owned /etc/smartuse, so only the fixed shapes run there), contains no shell
metacharacters, and runs with shell=False. The runner is resolved with shutil.which first (on Windows npm / pnpm / yarn /
mvn / gradle are .cmd shims that CreateProcess alone does not find; which honours PATHEXT) and its output is decoded as
UTF-8 with replacement, never strictly in the console code page. A runner that is not installed blocks ONCE ("check
command not found: …") and is recorded in routing.json as `check_error` {check, exe, reason, at}: the next Stop allows
instead of blocking six times; the check runs again once `check:` changes or the runner appears on PATH. A file-guard hook
denies Claude's Write/Edit on the adapter and on the pin file. Check output is redacted (last 8 lines, secrets masked).
Windows: Git Bash converts POSIX paths in arguments and environment variables for a Windows program, never inside the event
JSON, so a "cwd" taken from it goes through native_path() ("/c/Users/x" -> "C:/Users/x"). stdin is read as bytes and decoded
as UTF-8 (Windows Python would decode a pipe in the ANSI code page and raise on the first non-ASCII byte, failing the gate
open). The block decision is JSON with ASCII escapes (json.dumps), so stdout needs no re-encoding.
0 model tokens. Any error -> allow the stop (a gate must never trap the session).
"""
import json, os, sys, subprocess, pathlib, datetime, re, shlex, shutil, time

HOME = pathlib.Path(os.environ.get("HOME") or os.path.expanduser("~"))   # HOME first: on Windows expanduser("~") reads USERPROFILE and ignores HOME (the tests and users who set HOME need it)

# Exact command shapes that may run. Extra args are allowed only for the runners marked True, and only if they look like
# plain paths/names (no flags, no URLs, no package specs).
FIXED = {("npm", "test"): False, ("pnpm", "test"): False, ("yarn", "test"): False, ("bun", "test"): False,
         ("pytest",): True, ("make", "test"): False, ("make", "check"): False, ("cargo", "test"): False,
         ("go", "test", "./..."): False, ("dotnet", "test"): False, ("mvn", "test"): False, ("gradle", "test"): False,
         ("true",): False, ("false",): False}
ARG_OK = re.compile(r"^[A-Za-z0-9_./:-]+$")
TRUSTED = pathlib.Path("/etc/smartuse/trusted-checks.json")   # human-pinned `bash <script>` checks, ROOT-OWNED: the agent runs as the user and cannot write it
POSIX_ONLY = "(Linux/macOS only: needs a root-owned /etc/smartuse; on Windows use one of the fixed shapes)"
META = re.compile(r"[;&|`$<>\\]|\$\(|\n")
SECRET = re.compile(r"(?i)(token|password|passwd|secret|api[_-]?key|authorization)[^\n]{0,80}")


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
    base = str(HOME / ".claude" / "smartuse" / "projects")
    full = keyed_full(str(pathlib.Path(project).resolve()), base, os.name == "nt")
    return fit_key(full, base, os.name == "nt")


def state_dir(project):
    """~/.claude/smartuse/projects/<project_key()>/ — under the user's home, never inside the repo (same rule as heartbeat.py
    and ledger.py). The only dir the gate reads routing.json from, whether or not it exists: there is no fallback to the 0.3.0
    folder-name dir (shared by every repo of that name). The gate never creates it."""
    return HOME / ".claude" / "smartuse" / "projects" / project_key(project)


def stdin_json():
    """The event JSON from stdin, read as bytes and decoded as UTF-8: Windows Python decodes a piped stdin in the ANSI code
    page, where one non-ASCII byte raises and the gate would fail open; a bad byte becomes U+FFFD instead."""
    raw = sys.stdin.buffer.read() if hasattr(sys.stdin, "buffer") else sys.stdin.read().encode("utf-8", "replace")
    return json.loads(raw.decode("utf-8", "replace"))


def utc_now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def adapter_check(project):
    """`check:` from the human-authored adapter only."""
    f = project / ".claude" / "smartuse.local.md"
    try:
        text = f.read_text(encoding="utf-8")
    except Exception:
        return ""
    m = re.search(r"^check:[ \t]*(.*?)[ \t\r]*$", text, re.M)   # [ \t] not \s: an empty value must not swallow the next line (as recall.py's adapter value pattern)
    return (m.group(1).strip().strip("'\"") if m else "")


def guard_rules():
    """Reuse bash-guard's RULES if the file sits beside this one."""
    try:
        src = (pathlib.Path(__file__).parent / "bash-guard.py").read_text(encoding="utf-8")
        ns = {}
        exec(compile(src.replace("\nmain()\n", "\n"), "bash-guard", "exec"), ns)
        return ns.get("RULES") or []
    except Exception:
        return []


def sha256_of(path):
    import hashlib
    return hashlib.sha256(path.read_bytes()).hexdigest()


def pins_are_trustworthy():
    """The pin file counts only if root owns it and its directory, and neither is writable by anyone else.
    The agent runs as the user: it cannot create, replace or edit such a file (sudo is denied to it), so a pin there is a human act."""
    if os.name == "nt":
        return False   # Windows reports st_uid 0 for every file, so ownership proves nothing: no `bash <script>` pins there, only the fixed shapes
    try:
        f = TRUSTED.stat(); d = TRUSTED.parent.stat()
    except Exception:
        return False
    return f.st_uid == 0 and d.st_uid == 0 and not (f.st_mode & 0o022) and not (d.st_mode & 0o022)


def trusted_match(check, project):
    """A `bash <relative script>` check runs only if a root-owned pin names exactly this command + the script's hash."""
    if not pins_are_trustworthy():
        return False
    try:
        t = json.loads(TRUSTED.read_text(encoding="utf-8")).get(str(project.resolve())) or {}
    except Exception:
        return False
    if t.get("check") != check:
        return False
    argv = shlex.split(check)
    if len(argv) != 2 or argv[0] not in ("bash", "sh") or argv[1].startswith(("-", "/", "~")) or ".." in argv[1]:
        return False
    script = project / argv[1]
    return script.is_file() and sha256_of(script) == t.get("sha256")


def safe_argv(check, project):
    """Return argv for a check that is allowed to run, else (None, reason)."""
    if META.search(check):
        return None, "shell metacharacters are not allowed in `check:`"
    for pat, why in guard_rules():
        if re.search(pat, check, re.I | re.S):
            return None, f"refused by bash-guard: {why}"
    try:
        argv = shlex.split(check)
    except ValueError as e:
        return None, f"cannot parse: {e}"
    if not argv:
        return None, "empty"
    if trusted_match(check, project):
        return argv, ""
    for shape, extras_ok in FIXED.items():
        if tuple(argv[:len(shape)]) == shape:
            rest = argv[len(shape):]
            if not rest:
                return argv, ""
            if extras_ok and all(ARG_OK.match(a) and not a.startswith("-") and "://" not in a and "@" not in a for a in rest):
                return argv, ""
            return None, f"extra arguments not allowed after `{' '.join(shape)}`"
    return None, ("not an allowed check. Allowed: " + ", ".join(" ".join(k) for k in FIXED if k[0] not in ("true", "false")) +
                  ", or a `bash <script-in-repo>` the human pinned with: bash <hook dir>/py.sh <hook dir>/until-done.py --trust \"bash path/to/check.sh\" (run from the repo) " + POSIX_ONLY)


def trust(check):
    """Human helper: prints the pin entry and the sudo command that installs it. Writes nothing itself.
    On Windows there is no root-owned /etc/smartuse, so it prints the one-line refusal and nothing else."""
    if os.name == "nt":
        print("`bash <script>` pins are not available here " + POSIX_ONLY); return
    project = pathlib.Path(os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()).resolve()
    argv = shlex.split(check)
    if len(argv) != 2 or argv[0] not in ("bash", "sh") or argv[1].startswith(("-", "/", "~")) or ".." in argv[1] or not (project / argv[1]).is_file():
        print("refused: the form is `bash <relative script inside the repo>`"); return
    entry = {str(project): {"check": check, "sha256": sha256_of(project / argv[1])}}
    try:
        existing = json.loads(TRUSTED.read_text(encoding="utf-8")) if TRUSTED.exists() else {}
    except Exception:
        existing = {}
    existing.update(entry)
    body = json.dumps(existing, indent=2)
    print("Run these yourself in your terminal (root-owned file = the human boundary; the agent cannot write it):\n")
    print("sudo mkdir -p /etc/smartuse && sudo chmod 755 /etc/smartuse && sudo tee /etc/smartuse/trusted-checks.json >/dev/null <<'JSON'\n" + body + "\nJSON\nsudo chmod 644 /etc/smartuse/trusted-checks.json")
    print("\nRe-run this after you change the script (the hash is pinned). " + POSIX_ONLY)


def redact(text):
    lines = [SECRET.sub(lambda m: m.group(1) + " [redacted]", l) for l in text.strip().splitlines()[-8:]]
    return "\n".join(l[:200] for l in lines)


def run_check(check, argv, project, prior):
    """Run an allowed check in the repo -> (reason to block or "", check_error to record or None).
    argv[0] goes through shutil.which (PATHEXT: npm -> npm.cmd on Windows, which CreateProcess alone does not find).
    A runner that is not installed is reported ONCE: `prior` is routing.json's check_error, and while it names this same
    check with the same (missing) resolution the check is skipped, so the next Stop allows instead of blocking six times."""
    exe = shutil.which(argv[0])
    if isinstance(prior, dict) and prior.get("check") == check and prior.get("exe") == exe:
        return "", None
    argv0, argv = argv[0], [exe or argv[0]] + argv[1:]
    try:
        # r105 f14: stdin on the null device (the hook's own pipe is not the check's) and CI=1 (a watch-mode runner such as `npm test` exits instead of waiting for 300 s); the rest of the environment is kept
        cp = subprocess.run(argv, shell=False, cwd=str(project), capture_output=True, encoding="utf-8", errors="replace", timeout=300,
                            stdin=subprocess.DEVNULL, env={**os.environ, "CI": "1"})
    except subprocess.TimeoutExpired:
        return f"check timed out: `{check}`", None
    except FileNotFoundError:
        reason = f"check command not found: {argv0} — install it or fix `check:` in .claude/smartuse.local.md"
        return reason, {"check": check, "exe": exe, "reason": reason, "at": utc_now()}
    except Exception as e:
        return f"check could not run: {type(e).__name__}", None
    if cp.returncode != 0:
        return f"check failed (exit {cp.returncode}): `{check}`\n" + redact(cp.stdout + "\n" + cp.stderr), None
    return "", None


LIVE = {"running", "pending", "started", "starting", "in_progress", "in-progress", "active", "queued"}   # a background task status that is not final


def live_background(data):
    """True when the Stop input lists a background task that is still running (an entry without a status counts as running:
    letting the turn end is this gate's fail-open side)."""
    v = data.get("background_tasks")
    return isinstance(v, list) and any(isinstance(x, dict) and str(x.get("status") or "running").lower() in LIVE for x in v)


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


def save_routing(rpath, r):
    """routing.json, atomically (tmp file + os.replace, as ledger.py's write_json; on Windows the replace is retried 5 times, 20 ms
    apart, while another hook has the file open). True when written; False after any error, the tmp file removed."""
    tmp = rpath.with_name(rpath.name + f".{os.getpid()}.tmp")
    try:
        tmp.write_text(json.dumps(r, indent=2), encoding="utf-8")
        for attempt in range(5):
            try:
                os.replace(tmp, rpath)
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


def allow():
    sys.exit(0)


def block(reason):
    print(json.dumps({"decision": "block", "reason": reason[:1800]}))
    sys.exit(0)


def main():
    if len(sys.argv) > 2 and sys.argv[1] == "--trust":
        trust(sys.argv[2]); return   # prints instructions only
    try:
        data = stdin_json()
    except Exception:
        allow()
    if not isinstance(data, dict):
        allow()
    project = pathlib.Path(os.environ.get("CLAUDE_PROJECT_DIR") or native_path(data.get("cwd")) or os.getcwd())
    rpath = state_dir(project) / "routing.json"
    if not rpath.exists():
        allow()
    try:
        r = json.loads(rpath.read_text(encoding="utf-8"))
    except Exception:
        allow()
    if not r.get("active") or not r.get("until_done"):
        allow()
    if r.get("needs_human"):
        allow()
    blocks = int(r.get("blocks") or 0)
    mb = r.get("max_blocks")
    if blocks >= (mb if type(mb) is int and mb >= 1 else 6):   # the loop's bound: anything that is not an int >= 1 (0, -1, 0.5, text, true) is the default 6
        allow()
    units = r.get("units")   # null, or an entry that is not an object, no longer crashes into the fail-open path past the owner's check
    left = [u for u in (units if isinstance(units, list) else []) if isinstance(u, dict) and (u.get("status") or "pending") in ("pending", "running", "fail")]
    if any(u.get("tier") == "command" and u.get("status") == "running" for u in left) and live_background(data):
        allow()                                   # a command is running in the background: its end notification wakes the session
    reasons = []
    if left:
        reasons.append("units not finished: " + ", ".join(f"#{u.get('id')} {str(u.get('title') or '')[:40]} [{u.get('status') or 'pending'}]" for u in left[:6]))
    check = adapter_check(project)  # never from routing.json
    check_error = None
    if check and not left:
        argv, why = safe_argv(check, project)
        if argv is None:
            reasons.append(f"check command refused ({why}); fix `check:` in .claude/smartuse.local.md")
        else:
            why, check_error = run_check(check, argv, project, r.get("check_error"))
            if why:
                reasons.append(why)
    if not reasons:
        allow()
    with RoutingLock(rpath):
        # Count the block on the file as it is NOW: a receipt (SubagentStop) or a skill's --unit may have written it while the
        # check ran, and writing back the copy read above would drop that. The run must still be the same one and still on.
        try:
            cur = json.loads(rpath.read_text(encoding="utf-8"))
        except Exception:
            allow()
        if (not isinstance(cur, dict) or not cur.get("active") or not cur.get("until_done") or cur.get("needs_human")
                or (cur.get("task"), cur.get("started_at")) != (r.get("task"), r.get("started_at"))):
            allow()
        cur["blocks"] = int(cur.get("blocks") or 0) + 1
        cur["last_block"] = utc_now()
        if check_error:
            cur["check_error"] = check_error
        if not save_routing(rpath, cur):
            allow()   # the block count could not be saved: blocking anyway would never reach max_blocks (a gate must never trap the session)
    block("run-plan --until-done: keep going. " + " · ".join(reasons) +
          "\nFinish the units in order (one escalation each), then make the check pass. If a unit truly needs the human, "
          "write the exact question into routing.json as \"needs_human\" and end with it as your first line.")


try:
    main()
except SystemExit:
    raise
except Exception:
    allow()
