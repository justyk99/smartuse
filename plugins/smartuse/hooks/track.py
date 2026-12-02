#!/usr/bin/env python3
"""track.py: automated progress tracking, phase P1 "capture" (docs/plans/auto-tracking.md, sections 3.1 and 3.7). UserPromptSubmit + Stop hook.

The problem is a class: the owner gives an idea in chat and it is lost, because the session both writes the record and reports on it. This hook is the
capture half, with no model in it. It stores what the owner typed, word for word, before any model sees it; later phases file it and check the filing.
In P1 it prints nothing to Claude's context and writes nothing inside the repo.
Off unless the repo's human-only adapter `.claude/smartuse.local.md` has a `track:` line (read the way recall.py reads `handoff:`: one line, the first
wins, values split on commas, the first one is the folder, empty means docs/track, off / no / false / disabled / none in any case means off). The value is checked as recall.py checks `handoff:`: a relative
folder inside the project, no `..` part, no drive letter, no leading separator, no network or device spelling, no stream, and no link anywhere on its path
(lstat on every part); anything else means off. Without the line nothing is read, made or written: no file, no folder, no output. A linked worktree with no `track:` line of its own falls back to the main
checkout's adapter (read only; .claude/*.local.md is gitignored, so a worktree never has one); its own line, even a bad one, wins.
UserPromptSubmit: append one row to inbox.jsonl in the state folder: {"id":"M-0001","at":ISO,"session_id","prompt_id","text":<the prompt, word for word>,
"state":"unfiled"|"ack"} (a text over 200,000 characters is cut and gets "cut":true). The state folder is ~/.claude/smartuse/projects/<key>/ (outside every
repo, so no .gitignore can fail). <key> is the MAIN checkout's, as ledger.py computes it for a project: a linked worktree's `.git` file is followed when
it leads back (the worktree's gitdir sits under <main>/.git/worktrees/ and names this .git file in its `gitdir` file), so worktrees share one inbox. Ids
are given under a lock (heartbeat.py's lock shape: fcntl.flock, or msvcrt.locking, both not blocking and tried for at most 2 s, then the event is not written: the next Stop
pass finds it; nothing is written when the key folder, the projects folder or ~/.claude/smartuse is a link) and never fall below the highest M- id in the inbox, nor in IDEAS.md / DECISIONS.md / TASKS.md under the track folder when it exists.
Not stored: injected text (recall.py's INJECTED list, plus a task notification, an agent message and a command echo), an empty prompt, and any event
with agent_id (a subagent's).
Auto-ack: a slash command, or exactly one word from the closed list g go ok yes continue (any case, trimmed), is stored with state ack. While a decision
line of <track>/DECISIONS.md has the state `asked` a short word may be the answer: it is stored unfiled (a slash command is still acked).
Stop: the second net. One pass over the session transcript adds any human message the inbox lacks: a typed prompt (a `user` record that is human by
recall.py's rules, not isMeta, its rowSource not hook / peer / task_notification, not a sidechain record) and a message typed mid-turn (Claude Code 2.1.334
writes no user record for it: a queue-operation enqueue holding the text, an attachment queued_command, and a queue-operation remove with reason
absorbed_mid_turn; the pass reads the enqueue / dequeue / remove records, and a mid-turn message takes the prompt id of the turn it came in). Entries are
matched against the inbox by (prompt_id, text) with whitespace collapsed and [image] left out, one inbox row per transcript message (two identical
messages are two rows). The pass resumes where it ended (track-pass.json: the offset and the last prompt id of the last 20 sessions); a session with no
bookkeeping yet is read from the last 256 KB only (a session switched on late is not poured into the inbox); a pass reads at least 32 lines and
stops at 2.4 s (the clock is looked at every 32 lines; the prompt id of a message typed mid-turn is that of the last kept human row, as the hook gets it); a half-written last line is left for the next pass. Stop never blocks and prints nothing.
`track.py --list` (what /smartuse:track prints): `track: N unfiled`, the unfiled rows word for word, id first (a second line of a message indented
two spaces), then `ack: N`; cut at 9,000 characters, with the count of the rows not shown.
The project dir is CLAUDE_PROJECT_DIR, else the event's cwd (native_path), else the process cwd (until-done.py's order).
Windows: Git Bash converts POSIX paths in arguments and environment variables for a Windows program, never inside the event JSON, so cwd and
transcript_path go through native_path(); stdin is read as bytes and decoded as UTF-8; stdout is written as UTF-8 bytes.
Python 3.9 stdlib only, no subprocess, no network, 0 model tokens. Any error, no stdin, or the 3 s budget spent: exit 0 and print nothing.
"""
import collections, datetime, json, os, pathlib, posixpath, re, stat, sys, time

HOME = pathlib.Path(os.environ.get("HOME") or os.path.expanduser("~"))   # HOME first: on Windows expanduser("~") reads USERPROFILE and ignores HOME (the tests and users who set HOME need it)
BUDGET_S = 3.0                 # the whole event; the hook's timeout is 5 s
SCAN_S = BUDGET_S - 0.6        # the transcript pass stops here (seconds after the event arrived), leaving time to write
CAP = 9000                     # characters printed by --list, at most
TEXT_CAP = 200000              # characters of one message kept
FIRST_TAIL = 262144            # a first pass over a session reads this much of the end of its transcript
MIN_LINES = 32                 # a pass reads at least this many lines, whatever the time: it always makes progress; the clock is looked at every 32 lines
KEEP_SESSIONS = 20             # sessions whose pass offset is kept
LOCK_WAIT_S = 2.0              # how long the lock is tried (every platform), then nothing is written: the next Stop pass adds the row
OFF_WORDS = frozenset(("off", "no", "false", "disabled", "none"))   # a `track:` value that means off, any case
DEFAULT_TRACK = "docs/track"
RECORD_FILES = ("IDEAS.md", "DECISIONS.md", "TASKS.md")
RECORD_READ = 1048576          # bytes read of one record file
HUMAN = {"human", "sdk"}       # the turnOrigin / origin.kind values of a prompt a person (or the SDK caller) sent; anything else was injected by the harness
INJECTED = ("<task-notification>", "<system-reminder>", "<local-command-", "<command-name>", "Stop hook feedback:",
            "Another Claude session sent a message:", "[Request interrupted",
            "Caveat: The messages below were generated by the user while running local commands",
            "<bash-input>", "<bash-stdout>", "<bash-stderr>", "<cross-session-message>", "<local-command-caveat>", "<local-command-stdout>", "<local-command-stderr>")   # text that is never a human prompt, whatever the record's fields say (recall.py's list, and the tool-output tags bash-guard.py's PAID_BLOCK cuts out of a human row)
SKIP_TAGS = ("<agent-message", "<command-message>")   # a subagent's hand-back (E1: it fires as a prompt) and the echo of a slash command; neither is something the owner typed
SKIP_ROWSOURCE = ("hook", "peer", "task_notification")   # a transcript row the harness wrote, whatever its text
ACK_WORDS = frozenset(("g", "go", "ok", "yes", "continue"))
SLASH = re.compile(r"/[A-Za-z][A-Za-z0-9_:.-]*(?:\s|$)")
ID_ROW = re.compile(rb'^\{"id":\s*"M-(\d{1,9})"', re.M)   # at most 9 digits: int() of a run of thousands raises (the 4,300-digit limit), and a longer id is no id of ours
M_ID = re.compile(r"\bM-(\d{1,9})\b")
ASKED = re.compile(r"^[ \t]*-[ \t]*D-[A-Za-z0-9.]+[ \t]*\|[ \t]*asked[ \t]*(?:\||$)", re.M)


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


def project_key(project):
    """The state-dir name of a project: its full resolved path with every character outside [A-Za-z0-9._-] replaced by "-"
    and a leading "-" dropped (/home/u/proj -> home-u-proj, C:/Users/u/proj -> C--Users-u-proj), the way Claude Code keys
    ~/.claude/projects/. Two repos that share a folder name get two state dirs. A path too long for a state folder to hold its files
    is shortened by fit_key() (0.7.1)."""
    full = re.sub(r"[^A-Za-z0-9._-]", "-", str(pathlib.Path(project).resolve())).lstrip("-") or "root"
    return fit_key(full, str(HOME / ".claude" / "smartuse" / "projects"), os.name == "nt")


def state_dir(project):
    """~/.claude/smartuse/projects/<project_key of the main checkout>/: under the user's home, never inside the repo (same rule as heartbeat.py,
    ledger.py and recall.py), and the main checkout's, so the worktrees of one repo share one inbox. Made (mkdir -p) only when this hook writes there."""
    return HOME / ".claude" / "smartuse" / "projects" / project_key(main_checkout(project))


def stdin_json():
    """The event JSON from stdin, read as bytes and decoded as UTF-8: Windows Python decodes a piped stdin in the ANSI code
    page, where one non-ASCII byte raises and the event would be lost; a bad byte becomes U+FFFD instead."""
    raw = sys.stdin.buffer.read() if hasattr(sys.stdin, "buffer") else sys.stdin.read().encode("utf-8", "replace")
    return json.loads(raw.decode("utf-8", "replace"))


def write_json(path, obj):
    """Atomic: tmp file + os.replace; on Windows the replace raises PermissionError while another hook has the file open: retry
    5 times, 20 ms apart; still failing -> drop the tmp file and give up (last writer wins). Never raises."""
    tmp = path.with_name(path.name + f".{os.getpid()}.tmp")
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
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


def read_dict(path):
    try:
        d = json.loads(path.read_text(encoding="utf-8"))
        return d if isinstance(d, dict) else None
    except Exception:
        return None


def now_iso():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


# ---------------------------------------------------------------- paths (copied from recall.py: no import between hooks)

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


# ---------------------------------------------------------------- the worktree key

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


# ---------------------------------------------------------------- the switch: the adapter's track: line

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
               or ".." in re.split(r"[/\\]+", s) or ":" in s or any(odd_part(p) for p in re.split(r"[/\\]+", s)))):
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


def switched_on(project):
    """-> (True, track folder Path or None) when the adapter has a `track:` line whose value is a plain folder inside the project, else (False, None).
    A linked worktree with no `track:` line of its own (no adapter, or none with the line) uses the main checkout's adapter and folder, read only."""
    v = adapter_track(project)
    if v is None:   # .claude/*.local.md is gitignored, so a worktree never has one; its own `track:` line, good or bad, wins over the main checkout's
        main = main_checkout(project)
        if main != pathlib.Path(project).resolve():
            project, v = main, adapter_track(main)
    if v is None or v is False:
        return False, None
    st, folder = track_folder(project, v)
    return (True, folder) if st == "ok" else (False, None)


def project_dir(data):
    return pathlib.Path(os.environ.get("CLAUDE_PROJECT_DIR") or native_path((data or {}).get("cwd")) or os.getcwd())


# ---------------------------------------------------------------- the record files (read only here)

def record_max_id(folder):
    """The highest M- number named in IDEAS.md, DECISIONS.md or TASKS.md under the track folder (0 when there are none, or no folder)."""
    best = 0
    if folder is None:
        return best
    for name in RECORD_FILES:
        for m in M_ID.finditer(read_small(folder / name, RECORD_READ)):
            best = max(best, int(m.group(1)))
    return best


def has_asked(folder):
    """True when a decision line of <track>/DECISIONS.md has the state `asked` (`- D-0412 | asked | ...`)."""
    return folder is not None and bool(ASKED.search(read_small(folder / "DECISIONS.md", RECORD_READ)))


# ---------------------------------------------------------------- what a message is

def decide(text, asked=False):
    """"skip" (not stored), "ack" (stored, needs no filing) or "unfiled". Injected text and an empty text are skipped. A slash command is acked. One word
    of the closed list (g go ok yes continue, any case, trimmed) is acked, unless a decision waits for the owner (`asked`): then it may be the answer."""
    t = text.strip() if isinstance(text, str) else ""
    if not t or t.startswith(INJECTED + SKIP_TAGS):
        return "skip"
    if SLASH.match(t):
        return "ack"
    if t.lower() in ACK_WORDS and not asked:
        return "ack"
    return "unfiled"


def norm(text):
    """The comparison form of a message: whitespace collapsed, a picture's [image] mark left out."""
    return " ".join(str(text).replace("[image]", " ").split())


# ---------------------------------------------------------------- the inbox: lock, ids, append

def lock(sdir):
    """Exclusive lock so two hooks firing at once give different ids. POSIX: fcntl.flock on inbox.lock (heartbeat.py's lock shape), not blocking, tried every
    5 ms. Windows (no fcntl): one byte of the file through msvcrt.locking, the same way. Both for at most LOCK_WAIT_S, then None: the caller writes nothing (never
    unlocked: a twin id is worse than a late row, the next Stop pass adds it). Released when the fd closes. Makes the state folder."""
    fd = None
    try:
        sdir.mkdir(parents=True, exist_ok=True)
        fd = os.open(str(sdir / "inbox.lock"), os.O_CREAT | os.O_RDWR, 0o600)
        try:
            import fcntl
            msvcrt = None
        except ImportError:
            fcntl = None
            import msvcrt
        end = time.monotonic() + LOCK_WAIT_S
        while True:
            try:
                if fcntl is not None:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                else:
                    os.lseek(fd, 0, 0)   # msvcrt.locking locks from the current position
                    msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
                return fd
            except OSError:
                if time.monotonic() >= end:
                    break
                time.sleep(0.005)
    except Exception:
        pass
    try:
        if fd is not None:
            os.close(fd)
    except Exception:
        pass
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


def inbox_max_id(path):
    """The highest M- number of the inbox: read from its end (64 KB, then four times as much until a row start is in it): a row is one line that starts
    {"id":"M-<n>", and a quote inside a text is escaped, so no text can fake one. 0 when there is no inbox."""
    try:
        fd = os.open(str(path), os.O_RDONLY | getattr(os, "O_BINARY", 0))   # os-level reads: on Windows io.open of a file just appended to took 13 ms, os.open 0.2 ms (measured)
    except OSError:
        return 0
    try:
        size = os.fstat(fd).st_size
        n = 65536
        while True:
            start = max(0, size - n)
            os.lseek(fd, start, 0)
            chunk, want = b"", size - start
            while len(chunk) < want:
                part = os.read(fd, want - len(chunk))
                if not part:
                    break
                chunk += part
            ids = [int(m.group(1)) for m in ID_ROW.finditer(chunk)]
            if ids or start == 0:
                return max(ids) if ids else 0
            n *= 4
    except (OSError, ValueError):
        return 0
    finally:
        os.close(fd)


def inbox_rows(path, limit=8 * 1024 * 1024):
    """The inbox rows (dicts), oldest first; a line that does not parse is left out; only the last `limit` bytes are read."""
    out = []
    try:
        size = os.path.getsize(path)
        with open(path, "rb") as fh:
            if size > limit:
                fh.seek(size - limit)
                fh.readline()
            for raw in fh:
                try:
                    r = json.loads(raw.decode("utf-8", "replace"))
                except Exception:
                    continue
                if isinstance(r, dict):
                    out.append(r)
    except (OSError, ValueError):
        pass
    return out


def append_bytes(path, data):
    """One O_APPEND write of `data` (binary: no newline translation on Windows)."""
    fd = os.open(str(path), os.O_WRONLY | os.O_APPEND | os.O_CREAT | getattr(os, "O_BINARY", 0), 0o600)
    try:
        view = memoryview(data)
        while len(view):
            view = view[os.write(fd, view):]
    finally:
        os.close(fd)


def state_linked(sdir):
    """True when the state folder, its parent (projects) or the one above (~/.claude/smartuse) is a link (a symlink, or a junction: path_kind decides by lstat; one
    that cannot be looked at counts as a link). A link there can lead the owner's messages anywhere, so nothing is written through it. A folder that does not exist yet is fine."""
    p = os.path.abspath(str(sdir))
    return any(path_kind(q) == "link" for q in (p, os.path.dirname(p), os.path.dirname(os.path.dirname(p))))


def capture(sdir, folder, entries, dedupe=False, cursor=None):
    """Store `entries` (dicts with session_id, prompt_id, text, and optionally at) as inbox rows under the lock; -> the rows written. Each text is decided
    by decide(): skipped, acked or unfiled (a decision that waits for the owner is read from `folder`, the track folder or None). With `dedupe` (the Stop
    pass) an entry the inbox already holds, by (prompt_id, text), is not written again: one inbox row covers one entry, so two identical messages stay two.
    `cursor` = (session key, {offset, pid, path}) is stored in track-pass.json in the same locked step. Ids: one more than the highest M- id of the inbox and of
    the record files. [] when the state folder, the projects folder or ~/.claude/smartuse is a link (nothing is written through a link), when the lock could not be
    had, or anything failed."""
    if state_linked(sdir):
        return []
    fd = lock(sdir)
    if fd is None:
        return []
    try:
        inbox = sdir / "inbox.jsonl"
        have, held, seen, added = collections.Counter(), collections.Counter(), collections.Counter(), collections.Counter()
        if dedupe:
            old = inbox_rows(inbox)
            have = collections.Counter((str(r.get("prompt_id") or ""), norm(r.get("text", ""))) for r in old)
            held = collections.Counter((str(r.get("session_id") or ""), norm(r.get("text", ""))) for r in old)   # per session and text, whatever the prompt id
        asked = has_asked(folder)
        nxt = max(inbox_max_id(inbox), record_max_id(folder)) + 1
        rows, lines = [], []
        for e in entries:
            text = e.get("text")
            st = decide(text, asked)
            if st == "skip":
                continue
            k = (str(e.get("prompt_id") or ""), norm(text[:TEXT_CAP]))   # the cut form: the inbox holds the cut text, so a longer prompt compares equal to its own row
            sk = (str(e.get("session_id") or ""), k[1])
            seen[sk] += 1
            if dedupe and k[0] == "":
                # no prompt id (a message typed mid-turn whose turn's user row the pass did not see: the enqueue record has none): the hook may have stored it
                # under the turn's prompt id. Skip it while the inbox holds, for this session and this exact text, at least as many rows as the pass has seen so far
                # (the rows it matched and the ones it added included); a second identical message the hook missed is still added.
                if held[sk] + added[sk] >= seen[sk]:
                    continue
            elif dedupe and have[k] > 0:
                have[k] -= 1
                continue
            added[sk] += 1
            row = {"id": "M-%04d" % nxt, "at": e.get("at") if isinstance(e.get("at"), str) and e.get("at") else now_iso(), "session_id": str(e.get("session_id") or ""),
                   "prompt_id": str(e.get("prompt_id") or ""), "text": text[:TEXT_CAP], "state": st}
            if len(text) > TEXT_CAP:
                row["cut"] = True
            nxt += 1
            rows.append(row)
            lines.append(json.dumps(row, ensure_ascii=False, separators=(",", ":")))
        if lines:
            append_bytes(inbox, ("\n".join(lines) + "\n").encode("utf-8", "replace"))
        if cursor is not None:
            sid, ent = cursor
            d = read_dict(sdir / "track-pass.json") or {}
            passes = d.get("passes") if isinstance(d.get("passes"), dict) else {}
            passes.pop(sid, None)
            passes[sid] = ent
            while len(passes) > KEEP_SESSIONS:
                passes.pop(next(iter(passes)))
            write_json(sdir / "track-pass.json", {"v": 1, "passes": passes})
        return rows
    except Exception:
        return []
    finally:
        unlock(fd)


# ---------------------------------------------------------------- the transcript pass (the second net)

def blocks(r):
    m = r.get("message")
    c = m.get("content") if isinstance(m, dict) else None
    return [b for b in c if isinstance(b, dict)] if isinstance(c, list) else []


def user_text(content):
    """The text of a user record: the string, or its text blocks (an image counts as "[image]": a picture alone is a prompt too)."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(b["text"] if b.get("type") == "text" and isinstance(b.get("text"), str) else "[image]"
                         for b in content if isinstance(b, dict) and b.get("type") in ("text", "image"))
    return ""


def is_human(r, text, kind, turn):
    """A genuine human prompt: a user record with real text that was not injected (wait-gate.py's rule, copied)."""
    if r.get("isMeta") or r.get("isCompactSummary") or r.get("isVisibleInTranscriptOnly") or r.get("promptSource") == "system":
        return False
    if (kind is not None and kind not in HUMAN) or (turn is not None and turn not in HUMAN):
        return False
    t = text.lstrip()
    return bool(t) and not t.startswith(INJECTED)


def stamp(r):
    t = r.get("timestamp")
    return t if isinstance(t, str) and t else None


def scan_transcript(path, offset, pid, deadline):
    """One forward pass over the transcript from byte `offset` (a line start) -> {"entries": [{prompt_id, text, at}, ...], "offset": where it ended (always a
    line start: a half-written last line is left), "pid": the prompt id of the last kept human row}. Human `user` records (see is_human; not isMeta, rowSource not
    hook / peer / task_notification, no tag of an injected text, no tool result, no sidechain record) and the messages typed mid-turn, which have no user
    record: a queue-operation `enqueue` is held in a queue, `dequeue` takes the oldest (it became a user record), and a `remove` with reason absorbed_mid_turn
    is the message (its own text when its enqueue is before `offset`); it takes `pid`, the prompt id of the turn it came in. Reads at least MIN_LINES lines,
    then stops when `deadline` (time.monotonic) has passed. Raises on an unreadable file."""
    entries, queue = [], []
    pos, i = offset, 0
    with open(path, "rb") as fh:
        if pos > os.fstat(fh.fileno()).st_size:
            pos, pid = 0, ""   # a transcript that shrank (rewritten): from its start
        fh.seek(pos)
        while True:
            if i >= MIN_LINES and not (i & 31) and time.monotonic() > deadline:
                break
            raw = fh.readline()
            i += 1
            if not raw or not raw.endswith(b"\n"):
                break
            pos += len(raw)
            is_q = b'"queue-operation"' in raw
            if not (is_q or b'"user"' in raw):
                continue
            if b'"isSidechain":true' in raw:
                continue
            if not is_q and b'"tool_result"' in raw:
                continue   # a tool result is never parsed, and gives no prompt id: only a kept human row does
            try:
                r = json.loads(raw.decode("utf-8", "replace"))
            except Exception:
                continue
            if not isinstance(r, dict) or r.get("isSidechain"):
                continue
            t = r.get("type")
            if t == "user":
                if any(b.get("type") == "tool_result" for b in blocks(r)) or r.get("rowSource") in SKIP_ROWSOURCE:
                    continue
                m = r.get("message")
                text = user_text(m.get("content") if isinstance(m, dict) else None)
                o = r.get("origin")
                kind, turn = (o.get("kind") if isinstance(o, dict) else None), r.get("turnOrigin")
                if is_human(r, text, kind, turn) and not text.lstrip().startswith(SKIP_TAGS):
                    p = r.get("promptId")
                    if isinstance(p, str) and p:
                        pid = p   # the prompt id is taken from a kept human row only: a peer, meta or hook row has its own, and a mid-turn message is not its turn's
                    entries.append({"prompt_id": pid, "text": text, "at": stamp(r)})
            elif t == "queue-operation":
                op, c = r.get("operation"), r.get("content")
                c = c if isinstance(c, str) else ""
                if op == "enqueue":
                    queue.append(c)
                elif op == "dequeue":
                    if queue:
                        queue.pop(0)
                elif op == "remove":
                    idx = next((k for k, q in enumerate(queue) if q == c), None)
                    if idx is None and c:
                        idx = next((k for k, q in enumerate(queue) if q.startswith(c)), None)
                    text = queue.pop(idx) if idx is not None else c
                    if r.get("reason") == "absorbed_mid_turn" and text.strip() and not text.lstrip().startswith(INJECTED + SKIP_TAGS):
                        entries.append({"prompt_id": pid, "text": text, "at": stamp(r)})
    return {"entries": entries, "offset": pos, "pid": pid}


def tail_offset(path):
    """Where a first pass starts: 0 for a transcript of at most FIRST_TAIL bytes, else the first line start in the last FIRST_TAIL bytes."""
    size = os.path.getsize(path)
    if size <= FIRST_TAIL:
        return 0
    with open(path, "rb") as fh:
        fh.seek(size - FIRST_TAIL)
        fh.readline()
        return fh.tell()


# ---------------------------------------------------------------- events

def handle_event(data):
    """One hook event. UserPromptSubmit stores the prompt; Stop runs the transcript pass. Prints nothing, never raises."""
    try:
        t0 = time.monotonic()
        if not isinstance(data, dict) or data.get("hook_event_name") not in ("UserPromptSubmit", "Stop") or data.get("agent_id"):
            return
        project = project_dir(data)
        on, folder = switched_on(project)
        if not on:
            return
        sid = str(data.get("session_id") or "")
        sdir = state_dir(project)
        if data.get("hook_event_name") == "UserPromptSubmit":
            # hooks.json runs this event "async": true (plan section 5a, E3: live it waited 357 to 640 ms, over the 0.5 s limit), so the per-prompt line P2 adds will arrive a turn late
            text = data.get("prompt")
            if isinstance(text, str):
                capture(sdir, folder, [{"session_id": sid, "prompt_id": data.get("prompt_id"), "text": text}])
            return
        tp = native_path(data.get("transcript_path") or "")
        if not isinstance(tp, str) or not tp or not os.path.isfile(tp):
            return
        key = sid or os.path.basename(tp)
        passes = (read_dict(sdir / "track-pass.json") or {}).get("passes")
        cur = passes.get(key) if isinstance(passes, dict) else None
        known = isinstance(cur, dict) and cur.get("path") == tp and isinstance(cur.get("offset"), int) and not isinstance(cur.get("offset"), bool)
        offset, pid = (cur["offset"], str(cur.get("pid") or "")) if known else (tail_offset(tp), "")
        res = scan_transcript(tp, offset, pid, t0 + SCAN_S)
        if not res["entries"] and not (known and res["offset"] != offset):
            return   # nothing to add, and no bookkeeping to move: nothing is written
        entries = [dict(e, session_id=sid) for e in res["entries"]]
        capture(sdir, folder, entries, dedupe=True, cursor=(key, {"offset": res["offset"], "pid": res["pid"], "path": tp}))
    except Exception:
        pass


# ---------------------------------------------------------------- --list

def list_text(project):
    """What `--list` prints for `project`: `track: N unfiled`, the unfiled rows word for word (id first; a later line of a message indented two spaces),
    `ack: N`; at most CAP characters, the first row cut with an ellipsis when it alone is too long, the count of the rows left out said."""
    on, folder = switched_on(project)
    if not on:
        return "track: off (no track: line in .claude/smartuse.local.md, or its value is not a plain folder inside the project)"
    rows = inbox_rows(state_dir(project) / "inbox.jsonl")
    unfiled = [r for r in rows if r.get("state") == "unfiled"]
    head, tail = "track: %d unfiled" % len(unfiled), "ack: %d" % sum(1 for r in rows if r.get("state") == "ack")
    more = "… %d more unfiled not shown (cut at 9,000 characters)"
    room = CAP - len(head) - len(tail) - len(more % 99999) - 3
    body, used, shown = [], 0, 0
    for r in unfiled:
        lines = str(r.get("text", "")).split("\n")
        txt = "\n  ".join(["%s %s" % (r.get("id", "M-????"), lines[0])] + lines[1:])
        if used + len(txt) + 1 <= room:
            body.append(txt)
            used += len(txt) + 1
            shown += 1
        else:
            if shown == 0:
                body.append(txt[:max(0, room - 2)] + "…")
                shown = 1
            break
    out = [head] + body + ([more % (len(unfiled) - shown)] if len(unfiled) > shown else []) + [tail]
    return "\n".join(out)


def emit(text):
    try:
        try:
            sys.stdout.buffer.write(text.encode("utf-8", "replace"))
            sys.stdout.buffer.flush()
        except AttributeError:
            sys.stdout.write(text)
            sys.stdout.flush()
    except Exception:
        pass


def main():
    argv = sys.argv[1:]
    if argv:
        if argv == ["--list"]:
            emit(list_text(project_dir(None)) + "\n")
        return
    try:
        if sys.stdin is None or sys.stdin.isatty():
            return
    except Exception:
        pass
    try:
        data = stdin_json()
    except Exception:
        return
    handle_event(data)


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception:
        pass
