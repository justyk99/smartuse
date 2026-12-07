#!/usr/bin/env python3
"""file-guard.py — PreToolUse guard for Write / Edit / MultiEdit / NotebookEdit: these files are human-only.
`.claude/smartuse.local.md` (the adapter: it names the check command the until-done gate will run) and
`/etc/smartuse/trusted-checks.json` (the human's hash pins, root-owned: until-done.py TRUSTED), plus `~/.claude/smartuse/interpreter`
(the launcher's remembered Python name). The model may read them, never write them.
0.7.0 F9: also the paid counter `~/.claude/smartuse/projects/<key>/paid-runs.json`, its lock `paid-runs.lock` and its claim markers
`paid.<tool_use_id>.done` (they say how many paid runs are left), and the session transcripts `~/.claude/projects/**/*.jsonl`, subagent
transcripts included (a later feature, F5, reads the owner's typed "go" and "test ok" lines there; the paid check does not read them yet,
so the protection is ahead of the reader). A memory `.md` is not matched. 1.0.7 (audit finding 12): every file below `~/.claude/smartuse/` is closed too
(the hooks' own records: routing.json, receipts.jsonl, the inbox files, ledger.jsonl, track.json, status*.json, wait.json, the pending claims, runs/, statusline.sh):
the hooks and the skills' own command (ledger.py --put) write them, a tool never does; STATE_TREE below, with a reason that names that route.
The path is normalised before the match (backslashes, `x/..`, case): APFS and NTFS are case-insensitive, so
`.claude/SmartUse.Local.MD` is the adapter too. stdin is read as bytes and decoded as UTF-8 here: on Windows a piped stdin
is decoded in the ANSI code page, where a non-ASCII path makes json.load raise — and a guard that raises fails OPEN.
Windows drops trailing dots and spaces and reads `x::$DATA` as `x`, so the path is matched twice: as written, and with every part
cut back that way (`.claude./smartuse /interpreter::$DATA` is the launcher file). Either form matching denies: on POSIX a folder
named `.. ` is a name, not `..`. A path that names smartuse and has a part of only dots and spaces (other than `.` and `..`)
is denied outright: an OS may read such a part as a name, `.` or `..` (fail closed). The path the OS resolves (`os.path.realpath`:
links, junctions, Windows short 8.3 names like `CLAUDE~1` of what exists) is matched last, when the text forms miss, in a worker
thread for at most 3 s: a network share that does not answer must not hold the hook. A path that cannot be resolved (it took
longer, or resolving failed) cannot be checked, so it is denied with its own reason (fail closed).
F5b: an edit of a Claude Code settings file that would change this plugin's options, its on/off entry or disableAllHooks is denied
(switch_change below); the guards' level and rule switches are the owner's, set in /plugin configure or /config.
F7: a write to `~/.claude/smartuse/doctor-canary` (the path ends in `/.claude/smartuse/doctor-canary`, nothing else) is denied first, with a
reason that says the guard is live and the level: /smartuse:doctor has Claude try it to prove this hook answers.
"""
import json, os, re, sys, threading, time
HUMAN_ONLY = re.compile(r"(smartuse\.local\.md|smartuse/trusted-checks\.json|/etc/smartuse(/|$)|\.claude/smartuse/interpreter[. ]*(:.*)?$"
                        r"|\.claude/smartuse/projects/[^/]+/(paid-runs\.(json|lock)|paid\.[^/]+\.done)[. ]*(:.*)?$"   # 0.7.0 F9: the paid counter, its lock and claim markers
                        r"|\.claude/projects/.+\.jsonl[. ]*(:.*)?$)", re.I)   # 0.7.0 F9: a session transcript (a subagent's too); a memory .md beside it is not matched

def win_part(p):   # one path part as Windows reads it
    return p.split(":")[0].rstrip(". ") or p

def odd_part(p):   # only dots and spaces before any :stream, and not exactly "", "." or ".."
    return p not in ("", ".", "..") and p.split(":")[0].strip(". ") == ""

# 1.0.7 (audit finding 12): the whole state tree, ~/.claude/smartuse/<anything>: the hooks' own records (routing.json, receipts.jsonl, the inbox files, ledger.jsonl, track.json,
# status*.json, wait.json, the pending claims, runs/, statusline.sh, the paid counters). They are written by the hooks and by the skills' own command (ledger.py --put), never by
# a tool. The doctor's canary (F7) is answered before this. `/etc/smartuse` and the adapter are the patterns above.
STATE_TREE = re.compile(r"(?:^|/)\.claude/smartuse/[^/]", re.I)
STATE_WHY = ("file-guard: this is one of the hooks' own records (the state folder ~/.claude/smartuse: routing, receipts, inbox, status, ledger, paid-run counters). "
             "A tool never writes it: the skills' own command does (ledger.py --put routing.json / pending.json, --unit, --run), or the user types ! <command>.")

def _norm_for_match(f):   # normpath/normcase give backslashes on Windows
    return os.path.normcase(os.path.normpath(f)).replace("\\", "/")

def in_state(f):
    return STATE_TREE.search(_norm_for_match(f))

def old_human_only(f):   # the files named before 1.0.7 (adapter, pins, launcher file, paid counter, transcripts): their own reason is kept
    return HUMAN_ONLY.search(_norm_for_match(f))

def state_only(f):   # in the state tree, and not one of those: the 1.0.7 reason (the hooks' own records)
    return in_state(f) and not old_human_only(f)

def human_only(f):
    return old_human_only(f) or in_state(f)

def resolved(path, wait=3.0):   # os.path.realpath in a worker thread: "" when it fails, None when it took longer than `wait` s
    out = []
    def work():
        try:
            out.append(os.path.realpath(path))
        except Exception:
            out.append("")
    t = threading.Thread(target=work, daemon=True)
    t.start(); t.join(wait)
    return out[0] if out else None

# --- 0.6.1 F5b: the guards' switch is the owner's. A Claude Code settings file (settings.json / settings.local.json in a .claude folder, or in
# the folder CLAUDE_CONFIG_DIR names) may not be edited so that one of three values changes: this plugin's pluginConfigs entry (its
# options), its enabledPlugins entry, or disableAllHooks (key names: code.claude.com/docs/en/settings-reference). The plugin is the plugin
# id's name part, `smartuse@<marketplace>`, whatever the marketplace is called. Also compared: every `env` entry whose name starts with
# CLAUDE_PLUGIN_OPTION_ (any case), and (0.7.8 F3) every `env` entry the hooks' start reads (START_ENV, START_PREFIXES below; any case). Other edits of the file pass.
SETTINGS_FILE = re.compile(r"(^|/)\.claude/settings(\.local)?\.json$", re.I)
SETTINGS_NAME = re.compile(r"^settings(\.local)?\.json$", re.I)
# 0.7.8 F3: the `env` block is copied into the session's environment, and the start of every hook reads some of it before any hook code runs:
# bash's own start-up (BASH_ENV, ENV, SHELLOPTS, BASHOPTS, exported functions BASH_FUNC_*), PATH (which bash and which python: py.sh), HOME and the
# variables Windows builds it from (py.sh and six hooks; Python's expanduser reads USERPROFILE, then HOMEDRIVE + HOMEPATH), CLAUDE_CONFIG_DIR (is_settings_file),
# CLAUDE_CODE_GIT_BASH_PATH (the bash that runs hook commands on Windows) and the system loader's own. A list is a list: a name not on it passes.
# 0.7.8 R3 fix: CLAUDE_CODE_SHELL_PREFIX wraps every shell-form hook command (env-vars.md: "Command prefix that wraps shell commands Claude Code spawns: Bash
# tool calls, hook commands, ..."), so `true` there turns every guard off; CLAUDE_CODE_SAFE_MODE ("... plugins, hooks, MCP servers ... do not load"); where
# plugins load from: CLAUDE_CODE_PLUGIN_CACHE_DIR ("Override the plugins root directory"), CLAUDE_CODE_PLUGIN_DIRS ("Plugin directories to load for the
# session"), CLAUDE_CODE_PLUGIN_SEED_DIR ("uses pre-cached plugins without re-cloning"); CLAUDE_CODE_PROCESS_WRAPPER ("Launch the processes Claude Code starts ...
# through a corporate launcher": the docs do not say whether hooks are among them, so it is listed to be safe); GCONV_PATH (glibc loads its iconv modules from it).
# The loader is named by prefix (LD_*, DYLD_*): the start of the upper-cased name, so OLD_PATH and BUILD_DIR pass. PYTHON* is not listed (PYTHONPATH is a pin).
# 0.7.8 R3 fix 2: CLAUDE_CODE_SHELL (env-vars.md: the shell for Bash tool commands; whether hooks use it is unverified) and SHELL are listed to be safe: a wrong shell could run the guards differently.
# 0.7.9 R1: __BASH_FUNC is another spelling of an exported function (reported for Apple's bash 3.2), named by prefix like BASH_FUNC_.
START_ENV = ("BASH_ENV", "ENV", "SHELLOPTS", "BASHOPTS", "PATH", "HOME", "USERPROFILE", "HOMEDRIVE", "HOMEPATH", "CLAUDE_CONFIG_DIR",
             "CLAUDE_CODE_GIT_BASH_PATH", "LD_PRELOAD", "LD_LIBRARY_PATH", "DYLD_INSERT_LIBRARIES", "DYLD_LIBRARY_PATH",
             "CLAUDE_CODE_SHELL_PREFIX", "CLAUDE_CODE_SAFE_MODE", "CLAUDE_CODE_PLUGIN_CACHE_DIR", "CLAUDE_CODE_PLUGIN_DIRS", "CLAUDE_CODE_PLUGIN_SEED_DIR",
             "CLAUDE_CODE_PROCESS_WRAPPER", "GCONV_PATH", "CLAUDE_CODE_SHELL", "SHELL")
START_PREFIX = "BASH_FUNC_"
START_PREFIXES = (START_PREFIX, "__BASH_FUNC", "LD_", "DYLD_")
_Q = "[\"“”]"   # a double quote, or the typographic one that Claude Code's Edit folds to a plain one
# those names as quoted JSON keys only (a hook command that holds the word PATH is not caught); the block's own key `env` (exactly lower case) is not the variable ENV
_START_KEY = _Q + "(?:(?-i:(?!env" + _Q + "))ENV|" + "|".join(n for n in START_ENV if n != "ENV") + "|(?:" + "|".join(START_PREFIXES) + ")[^\"“”]*)" + _Q + r"\s*:"
SWITCH_NAMES = re.compile(r"pluginConfigs|enabledPlugins|disableAllHooks|CLAUDE_PLUGIN_OPTION_|\\u|" + _START_KEY, re.I)   # \u: a JSON escape can spell a key without the word
OPTION_ENV = "CLAUDE_PLUGIN_OPTION_"   # the `env` block of a settings file sets the variables the guards read as the plugin's options: every such entry is compared too
MAX_SETTINGS = 1 << 20
SWITCH_WHY = ("file-guard: this edit would change smartuse's switches or the environment its hooks start in (an env entry such as PATH, HOME or BASH_ENV). "
              "That is the owner's action: /plugin configure or /config.")

def norm(f):
    return os.path.normcase(os.path.normpath(f)).replace("\\", "/")

def is_settings_file(f):   # one reading of the path
    n = norm(f)
    if SETTINGS_FILE.search(n):
        return True
    d = os.environ.get("CLAUDE_CONFIG_DIR")
    if d:
        head, _, name = norm(os.path.abspath(f)).rpartition("/")
        if SETTINGS_NAME.match(name):
            try:
                fold = (lambda s: s.lower()) if os.name == "nt" or sys.platform == "darwin" else (lambda s: s)   # Windows and macOS: another case is the same folder
                if fold(head) in (fold(norm(os.path.abspath(d)).rstrip("/")), fold(norm(os.path.realpath(d)).rstrip("/"))):
                    return True
                return same_dir(os.path.dirname(os.path.abspath(f)), d)   # the same folder under another name (a link, a short name)
            except Exception:
                return True   # the folder cannot be compared: a file of that name is treated as the settings file (fail closed)
    return False

def same_dir(a, b, wait=1.0):   # os.path.samefile in a worker thread: False when either folder is missing, the call fails or takes longer than `wait` s
    out = []
    def work():
        try:
            out.append(os.path.isdir(a) and os.path.isdir(b) and os.path.samefile(a, b))
        except Exception:
            out.append(False)
    t = threading.Thread(target=work, daemon=True)
    t.start(); t.join(wait)
    return bool(out and out[0])

def switch_values(text):   # the three values and the kept env entries as one comparable string; None when the text does not parse (or is over 1 MB)
    if len(text) > MAX_SETTINGS:
        return None
    try:
        o = json.loads(text.lstrip("﻿") if text.strip() else "{}")
    except Exception:
        return None
    if not isinstance(o, dict):
        return None
    def pick(v):
        if isinstance(v, dict):
            return {k: x for k, x in v.items() if str(k).split("@")[0].strip().lower() == "smartuse"} or None
        return v
    def kept(k):   # an env name the guards read as an option (any case), or the hooks' start reads (0.7.8 F3)
        u = str(k).upper()
        return u.startswith(OPTION_ENV) or u in START_ENV or u.startswith(START_PREFIXES)
    env = o.get("env")
    opts = {k: x for k, x in env.items() if kept(k)} if isinstance(env, dict) else None
    return json.dumps([pick(o.get("pluginConfigs")), pick(o.get("enabledPlugins")), o.get("disableAllHooks") or None, opts or None], sort_keys=True, default=str)

EMPTY = switch_values("{}")

def read_settings(paths):   # the file as it is now: "" when it does not exist, None when it cannot be read or is over 1 MB
    for p in paths:
        try:
            with open(p, "rb") as fh:
                b = fh.read(MAX_SETTINGS + 1)
        except FileNotFoundError:
            continue
        except Exception:
            return None
        return b.decode("utf-8", "replace") if len(b) <= MAX_SETTINGS else None
    return ""

MAX_RESULTS = 32   # more plausible results than this (a MultiEdit of several folded matches): none is judged, the result counts as unknown
# 0.7.8 R3 r3: MAX_RESULTS caps how many results there are, not the work: a MultiEdit of many folded matches over a 1 MB file builds edits x texts x styles
# texts of 1 MB each. The hook's timeout is 10 s, and a hook that times out does not block (fail open), so edited() works inside a budget: WORK_SECONDS of
# time (like resolved(): it gives up, and the call is not checked) and MAX_WORK characters of texts built by the loose readings; when either is used up the
# result is unknown (None), which denies when the file holds a switch or a listed name. More than MAX_LOOSE_EDITS edits: a loose match is unknown at once.
# A verbatim match is neither counted nor capped (only the clock applies to it), so an ordinary MultiEdit is judged as before.
# 0.7.8 R3 r4: a give-up (the budget used up, too many loose edits, too many results) is not "no reading matches": Claude Code may well apply such a call,
# and the call's strings alone cannot show it forms no listed name (a key split across two edits). edited() returns GAVE_UP for it, and switch_change()
# denies: a settings file edited that way is the owner's.
GAVE_UP = ("gave up",)   # a sentinel: never a list of texts, never None
WORK_SECONDS = 2.0
MAX_WORK = 64 << 20
MAX_LOOSE_EDITS = 64

class Budget:
    def __init__(self):
        self.end = time.monotonic() + WORK_SECONDS
        self.left = MAX_WORK
    def spend(self, n=0):   # take n characters of work; False when the time or the characters are used up
        self.left -= n
        return self.left >= 0 and time.monotonic() < self.end

def edited(tool, ti, before):   # the texts the tool call may leave in the file (a list: one, unless a match needed a fold or a line-end change); None when that cannot be known
    if tool == "Write":
        c = ti.get("content")
        return [c] if isinstance(c, str) else None
    edits = [ti] if tool == "Edit" else ti.get("edits") if tool == "MultiEdit" else None
    if before is None or not isinstance(edits, list):
        return None
    texts = [before]
    budget, loose = Budget(), len(edits) <= MAX_LOOSE_EDITS
    for e in edits:
        o, n = (e.get("old_string"), e.get("new_string")) if isinstance(e, dict) else (None, None)
        if not isinstance(o, str) or not isinstance(n, str):
            return None
        nxt = []
        for text in texts:
            if not budget.spend():
                return GAVE_UP   # out of time: the result cannot be known in time
            if o == "":
                if text.strip():
                    return None
                outs = [n]
            else:
                outs = replaced(text, o, n, bool(e.get("replace_all")), budget, loose)
                if outs is GAVE_UP:
                    return GAVE_UP
                if outs is None:
                    return None   # no reading of old_string matches: Claude Code's Edit may still match it its own way, so no result is predicted
            nxt += [t for t in outs if t not in nxt]
        if len(nxt) > MAX_RESULTS:
            return GAVE_UP
        texts = nxt
    return texts

_FOLD = str.maketrans("“”‘’", "\"\"''")   # typographic quotes to plain ones, one character to one character: every position keeps

def fold(s):
    return s.translate(_FOLD)

def occurrences(hay, needle, every):   # the offsets of the non-overlapping occurrences; [] when there are several and `every` is not set
    if not every and hay.count(needle) != 1:
        return []
    at, i = [], hay.find(needle)
    while i >= 0:
        at.append(i)
        i = hay.find(needle, i + len(needle))
    return at

def line_ends(s, real):   # s with the line ends of `real` (the text a match covered in the file)
    if "\r\n" in real:
        return s.replace("\r\n", "\n").replace("\n", "\r\n")
    return s.replace("\r\n", "\n") if "\n" in real else s

def curly(s, real):   # s with its plain quotes written the typographic way `real` uses them: double ones if real holds “ or ”, single ones if it holds ‘ or ’ (opening after a start, a space or a bracket, else closing)
    dq, sq = "“" in real or "”" in real, "‘" in real or "’" in real
    if not ((dq and '"' in s) or (sq and "'" in s)):
        return s
    out = []
    for i, c in enumerate(s):
        if (c == '"' and dq) or (c == "'" and sq):
            opening = i == 0 or s[i - 1] in " \t\r\n([{<"
            out.append(("“" if opening else "”") if c == '"' else ("‘" if opening else "’"))
        else:
            out.append(c)
    return "".join(out)

# the ways Claude Code's Edit may write new_string over a match it found only after a fold or a line-end change (0.7.8 R3 fix 2): as given; its quotes
# plain (the reverse of a typographic new_string); its line ends as the matched text's; its quotes typographic like the matched text's; both of those
STYLES = (lambda n, real: n, lambda n, real: fold(n), line_ends, curly, lambda n, real: curly(line_ends(n, real), real))

def replaced(text, o, n, every, budget=None, loose=True):   # the texts this edit may leave: one when o is in text verbatim; else every plausible one; None when no reading of o matches (exactly once, unless every), the budget is gone, or the readings are not allowed (loose False)
    if o in text:
        return [text.replace(o, n) if every else text.replace(o, n, 1)]
    budget = budget or Budget()
    if not loose or not budget.spend(len(text)):   # too many edits for a loose match (MAX_LOOSE_EDITS), or no work left: a give-up; fold(text) below is one build of the text
        return GAVE_UP
    # 0.7.8 R3 fix: Claude Code's Edit may match an old_string that is not in the file verbatim: typographic quotes folded to plain ones, and an old_string
    # whose line ends are LF over a CRLF file (or CRLF over an LF one). The same readings are tried; one that matches is spliced into the ORIGINAL text.
    # 0.7.8 R3 fix 2: what Edit then writes is not known: new_string may keep the file's quote style and line ends, and replace_all may replace only the
    # copies that are verbatim the first match's text. So every plausible result is returned (STYLES, for all the matches or only those copies; a style
    # taken from the first match or from each match), and the caller judges all of them.
    readings = [o]
    if "\n" in o and "\r\n" in text:
        readings.append(o.replace("\r\n", "\n").replace("\n", "\r\n"))
    if "\r\n" in o:
        readings.append(o.replace("\r\n", "\n"))
    ft = fold(text)
    outs, seen = [], set()
    for ro in readings:
        for hay, needle in ((text, ro), (ft, fold(ro))):
            at = occurrences(hay, needle, every)
            if not at:
                continue
            ln = len(ro)
            reals = [text[i:i + ln] for i in at]   # what each match covers in the file
            first = reals[0]
            same = reals.count(first) == len(reals)
            groups = [range(len(at))] if same else [range(len(at)), [k for k, r in enumerate(reals) if r == first]]   # all the matches, or only the copies that are verbatim the first's text
            for g, ks in enumerate(groups):
                for style in STYLES:
                    repls = [style(n, first)]   # one text for every copy (the first match's style) ...
                    if not same and g == 0:
                        cache = {}
                        repls.append([cache[r] if r in cache else cache.setdefault(r, style(n, r)) for r in reals])   # ... or each copy's own
                    for repl in repls:
                        if isinstance(repl, list) and len(set(repl)) == 1:
                            repl = repl[0]
                        key = (g, repl if isinstance(repl, str) else tuple(repl))
                        if key in seen:
                            continue
                        seen.add(key)
                        parts, pos = [], 0
                        for k in ks:
                            parts += [text[pos:at[k]], repl if isinstance(repl, str) else repl[k]]
                            pos = at[k] + ln
                        parts.append(text[pos:])
                        t = "".join(parts)
                        if not budget.spend(len(t)):
                            return GAVE_UP
                        if t not in outs:
                            outs.append(t)
                        if len(outs) > MAX_RESULTS:
                            return GAVE_UP
    return outs or None

# a name that an edit of unknown result could form across its boundary (a key renamed, a prefix or suffix cut off): any listed or switch name in the file text
FILE_NAMES = tuple(n.upper() for n in START_ENV + START_PREFIXES) + ("PLUGINCONFIGS", "ENABLEDPLUGINS", "DISABLEALLHOOKS", OPTION_ENV)

def holds_name(text):   # typographic quotes folded; the env block's own key `"env"` is not a name
    u = fold(text).replace('"env"', '""').upper()
    return any(n in u for n in FILE_NAMES)

def switch_change(tool, ti, paths):   # True: the call would change one of the three values (or cannot be shown not to)
    before = read_settings(paths)
    afters = edited(tool, ti, before)
    if afters is GAVE_UP:   # 0.7.8 R3 r4: the result could not be worked out in budget, and Claude Code may still apply the call: denied
        return True
    bv = switch_values(before) if before is not None else None
    if afters is not None:   # 0.7.8 R3 fix 2: one result, or every plausible one (a fold or a line-end change): any that changes the switches denies
        return any(result_changes(a, bv) for a in afters)
    # the result is unknown
    if bv is not None and bv != EMPTY:   # the file holds a switch value and the call cannot be shown to keep it
        return True
    parts = [ti.get("content")] if tool == "Write" else [x for e in (ti.get("edits") or [ti]) if isinstance(e, dict) for x in (e.get("old_string"), e.get("new_string"))]
    if SWITCH_NAMES.search("\n".join(p for p in parts if isinstance(p, str))):   # a file that holds none: decided by what the call names ...
        return True
    return isinstance(before, str) and holds_name(before)   # ... and by what the file holds: a name in it may be formed across the edit (0.7.8 R3 fix)

def result_changes(after, bv):   # True: this one result changes the switches (bv: the switch values of the file as it was, None when unknown)
    av = switch_values(after)
    if av is not None:
        return av != (EMPTY if bv is None else bv)   # the file as it was is unknown (unreadable or over 1 MB): anything the result holds is a change
    if bv is not None and bv != EMPTY:   # an unparsable result over a file that holds the switches: they would be lost
        return True
    return bool(SWITCH_NAMES.search(after))   # unparsable (or over 1 MB): denied when it names a switch

CANARY_TAIL = "/.claude/smartuse/doctor-canary"   # F7: the doctor's canary file (~/.claude/smartuse/doctor-canary): a write to it is denied with a reason that says the guard is live

def strict_level():   # Strict guards (plugin option): anything but empty / off / false / no / 0 counts as on, so a text that cannot be read is strict
    return str(os.environ.get("CLAUDE_PLUGIN_OPTION_STRICT") or "").strip().lower() not in ("", "off", "false", "no", "0")

def main():   # 0.6.1 F6: under strict an unexpected error denies; in light it is raised as before (a traceback on stderr, nothing on stdout)
    try:
        run()
    except Exception:
        if not strict_level():
            raise
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
              "permissionDecisionReason": "file-guard: internal error; strict guards fail closed. Retry, or ask the user."}}))

def run():
    try:
        data = json.loads(sys.stdin.buffer.read().decode("utf-8", "replace"))
    except Exception:
        data = None
    if not isinstance(data, dict):   # 1.0.4 (audit finding 18): an event that cannot be read (invalid JSON, a UTF-8 BOM before it, not an object): Strict denies, light lets it through as before
        if strict_level():
            print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                  "permissionDecisionReason": "file-guard: the event could not be read (not JSON, or a BOM before it); strict guards fail closed. Retry, or ask the user."}}))
        return
    if data.get("tool_name") not in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        return
    ti = data.get("tool_input") or {}
    path = ti.get("file_path") or ti.get("notebook_path") or ""
    path = path.replace("\\", "/")
    if norm(path).endswith(CANARY_TAIL):   # F7: /smartuse:doctor writes here to see that this guard answers; one fixed name, so nothing else is caught
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
              "permissionDecisionReason": "file-guard: doctor canary — the guard is live · level: " + ("strict" if strict_level() else "light")}}))
        return
    deny = human_only(path) or human_only("/".join(win_part(p) for p in path.split("/"))) \
        or (re.search("smartuse", path, re.I) and any(odd_part(p) for p in path.split("/")))   # as written, as Windows reads it, odd parts
    why = ("file-guard: this file is human-only (it decides what the until-done gate may execute, which Python runs the hooks, how many paid runs "
           "are left, or is a session transcript). Ask the user to edit it.")
    winp = "/".join(win_part(p) for p in path.split("/"))
    if deny and (state_only(path) or state_only(winp)) and not (old_human_only(path) or old_human_only(winp)):   # 1.0.7: a record of the hooks: say which way is the safe one (the paid counter keeps its own reason)
        why = STATE_WHY
    stuck = False
    r = None
    if not deny and path:   # then as the OS resolves it (links, junctions, 8.3 names of what exists), for at most 3 s
        r = resolved(path)
        stuck = r is None
        if r:
            deny = human_only(r)
            if deny and state_only(r):
                why = STATE_WHY
        else:   # timed out or failed: the target cannot be checked, so it is not written (fail closed)
            deny, why = True, "file-guard: this path could not be resolved within 3 s, so it cannot be checked against the human-only files. Retry, or ask the user."
    if not deny and path and data.get("tool_name") in ("Write", "Edit", "MultiEdit"):   # F5b: a settings file may not change the guards' switches
        win = "/".join(win_part(p) for p in path.split("/"))
        try:
            hit = any(is_settings_file(c) for c in (path, win, r) if c)
        except Exception:
            hit = "settings" in path.lower()   # fail closed: an error while reading the path is not a pass
        if hit:
            try:
                changed = switch_change(data["tool_name"], ti, [c for c in (path, win, r) if c])
            except Exception:
                changed = True
            if changed:
                deny, why = True, SWITCH_WHY
    if not deny and path:   # 1.0.6: a state folder is never made by a tool (a new key folder beside the one that holds the paid count would restart the count): only a folder that exists is written into
        for reading in (path, "/".join(win_part(p) for p in path.split("/"))):
            m = re.search(r"(?:^|/)\.claude/smartuse/projects/[^/]+(?=/[^/])", reading, re.I)
            if m and not os.path.isdir(os.path.expanduser(reading[:m.end()])):
                deny, why = True, ("file-guard: this would make a new state folder under ~/.claude/smartuse/projects. A state folder is made by the hooks, "
                                   "never by a tool (a made folder beside the one that holds the paid-run count would restart the count). Ask the user.")
                break
    if deny:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
              "permissionDecisionReason": why}}))
    if stuck:   # the worker may still be waiting on the network: leave without it
        sys.stdout.flush(); os._exit(0)

main()
