#!/usr/bin/env bash
# Self-contained test for the fresh-source gate in hooks/bash-guard.py (docs/notes/recall-design.md, F1): a command that publishes
# (adapter key `publish:`) or a tool call that publishes (`publish_tools:`) is denied until every file of `sources:` has a Read in
# this session after the last compaction. Every transcript is SYNTHETIC: records in the shapes Claude Code writes (assistant tool_use
# blocks, the system compact_boundary record, the user isCompactSummary record, sidechain records) with invented names and text.
# Covered: reads after the boundary / only before it / 2 of 3 / none · no boundary at all · the summary record as the marker · the
# LAST of several boundaries · a glob with no match, a literal path that is missing, over 200 files, exactly 200 · a Read in a
# sidechain, a Bash cat, a same-named file in another folder · the same file spelt C:\ and C:/ · a publish in a segment (&&, ||, ;,
# |, newline), after VAR=value, inside a heredoc a shell runs, in a heredoc that is data, in echo "…", a longer word, a script path
# spelt two ways · a publish_tools tool, unopened and opened, a tool that is not listed · no sources / no publish keys / no adapter /
# bad stdin · a transcript missing, unnamed, a directory, a corrupt line, a budget overrun · a 2 MB transcript · the project dir
# order (env, then the event's cwd, MSYS form too) · first occurrence wins, CRLF adapter · the RULES still come first · the REPLAY
# (sources opened only after the publish call: denied at the first call, allowed at the second) · the deny JSON shape · nothing
# written · stdlib only · exec without main() prints nothing (until-done.py reuses this file's RULES) · the hooks.json entry.
# Review fixes (F1b): a script word matched by the end of its path (C:/proj/send.py, /home/u/send.py, ./send.py) and the command
# word by base name (/usr/bin/git, git.exe, the python family) · brackets in the project path, a literal file named with [1] · a
# link or junction on a relative source refused, never followed, and the automount trees /net/ and /Network/ · $(…) and backtick
# bodies, winpty, ksh, bash -c -- '…', xargs -i / -l · values echoed in a reason cut at 200 characters, a whole reason at 2,000.
# One temp dir under ${TMPDIR:-/tmp}/smartuse-fresh.XXXXXX, the only thing removed on exit; temp HOME. Every PASS / FAIL line is
# one check; exit 1 on failure. The event JSON is written to files by Python (Windows paths), never through a command line, and
# every allow case is built by the same code as its deny twin and re-read as JSON, so an empty answer is an allow of parsed input.
set -u
H="$(cd "$(dirname "$0")/.." && pwd)"; G="$H/bash-guard.py"
export CLAUDE_PLUGIN_OPTION_STRICT=true   # the strict level (every rule on) is the bar these cases were written against
D=$(mktemp -d "${TMPDIR:-/tmp}/smartuse-fresh.XXXXXX") && [ -d "$D" ] || { echo "FAIL could not create a temp dir under ${TMPDIR:-/tmp}"; exit 1; }
trap 'case "$D" in */smartuse-fresh.*) rm -rf "$D" 2>/dev/null;; esac' EXIT   # removes this run's own dir and nothing else
export HOME="$D/home"; mkdir -p "$HOME/.claude/smartuse" "$D/c" "$D/r"   # ~/.claude/smartuse exists, so py.sh remembers the interpreter: one start per call
py() { bash "$H/py.sh" "$@"; }   # the plugin's launcher: python3, else python, else py -3 (on stock Windows python3 is only the Store stub)
REAL=$(py -c "import sys; sys.stdout.write(sys.executable)" </dev/null)   # the interpreter the launcher found: the cp1252 case starts it directly, because the launcher's -I ignores PYTHONIOENCODING (0.7.5)
wp() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }   # a path as the interpreter must see it (C:/Users/... in Git Bash)
fail=0
ok() { echo "PASS $1"; }
ko() { echo "FAIL $1"; fail=1; }
skip() { echo "SKIP $1"; }   # a case that did not run on this machine: never a PASS, never sets fail
[ "$(py -c 'print("ok")' </dev/null 2>/dev/null)" = ok ] || { echo "FAIL no python 3 (python3, python or py -3) through $H/py.sh"; exit 1; }
MSYS=0; command -v cygpath >/dev/null 2>&1 && MSYS=1
# FRESH_GUARD_REF=<git ref> runs the same cases against the guard as that commit had it (read into this run's temp dir): how a new
# case is shown failing on the code before the change. Unset, the working copy is tested.
if [ -n "${FRESH_GUARD_REF:-}" ]; then
  G="$D/guard-ref.py"
  MSYS_NO_PATHCONV=1 git -C "$(wp "$H")" show "$FRESH_GUARD_REF:plugins/smartuse/hooks/bash-guard.py" > "$G" 2> "$D/git.err"
  [ -s "$G" ] || { echo "FAIL could not read bash-guard.py at $FRESH_GUARD_REF: $(head -c 300 "$D/git.err")"; exit 1; }
  echo "NOTE testing the guard of $FRESH_GUARD_REF, not the working copy"
fi

# a copy of the guard whose transcript budget is 0 s: the pass overruns at once (the real budget is 3 s)
BG="$D/guard-budget0.py"; sed 's/^BUDGET_S = .*/BUDGET_S = 0.0/' "$G" > "$BG"
grep -q '^BUDGET_S = 0.0' "$BG" && ok "the guard keeps its transcript budget in one top-level number (BUDGET_S)" || ko "bash-guard.py has no top-level BUDGET_S = <seconds>"

cat > "$D/mk.py" <<'PY'
import datetime, json, os, sys

OUT, MSYS, BG = sys.argv[1], sys.argv[2] == "1", sys.argv[3]
NOW = datetime.datetime.now(datetime.timezone.utc)
ORDER = []
FS = "bash-guard: fresh-source \u2014 "
PLAN, PA, PB = "jobs/demo/plan.pdf", "jobs/demo/photos/a.jpg", "jobs/demo/photos/b.jpg"
FILES = [PLAN, PA, PB]
DENY, ALLOW = "deny", "allow"


def stamp(dt):
    return dt.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (dt.microsecond // 1000)


class T(object):
    """One synthetic transcript, 11 s between records."""

    def __init__(self):
        self.recs, self.n, self.t = [], 0, NOW - datetime.timedelta(minutes=30)

    def rec(self, **r):
        self.n += 1
        self.t += datetime.timedelta(seconds=11)
        r.setdefault("uuid", "00000000-0000-4000-8000-%012d" % self.n)
        r.setdefault("timestamp", stamp(self.t))
        r.setdefault("sessionId", "sid-test")
        r.setdefault("isSidechain", False)
        self.recs.append(r)
        return self

    def raw(self, line):
        self.recs.append(line)
        return self

    def human(self, text):
        return self.rec(type="user", userType="external", turnOrigin="human", origin={"kind": "human"}, message={"role": "user", "content": text})

    def say(self, text):
        return self.rec(type="assistant", message={"role": "assistant", "model": "test-model", "content": [{"type": "text", "text": text}]})

    def use(self, name, inp, side=False, err=None, result=True):
        """A tool call and its result record. err: the text of an error result (the record shape of a failed call, pinned from a real
        transcript: a user record whose message content holds one tool_result block with content, is_error true and tool_use_id).
        result=False: the call has no result record."""
        self.rec(type="assistant", isSidechain=side, message={"role": "assistant", "model": "test-model", "stop_reason": "tool_use",
                 "content": [{"type": "tool_use", "id": "toolu_T%04d" % self.n, "name": name, "input": inp}]})
        self.last_id = "toolu_T%04d" % (self.n - 1)
        if not result:
            return self
        if err is None:
            return self.rec(type="user", isSidechain=side, message={"role": "user", "content": [{"type": "tool_result", "tool_use_id": self.last_id, "content": "ok"}]})
        return self.error_result(self.last_id, err, side)

    def error_result(self, tool_use_id, text, side=False):
        return self.rec(type="user", isSidechain=side, toolUseResult="Error: " + text, message={"role": "user", "content": [
            {"type": "tool_result", "content": text, "is_error": True, "tool_use_id": tool_use_id}]})

    def read(self, path, side=False, err=None, result=True, **extra):
        inp = {"file_path": path}
        inp.update(extra)
        return self.use("Read", inp, side, err, result)

    def bash(self, cmd):
        return self.use("Bash", {"command": cmd, "description": "test"})

    def boundary(self):
        return self.rec(type="system", subtype="compact_boundary", content="Conversation compacted", isMeta=False, compactMetadata={"trigger": "auto", "preTokens": 170000})

    def summary(self):
        return self.rec(type="user", isCompactSummary=True, isVisibleInTranscriptOnly=True,
                        message={"role": "user", "content": "This session is being continued from a previous conversation. Summary: invented."})

    def junk(self, n, size=1000, mention=False):
        for i in range(n):
            txt = ("line %d " % i) * (size // 8)
            if mention and i == 3:   # a tool result that merely quotes the marker words is no marker
                txt += ' "subtype":"compact_boundary" isCompactSummary "tool_use"'
            self.rec(type="user", message={"role": "user", "content": [{"type": "tool_result", "tool_use_id": "toolu_J%d" % i, "content": txt}]})
        return self

    def write(self, path, cut=None):
        with open(path, "w", encoding="utf-8", newline="\n") as fh:
            for r in (self.recs if cut is None else self.recs[:cut]):
                fh.write((r if isinstance(r, str) else json.dumps(r, ensure_ascii=False)) + "\n")


def adapter(sources="jobs/demo/plan.pdf, jobs/demo/photos/*.jpg", publish="python send.py, git push", tools="mcp__*__file_upload, mcp__*__upload_image", front=True, eol="\n"):
    lines = []
    if sources is not None:
        lines.append("sources: " + sources)
    if publish is not None:
        lines.append("publish: " + publish)
    if tools is not None:
        lines.append("publish_tools: " + tools)
    body = eol.join(lines)
    return ("---" + eol + body + eol + "---" + eol + "# demo notes" + eol) if front else ("# demo notes" + eol + eol + body + eol)


def ex(mode, prefix=FS, has=(), no=(), rx=(), max=0, maxlen=0):
    return {"mode": mode, "prefix": prefix, "has": list(has), "no": list(no), "rx": list(rx), "max": max, "maxlen": maxlen}


def cx(tag, n="3 of 3"):
    """The `has=` of a deny for a command the source check cannot read (round G): sources unopened, and the tag named in the reason."""
    return [n + " sources not opened", "The command is also too complex for the source check to read (%s), so it counts as a send: open each with Read, then retry, or simplify it. Nothing was sent." % tag]


def reads_all(t, P, side=False):
    for f in FILES:
        t.read(P + "/" + f, side=side)
    return t


def reads_many(t, P, folder, count):
    for i in range(count):
        t.read(P + "/%s/f%03d.txt" % (folder, i))
    return t


def base(P, boundary=True):
    t = T().human("Send the demo job to the client.")
    if boundary:
        t.say("Working.").boundary().say("Continuing from the summary.")
    return t


SKIPS, CAN = [], {}


def is_reparse(p):
    st = os.lstat(p)
    return os.path.islink(p) or bool(getattr(st, "st_file_attributes", 0) & 0x400)


def mklink(link, target, kind):
    """One link of kind file | dir (symlinks) | junction (Windows, no admin needed); False when this machine cannot make it."""
    try:
        os.makedirs(os.path.dirname(link), exist_ok=True)
        if kind == "junction":
            if os.name != "nt":
                return False
            import subprocess
            subprocess.run(["cmd", "/c", "mklink", "/J", link.replace("/", "\\"), target.replace("/", "\\")], capture_output=True, stdin=subprocess.DEVNULL, timeout=20)
        else:
            os.symlink(target, link, target_is_directory=(kind == "dir"))
        return os.path.lexists(link) and is_reparse(link)
    except Exception:
        return False


def can_link(kind):
    """Tried once per kind in a probe folder that is removed again; the cases of a kind that cannot be made are skipped, said once."""
    if kind not in CAN:
        probe = OUT + "/_probe_" + kind
        os.makedirs(probe + "/t", exist_ok=True)
        open(probe + "/t/f", "w").write("x")
        CAN[kind] = mklink(probe + "/l", probe + "/t" + ("/f" if kind == "file" else ""), kind)
        for p in (probe + "/l",):
            for rm in (os.unlink, os.rmdir):
                try:
                    rm(p)
                    break
                except OSError:
                    pass
        import shutil
        shutil.rmtree(probe, ignore_errors=True)
        if not CAN[kind]:
            SKIPS.append("%s links cannot be made on this machine (no privilege, or not Windows for junctions)" % kind)
    return CAN[kind]


def make(name, expect, cmd=None, tool="Bash", tinput=None, tr=None, adp=None, noadp=False, files=FILES, cut=None, tpath="auto", cwd="proj",
         raw=None, env=False, guard=None, pyenc=None, nfiles=None, proj="proj", links=(), event="PreToolUse"):
    d = OUT + "/" + name
    P = d + "/" + proj
    if not all(can_link(k) for _, _, k in links):
        return
    os.makedirs(P, exist_ok=True)
    for f in files:
        os.makedirs(os.path.dirname(P + "/" + f), exist_ok=True)
        open(P + "/" + f, "w").write("x")
    for rel, target, kind in links:   # link kinds were proven makeable above; the target is a project-relative path
        assert mklink(P + "/" + rel, P + "/" + target, kind), "could not make " + rel
    if nfiles:
        folder, count = nfiles
        os.makedirs(P + "/" + folder, exist_ok=True)
        for i in range(count):
            open(P + "/%s/f%03d.txt" % (folder, i), "w").write("x")
    text_adp = adapter() if adp is None else (adp(P) if callable(adp) else adp)
    if not noadp:
        os.makedirs(P + "/.claude", exist_ok=True)
        with open(P + "/.claude/smartuse.local.md", "w", encoding="utf-8", newline="") as fh:
            fh.write(text_adp)
    os.makedirs(d + "/elsewhere", exist_ok=True)
    tt = tr(P) if tr else None
    tp = None
    if tt is not None:
        tp = d + "/t.jsonl"
        tt.write(tp, cut)
    if tpath == "missing":
        tp = d + "/nope.jsonl"
    elif tpath == "dir":
        tp = d
    elif tpath == "none":
        tp = None
    cwdv = {"proj": P, "other": d + "/elsewhere"}.get(cwd, cwd)
    if cwd == "msys":
        cwdv = "/" + P[0].lower() + P[2:]
        if tp:
            tp = "/" + tp[0].lower() + tp[2:]
    if tinput is None:
        tinput = {"command": cmd, "description": "test"} if tool == "Bash" else {"path": "jobs/demo/plan.pdf"}
        if event == "PreSkillShellCommand":
            tinput = {"command": cmd}   # E2g: a skill line's tool_input holds only the command, no description
    assert event != "PreSkillShellCommand" or sorted(tinput) == ["command"], "a PreSkillShellCommand event's tool_input holds only command (E2g): " + repr(sorted(tinput))
    ev = {"hook_event_name": event, "session_id": "sid-test", "cwd": cwdv, "tool_name": tool, "tool_input": tinput}
    if tp:
        ev["transcript_path"] = tp
    with open(d + "/event.json", "w", encoding="utf-8", newline="") as fh:
        fh.write(raw if raw is not None else json.dumps(ev, ensure_ascii=False))
    if raw is None:   # the input is proven to parse: an empty answer on an allow case is then a real allow
        assert json.load(open(d + "/event.json", encoding="utf-8")) == ev
    meta = dict(expect)
    meta["name"] = name
    json.dump(meta, open(d + "/meta.json", "w"))
    if env:
        open(d + "/env", "w").write(P)
    if guard:
        open(d + "/guard", "w").write(guard)
    if pyenc:
        open(d + "/pyenc", "w").write(pyenc)
    ORDER.append(name)


# ================= deny
make("d_reads_only_before_boundary", ex(DENY, has=["3 of 3 sources not opened since the last compaction (", "Nothing was sent."], rx=[r"\(\d\d:\d\d\)"]),
     cmd="python send.py --to client", tr=lambda P: reads_all(T().human("go"), P).boundary().say("Continuing."))
make("d_no_reads_after_boundary", ex(DENY, has=["3 of 3 sources not opened since the last compaction", "Open each with Read, then retry."], rx=[r"since the last compaction \(\d\d:\d\d\): "]),
     cmd="python send.py", tr=lambda P: base(P))
make("d_no_boundary_no_reads", ex(DENY, has=["3 of 3 sources not opened in this session"], no=["since the last compaction"]),
     cmd="python send.py", tr=lambda P: base(P, boundary=False))
make("d_two_of_three", ex(DENY, has=["2 of 3 sources not opened since the last compaction", "jobs/demo/photos/a.jpg, jobs/demo/photos/b.jpg"], no=["jobs/demo/plan.pdf"]),
     cmd="python send.py", tr=lambda P: base(P).read(P + "/" + PLAN))
# a Read whose result record says is_error (a missing file, a Read the permission rules denied) is not an opened source; a later Read that
# works counts again; a Read with no result record counts (the documented limit); an error result in a subagent's sidechain is ignored
NOFILE = "File does not exist."
make("d_failed_read_not_opened", ex(DENY, has=["1 of 3 sources not opened since the last compaction", "jobs/demo/photos/b.jpg"], no=["jobs/demo/plan.pdf", "jobs/demo/photos/a.jpg"]),
     cmd="python send.py", tr=lambda P: base(P).read(P + "/" + PLAN).read(P + "/" + PA).read(P + "/" + PB, err=NOFILE))
make("a_failed_then_successful_read", ex(ALLOW), cmd="python send.py",
     tr=lambda P: base(P).read(P + "/" + PLAN).read(P + "/" + PA).read(P + "/" + PB, err=NOFILE).read(P + "/" + PB))
make("d_denied_read_not_opened", ex(DENY, has=["1 of 3 sources not opened since the last compaction", "jobs/demo/plan.pdf"], no=["jobs/demo/photos/"]),
     cmd="python send.py", tr=lambda P: base(P).read(P + "/" + PLAN, err="denied").read(P + "/" + PA).read(P + "/" + PB))
make("a_read_without_result_counts", ex(ALLOW), cmd="python send.py",
     tr=lambda P: base(P).read(P + "/" + PLAN).read(P + "/" + PA).read(P + "/" + PB, result=False))


def sidechain_error(P):
    t = reads_all(base(P), P)
    return t.error_result(t.last_id, NOFILE, side=True)   # the result of the last main-thread Read, but written in a subagent's records


make("a_error_result_in_sidechain_ignored", ex(ALLOW), cmd="python send.py", tr=sidechain_error)
make("a_failed_read_of_another_file", ex(ALLOW), cmd="python send.py", tr=lambda P: reads_all(base(P), P).read(P + "/jobs/demo/other.txt", err=NOFILE))
make("d_glob_no_match", ex(DENY, has=["source pattern matches no file: jobs/demo/nothing/*.png", "The owner fixes sources: in .claude/smartuse.local.md. Nothing was sent."]),
     cmd="python send.py", adp=adapter(sources="jobs/demo/nothing/*.png"), tr=lambda P: reads_all(base(P), P))
make("d_literal_path_missing", ex(DENY, has=["source pattern matches no file: jobs/demo/gone.pdf"]),
     cmd="python send.py", adp=adapter(sources="jobs/demo/plan.pdf, jobs/demo/gone.pdf"), tr=lambda P: reads_all(base(P), P))
# a source that is a network path (//host/share, \\host\share, the \\?\ and //?/ forms) is never expanded, stat'ed or compared: the
# adapter can ship in a cloned repo, and a hook must not touch the network (192.0.2.7 is a documentation address that answers nothing,
# so a gate that tried would stall: each case must be decided in under 5 s, interpreter start included)
NET = " is not a plain local path; sources must be local files. The owner fixes sources: in .claude/smartuse.local.md. Nothing was sent."
UNC = "\\\\192.0.2.7\\share\\plan.pdf"
make("d_network_path_slashes", ex(DENY, has=["//192.0.2.7/share/plan.pdf" + NET], max=5), cmd="python send.py",
     adp=adapter(sources="//192.0.2.7/share/plan.pdf"), tr=lambda P: base(P))
make("d_network_path_backslashes", ex(DENY, has=[UNC + NET], max=5), cmd="python send.py", adp=adapter(sources=UNC), tr=lambda P: base(P))
make("d_network_path_extended_backslash", ex(DENY, has=["\\\\?\\UNC\\192.0.2.7\\share\\plan.pdf" + NET], max=5), cmd="python send.py",
     adp=adapter(sources="\\\\?\\UNC\\192.0.2.7\\share\\plan.pdf"), tr=lambda P: base(P))
make("d_network_path_extended_slashes", ex(DENY, has=["//?/UNC/192.0.2.7/share/plan.pdf" + NET], max=5), cmd="python send.py",
     adp=adapter(sources="//?/UNC/192.0.2.7/share/plan.pdf"), tr=lambda P: base(P))
make("d_network_path_after_a_local_one", ex(DENY, has=["//192.0.2.7/share/b.pdf" + NET], max=5), cmd="python send.py",
     adp=adapter(sources="jobs/demo/plan.pdf, //192.0.2.7/share/b.pdf"), tr=lambda P: reads_all(base(P), P))
make("d_network_path_tool", ex(DENY, has=["//192.0.2.7/share/plan.pdf" + NET], max=5), tool="mcp__demo__file_upload",
     adp=adapter(sources="//192.0.2.7/share/plan.pdf"), tr=lambda P: base(P))
make("d_network_path_in_a_read", ex(DENY, has=["3 of 3 sources not opened"], max=5), cmd="python send.py",
     tr=lambda P: base(P).read("//192.0.2.7/share/plan.pdf").read("\\\\192.0.2.7\\share\\a.jpg"))   # a Read of a network path is compared as text, never stat'ed
# the allowlist: relative (no .. part), C:\x or C:/x (not C://x), /x (not //x); the device, \??\ and GLOBALROOT forms never
for nm, val in (("nt_object_path", "\\??\\UNC\\192.0.2.7\\s\\a.pdf"), ("device_pipe", "\\\\.\\pipe\\x"), ("drive_double_slash", "C://x"),
                ("drive_relative", "C:x"), ("dotdot_part", "jobs/../x"), ("dotdot_backslash", "jobs\\..\\x"), ("leading_backslash", "\\jobs\\demo\\plan.pdf"),
                ("slash_backslash", "/\\192.0.2.7/share/a.pdf"), ("globalroot_any_case", "/dev/globalroot/x"), ("posix_double_slash", "//x/y"),
                ("drive_in_the_middle", "sub/D:/x.pdf"), ("stream_part", "jobs/demo/plan.pdf:zone"), ("odd_part", "jobs/.../plan.pdf")):   # a ":" in a part (a drive letter mid-path, an NTFS stream) and a part of only dots and spaces are refused by text
    make("d_not_plain_" + nm, ex(DENY, has=[val + NET], max=5), cmd="python send.py", adp=adapter(sources=val), tr=lambda P: base(P))
make("a_not_plain_but_no_publish", ex(ALLOW, max=5), cmd="python other.py", adp=adapter(sources="jobs/../x"), tr=lambda P: base(P))
# one deadline (BUDGET_S, 4 s) for the glob expansion and the transcript pass: the expansion runs in a worker thread joined with the time
# left; past the deadline a matched publish is denied, never let through. The patched copy has a deadline of 0.
make("d_deadline_overrun_in_the_expansion", ex(DENY, has=["could not verify which sources were opened (source expansion over 0 s)", "Nothing was sent."]),
     cmd="python send.py", tr=lambda P: reads_all(base(P), P), guard=BG)
make("d_deadline_overrun_literal_sources", ex(DENY, has=["could not verify which sources were opened (source expansion over 0 s)"]),
     cmd="python send.py", adp=adapter(sources="jobs/demo/plan.pdf"), tr=lambda P: base(P).read(P + "/" + PLAN), guard=BG)
make("d_deadline_overrun_tool", ex(DENY, has=["could not verify which sources were opened ("]), tool="mcp__demo__file_upload",
     tr=lambda P: reads_all(base(P), P), guard=BG)
# the heredoc scan is bounded: a command with more than 16 `<<` openers is read as it stands (bodies count as code), and the deadline
# starts when the hook starts. 8,000 unclosed openers (48 KB) before a publish word are decided well inside the 10 s hook timeout
# (interpreter start included); 16 data heredocs behave as before; 17 are read as code (the documented over-deny at the cap).
HD = lambda n, body: "".join("cat > f%d.txt <<'EOF'\n%s\nEOF\n" % (i, body if i == 5 else "data %d" % i) for i in range(n))
make("d_many_heredocs_publish", ex(DENY, has=["3 of 3 sources not opened"], max=9), cmd="x <<a\n" * 8000 + "git push", tr=lambda P: base(P))
make("d_cap_overdeny_pinned", ex(DENY, has=["3 of 3 sources not opened"]), cmd=HD(17, "python send.py"), tr=lambda P: base(P))
make("a_sixteen_heredocs_data", ex(ALLOW), cmd=HD(16, "python send.py"), tr=lambda P: base(P))
# N3: 16 unterminated openers with 64-character delimiters in 128 KB of text. The opener scans cost about (openers x delimiter length x text
# length), so this shape is read as code too, and is decided well inside the 10 s hook timeout (interpreter start included).
LD16 = lambda first: first + "\necho " + " ".join(["<<" + "D" * 64] * 16) + "\n" + "x\n" * 64000
make("d_n3_sixteen_long_delimiters_128kb", ex(DENY, has=["3 of 3 sources not opened"], max=6), cmd=LD16("git push"), tr=lambda P: base(P))
# round G: a command over 32 KB is too complex for the source check to read, so with the sources unopened it counts as a send (decided at once)
make("d_n3_sixteen_long_delimiters_128kb_no_publish_complex", ex(DENY, has=cx("over 32 KB"), max=6), cmd=LD16("git status"), tr=lambda P: base(P))
# one heredoc budget per command: 16 $( ) bodies, each just under the budget on its own (16 openers with 64-character delimiters in about
# 7,800 characters), 125 KB in all. The command is over the budget as a whole, so every body is read as code without scanning it for heredocs.
NB16 = lambda last: "".join('echo "$(%s)"\n' % ("echo " + " ".join(["<<" + "D" * 64] * 16) + "\n" + ("x" * 63 + "\n") * 120) for _ in range(16)) + last
make("d_nested_bodies_budget_once_publish", ex(DENY, has=["3 of 3 sources not opened"], max=6), cmd=NB16("git push"), tr=lambda P: base(P))
make("d_nested_bodies_budget_once_no_publish_complex", ex(DENY, has=cx("over 32 KB"), max=6), cmd=NB16("git status"), tr=lambda P: base(P))
# the same shape with the publish INSIDE one body's substitution (an apostrophe line in the body, as bash reads a heredoc line literally): the deny
# is decided in a nested body, not at the top level after the bodies
NB16IN = lambda inner: "".join('echo "$(%s)"\n' % ("echo " + " ".join(["<<" + "D" * 64] * 16) + "\n" + ("x" * 63 + "\n") * 120 + (inner if k == 9 else ""))
                               for k in range(16))
make("d_f1_nested_bodies_budget_once_publish_in_body", ex(DENY, has=["3 of 3 sources not opened"], max=6), cmd=NB16IN("it's $(git push) don't"), tr=lambda P: base(P))
make("d_f1_nested_bodies_budget_once_no_publish_in_body_complex", ex(DENY, has=cx("over 32 KB"), max=6), cmd=NB16IN("it's $(git status) don't"), tr=lambda P: base(P))
make("d_f1_nested_bodies_budget_once_publish_in_body_heredoc", ex(DENY, has=["3 of 3 sources not opened"], max=6),
     cmd=NB16IN("cat <<EOF\nit's $(git push) don't\nEOF"), tr=lambda P: base(P))
make("d_f1_nested_bodies_budget_once_no_publish_in_body_heredoc_complex", ex(DENY, has=cx("over 32 KB"), max=6), cmd=NB16IN("cat <<EOF\nit's $(git status) don't\nEOF"), tr=lambda P: base(P))
# F1/F2: a text read as it stands (over the heredoc cap, a delimiter over HEREDOC_DELIM_MAX, over the budget) is not heredoc-stripped, so a
# substitution in an unquoted heredoc body is found only if quotes are taken as plain characters there: an apostrophe in a heredoc line is
# literal to bash, but paired as a quote it would hide the substitution. (a) the heredoc is inside a $( ) body, (b) at the top level.
DATA17 = "".join("cat > f%d.md <<'EOF'\nx\nEOF\n" % i for i in range(17))
LONGD = "cat > g.md <<'%s'\nx\n%s\n" % ("E" * 65, "E" * 65)
NEST = lambda line: 'git commit -m "$(cat <<EOF\n%s\nEOF\n)"\n' % line
for nm, line in (("apostrophe_pair", "'$(git push)'"), ("apostrophe_words", "it's $(git push) don't"), ("backticks", "it's `git push` don't"),
                 ("backticks_quoted", "'`git push`'")):
    for tn, tail in (("17_blocks", DATA17), ("long_delimiter", LONGD)):
        make("d_f1_nested_%s_%s" % (nm, tn), ex(DENY, has=["3 of 3 sources not opened"]), cmd=NEST(line) + tail, tr=lambda P: base(P))
        make("d_f1_nested_%s_%s_no_publish_complex" % (nm, tn), ex(DENY, has=cx("heredocs past the scan cap")), cmd=NEST(line.replace("git push", "git status")) + tail, tr=lambda P: base(P))
for nm, line in (("apostrophe_words", "it's $(git push) don't"), ("backticks", "it's `git push` don't")):
    for tn, tail in (("17_blocks", DATA17), ("long_delimiter", LONGD)):
        make("d_f2_top_%s_%s" % (nm, tn), ex(DENY, has=["3 of 3 sources not opened"]), cmd="cat <<EOF\n%s\nEOF\n" % line + tail, tr=lambda P: base(P))
        make("d_f2_top_%s_%s_no_publish_complex" % (nm, tn), ex(DENY, has=cx("heredocs past the scan cap")), cmd="cat <<EOF\n%s\nEOF\n" % line.replace("git push", "git status") + tail, tr=lambda P: base(P))
# not over the cap the heredoc is stripped as before: an apostrophe line with a substitution is found through the plain-heredoc scan
make("d_f2_top_under_cap_apostrophe_words", ex(DENY, has=["3 of 3 sources not opened"]), cmd="cat <<EOF\nit's $(git push) don't\nEOF\n", tr=lambda P: base(P))
# the PowerShell tool (hooks.json matcher Bash|PowerShell) is gated as well. Its text is normalised and the pattern's first word may be
# any word of a statement, without regard to case (coarse and fail-closed); the text-side cases are in run.sh.
PS = lambda cm: dict(tool="PowerShell", tinput={"command": cm})
PSENC = "the PowerShell command carries an encoded command the gate cannot read. Run it in plain text. Nothing was sent."
make("d_ps_git_push_unopened", ex(DENY, has=["3 of 3 sources not opened since the last compaction (", "Open each with Read, then retry. Nothing was sent."], rx=[r"\(\d\d:\d\d\)"]),
     tr=lambda P: base(P), **PS("git push origin main"))
make("d_ps_start_process_unopened", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS("Start-Process git -ArgumentList push"))
make("d_ps_python_script_unopened", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS("py -3 .\\jobs\\send.py"))
make("d_ps_encoded_command_unreadable", ex(DENY, has=[PSENC]), tr=lambda P: reads_all(base(P), P), **PS("pwsh -enc not-base64!!"))
make("d_ps_replay_first_call", ex(DENY, has=["3 of 3 sources not opened since the last compaction"]),
     tr=lambda P: base(P).use("PowerShell", {"command": "git push"}), cut=-1, **PS("git push"))
make("a_ps_all_opened", ex(ALLOW), tr=lambda P: reads_all(base(P), P), **PS("git push origin main"))
make("a_ps_replay_second_call", ex(ALLOW), tr=lambda P: reads_all(base(P).use("PowerShell", {"command": "git push"}), P).say("Read them; pushing again."), **PS("git push"))
make("a_ps_quoted_words_are_data", ex(ALLOW), tr=lambda P: base(P), **PS('Write-Host "git push"'))
make("a_ps_other_script", ex(ALLOW), tr=lambda P: base(P), **PS("python .\\other.py"))
# the accepted over-deny: a publish word inside a here-string that is only data (a PowerShell here-string fence is a statement break)
make("d_ps_data_herestring_overdeny_pinned", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS('@"\nnote: git push\n"@ | Out-File x.txt'))
# commands that run a publish through a wrapper, or have it in the middle: the pattern's first word is the command word (after the
# wrappers) and its later words appear in order among the command's later words
for nm, cm in (("timeout", "timeout 60 python send.py"), ("timeout_options", "timeout -s KILL 60 python send.py"), ("env_nohup", "env A=1 nohup python send.py"),
               ("env_options", "env -i -u HOME B=2 python send.py"), ("nice", "nice -n 5 python send.py"), ("stdbuf", "stdbuf -oL python send.py"),
               ("xargs", "echo x | xargs -n 1 python send.py"), ("time", "time -p python send.py"), ("command", "command python send.py"),
               ("exec", "exec python send.py"), ("bash_c", 'bash -c "cd x && python send.py"'), ("sh_c_single", "sh -c 'python send.py'"),
               ("bash_lc", 'bash -lc "python send.py"'), ("eval", 'eval "python send.py"'), ("eval_words", "eval python send.py"),
               ("nested_depth_2", "bash -c \"sh -c 'python send.py'\""), ("git_option", "git -C dir push"), ("git_options", "git -c a.b=c -C dir push origin main"),
               ("python_option", "python -u send.py"), ("script_path_in_the_middle", "python -X utf8 ./send.py --to client"),
               ("wrapped_git", "timeout 30 git -C dir push origin main")):
    make("d_wrapped_" + nm, ex(DENY, has=["sources not opened"]), cmd=cm, tr=lambda P: base(P))
make("a_echo_unquoted", ex(ALLOW), cmd="echo python send.py", tr=lambda P: base(P))
make("a_git_log", ex(ALLOW), cmd="git log", tr=lambda P: base(P))
make("a_git_status_dash_c", ex(ALLOW), cmd="git -C dir status", tr=lambda P: base(P))
make("a_wrapped_other_command", ex(ALLOW), cmd="timeout 60 python other.py", tr=lambda P: base(P))
make("a_wrapped_publish_all_opened", ex(ALLOW), cmd="env A=1 nohup python -u send.py", tr=lambda P: reads_all(base(P), P))
# spellings a shell runs that an exact-case, exact-name match missed: letter case, a trailing dot / space / stream on the script name, the
# Windows interpreter names, package-runner wrappers, setsid / coproc, more shells, a here-string, text echoed into a shell, a git alias,
# and a backslash-newline inside a word (bash joins without a space). Not seen, by design: brace and glob expansion, ${IFS}, $'…' quoting,
# a command held in a variable, 8.3 names, bash <(…) and text produced by a program other than echo / printf.
for nm, cm in (("case_python", "Python send.py"), ("case_git", "GIT push"), ("trailing_dot", "python send.py."), ("trailing_space", "python 'send.py '"),
               ("ntfs_stream", "python 'send.py::$DATA'"), ("uv_run", "uv run python send.py"), ("uv_run_with", "uv run --with x python send.py"),
               ("poetry_run", "poetry run python send.py"), ("pdm_run", "pdm run python send.py"), ("pipenv_run", "pipenv run python send.py"),
               ("hatch_run", "hatch run python send.py"), ("rye_run", "rye run python send.py"), ("pipx_run", "pipx run python send.py"),
               ("pythonw", "pythonw send.py"), ("pyw", "pyw send.py"), ("setsid", "setsid git push"), ("coproc", "coproc git push"),
               ("coproc_named", "coproc JOB { git push; }"), ("ash_c", "ash -c 'git push'"), ("fish_c", "fish -c 'git push'"),
               ("busybox_sh_c", "busybox sh -c 'git push'"), ("dollar_shell_c", "$SHELL -c 'git push'"), ("herestring", "bash <<< 'git push'"),
               ("herestring_double_quoted", "bash <<< \"python send.py\""), ("echo_into_bash", "echo git push | bash"), ("echo_quoted_into_sh", 'echo "python send.py" | sh -s'),
               ("printf_into_bash", "printf 'git push\\n' | bash"), ("git_alias", "git -c alias.p=push p"), ("git_alias_shell", "git -c alias.p='!git push' p"),
               ("dollar_shell_heredoc", "$SHELL <<EOF\ncd out\ngit push\nEOF"), ("braced_shell_heredoc", "${SHELL} <<EOF\ngit push\nEOF"),
               ("fish_heredoc", "fish <<EOF\npython send.py\nEOF"), ("ash_heredoc", "ash <<'EOF'\ngit push\nEOF"),
               ("backslash_newline_in_a_word", "gi\\\nt push"), ("continued_pattern_word", "python send.\\\npy")):
    make("d_spelling_" + nm, ex(DENY, has=["sources not opened"]), cmd=cm, tr=lambda P: base(P))
for nm, cm in (("pyc", "python send.pyc"), ("uv_other", "uv run python other.py"), ("echo_no_shell", "echo git push"), ("echo_into_cat", "echo git push | cat"),
               ("git_alias_status", "git -c alias.s=status s"), ("herestring_other_program", "cat <<< 'git push'"), ("shell_script_with_herestring", "bash check.sh <<< 'git push'"),
               ("python_other_w", "pythonw other.py"), ("cat_heredoc_data", "cat <<EOF > notes.txt\ngit push\nEOF")):
    make("a_spelling_" + nm, ex(ALLOW), cmd=cm, tr=lambda P: base(P))
make("a_network_path_no_publish", ex(ALLOW, max=5), cmd="python other.py", adp=adapter(sources="//192.0.2.7/share/plan.pdf"), tr=lambda P: base(P))
# an absolute source is taken literally: no glob expansion; it must exist as a file
make("d_absolute_pattern_is_literal", ex(DENY, has=["source pattern matches no file: "]), cmd="python send.py",
     adp=lambda P: adapter(sources=P + "/jobs/demo/photos/*.jpg"), tr=lambda P: reads_all(base(P), P))
make("d_absolute_literal_missing", ex(DENY, has=["source pattern matches no file: "]), cmd="python send.py",
     adp=lambda P: adapter(sources=P + "/jobs/demo/gone.pdf"), tr=lambda P: reads_all(base(P), P))
make("d_absolute_literal_unread", ex(DENY, has=["1 of 1 sources not opened"]), cmd="python send.py",
     adp=lambda P: adapter(sources=P + "/" + PLAN), tr=lambda P: base(P))
make("d_over_200_files", ex(DENY, has=["narrow the pattern: big/*.txt matches over 200 files. Nothing was sent."]),
     cmd="python send.py", adp=adapter(sources="big/*.txt"), files=[], nfiles=("big", 201), tr=lambda P: base(P))
make("d_names_capped_at_10", ex(DENY, has=["12 of 12 sources not opened", "many/f009.txt, and 2 more."], no=["many/f010.txt"]),
     cmd="python send.py", adp=adapter(sources="many/*.txt"), files=[], nfiles=("many", 12), tr=lambda P: base(P))
make("d_read_only_in_sidechain", ex(DENY, has=["3 of 3 sources not opened"]),
     cmd="python send.py", tr=lambda P: reads_all(base(P), P, side=True))
# the files Claude Code re-attaches right after a compaction are attachment records (type file), not the model's Read: they do not
# count as opened (the shape seen in a real compacted transcript, 2026-11-08; the text quotes "tool_use" and "Read" so the line is parsed)
def attached_all(P):
    t = T().human("Send the demo job to the client.").say("Working.").boundary().summary()
    for f in FILES:
        t.rec(type="attachment", attachment={"type": "file", "filename": P + "/" + f, "displayPath": f, "content": {"type": "text",
              "file": {"filePath": P + "/" + f, "content": 'invented {"type":"tool_use","name":"Read"}', "numLines": 1, "startLine": 1, "totalLines": 1}}})
    return t.say("Continuing from the summary.")
make("d_reattached_after_compaction_is_not_opened", ex(DENY, has=["3 of 3 sources not opened since the last compaction"]),
     cmd="python send.py", tr=attached_all)
make("d_heredoc_a_shell_runs", ex(DENY, has=["3 of 3 sources not opened"]),
     cmd="bash <<'EOF'\npython send.py\nEOF", tr=lambda P: base(P))
make("d_transcript_missing", ex(DENY, has=["could not verify which sources were opened (", "Retry, or ask the owner. Nothing was sent."]),
     cmd="python send.py", tr=lambda P: base(P), tpath="missing")
make("d_transcript_path_absent", ex(DENY, has=["could not verify which sources were opened ("]), cmd="python send.py", tr=lambda P: base(P), tpath="none")
make("d_transcript_is_a_dir", ex(DENY, has=["could not verify which sources were opened ("]), cmd="python send.py", tr=lambda P: base(P), tpath="dir")
make("d_budget_overrun", ex(DENY, has=["could not verify which sources were opened (", "Nothing was sent."]),
     cmd="python send.py", tr=lambda P: reads_all(base(P), P), guard=BG)
make("d_tool_unopened", ex(DENY, has=["3 of 3 sources not opened"]), tool="mcp__demo__file_upload", tr=lambda P: base(P))
make("d_tool_second_glob", ex(DENY, has=["sources not opened"]), tool="mcp__demo__upload_image", tr=lambda P: base(P))
make("d_tool_two_of_three", ex(DENY, has=["2 of 3 sources not opened"]), tool="mcp__demo__file_upload", tr=lambda P: base(P).read(P + "/" + PB))
make("d_replay_first_call", ex(DENY, has=["3 of 3 sources not opened since the last compaction"]), cmd="python send.py",
     tr=lambda P: base(P).bash("python send.py"), cut=-1)   # the transcript as it stands when the first publish call is made: the reads come later
make("d_git_push_segment", ex(DENY, has=["sources not opened"]), cmd="cd out && git push origin main", tr=lambda P: base(P))
make("d_var_prefix", ex(DENY, has=["sources not opened"]), cmd="MODE=1 KEY=abc python send.py now", tr=lambda P: base(P))
make("d_pipe_segment", ex(DENY, has=["sources not opened"]), cmd="python send.py | tee send.log", tr=lambda P: base(P))
make("d_or_segment", ex(DENY, has=["sources not opened"]), cmd="false || python send.py", tr=lambda P: base(P))
make("d_semicolon_segment", ex(DENY, has=["sources not opened"]), cmd="echo start; python send.py; echo end", tr=lambda P: base(P))
make("d_compound_command", ex(DENY, has=["sources not opened"]), cmd="if true; then python send.py; fi", tr=lambda P: base(P))
make("d_subshell", ex(DENY, has=["sources not opened"]), cmd="echo $(python send.py)", tr=lambda P: base(P))
make("d_newline_segment", ex(DENY, has=["sources not opened"]), cmd="echo start\npython send.py\n", tr=lambda P: base(P))
make("d_script_path_spelt_two_ways", ex(DENY, has=["sources not opened"]), cmd='python "tools\\send.py"', adp=adapter(publish="python ./tools/send.py"), tr=lambda P: base(P))
make("d_bash_cat_is_not_a_read", ex(DENY, has=["3 of 3 sources not opened"]), cmd="python send.py",
     tr=lambda P: base(P).bash("cat " + P + "/" + PLAN).bash("head -c 100 " + P + "/" + PA))
make("d_same_names_other_folder", ex(DENY, has=["3 of 3 sources not opened"]), cmd="python send.py",
     tr=lambda P: base(P).read(P + "/other/plan.pdf").read(P + "/other/a.jpg").read(P + "/other/b.jpg"))
make("d_summary_marker_reads_before", ex(DENY, has=["3 of 3 sources not opened since the last compaction"]), cmd="python send.py",
     tr=lambda P: reads_all(base(P, boundary=False), P).summary().say("Continuing."))
make("d_last_boundary_wins", ex(DENY, has=["3 of 3 sources not opened since the last compaction"]), cmd="python send.py",
     tr=lambda P: reads_all(base(P), P).say("Again.").boundary().say("Continuing."))
make("d_cp1252_stdin", ex(DENY, has=["sources not opened"]), cmd="echo \u00c1 \u4e2d\u6587 && python send.py", tr=lambda P: base(P), pyenc="cp1252")
make("d_project_dir_from_env", ex(DENY, has=["3 of 3 sources not opened"]), cmd="python send.py", tr=lambda P: base(P), cwd="other", env=True)
make("d_rules_come_first", ex(DENY, prefix="bash-guard: sudo", has=["run it yourself"]), cmd="sudo python send.py", tr=lambda P: reads_all(base(P), P))
make("d_big_2mb_one_unopened", ex(DENY, has=["2 of 3 sources not opened"]), cmd="python send.py",
     tr=lambda P: base(P).junk(1000, 1000, mention=True).read(P + "/" + PLAN).junk(1000, 1000))
if MSYS:
    make("d_cwd_in_msys_form", ex(DENY, has=["3 of 3 sources not opened"]), cmd="python send.py", tr=lambda P: base(P), cwd="msys")

# ================= allow
make("a_all_opened_after_boundary", ex(ALLOW), cmd="python send.py --to client", tr=lambda P: reads_all(base(P), P))
make("a_no_boundary_all_opened", ex(ALLOW), cmd="python send.py", tr=lambda P: reads_all(base(P, boundary=False), P))
make("a_summary_marker_reads_after", ex(ALLOW), cmd="python send.py", tr=lambda P: reads_all(base(P, boundary=False).summary().say("Continuing."), P))
make("a_last_boundary_reads_after", ex(ALLOW), cmd="python send.py", tr=lambda P: reads_all(base(P).boundary().say("Again."), P))
make("a_backslash_paths_in_reads", ex(ALLOW), cmd="python send.py",
     tr=lambda P: base(P).read((P + "/" + PLAN).replace("/", "\\")).read((P + "/" + PA).replace("/", "\\")).read((P + "/" + PB).replace("/", "\\")))
make("a_read_with_offset_and_limit", ex(ALLOW), cmd="python send.py", tr=lambda P: base(P).read(P + "/" + PLAN, offset=1, limit=20).read(P + "/" + PA).read(P + "/" + PB))
make("a_absolute_literal_sources", ex(ALLOW), cmd="python send.py",
     adp=lambda P: adapter(sources=", ".join(P + "/" + f for f in FILES)), tr=lambda P: reads_all(base(P), P))   # absolute and existing, each Read
make("a_heredoc_data_body", ex(ALLOW), cmd="cat > notes.txt <<'EOF'\npython send.py\nEOF\n", tr=lambda P: base(P))
make("a_echo_of_the_command", ex(ALLOW), cmd='echo "python send.py"', tr=lambda P: base(P))
make("a_longer_word", ex(ALLOW), cmd="python send.pyc", tr=lambda P: base(P))
make("a_other_script", ex(ALLOW), cmd="python other.py && git status", tr=lambda P: base(P))
make("a_unrelated_command", ex(ALLOW), cmd="ls -la", tr=lambda P: base(P))
make("a_no_publish_keys", ex(ALLOW), cmd="python send.py", adp=adapter(publish=None, tools=None), tr=lambda P: base(P))
make("a_no_sources", ex(ALLOW), cmd="python send.py", adp=adapter(sources=None), tr=lambda P: base(P))
make("a_empty_sources_value", ex(ALLOW), cmd="python send.py", adp=adapter(sources=" , "), tr=lambda P: base(P))
make("a_no_adapter", ex(ALLOW), cmd="python send.py", noadp=True, tr=lambda P: base(P))
make("a_tool_not_listed", ex(ALLOW), tool="mcp__demo__list_files", tr=lambda P: base(P))
make("a_tool_in_matcher_not_listed", ex(ALLOW), tool="mcp__demo__send_note", tr=lambda P: base(P))
make("a_tool_all_opened", ex(ALLOW), tool="mcp__demo__file_upload", tr=lambda P: reads_all(base(P), P))
make("a_other_tool", ex(ALLOW), tool="Read", tr=lambda P: base(P))
# 1.0.4: at Strict an event that cannot be read is denied (light lets it through; run.sh gb item 10)
make("d_bad_stdin_strict", ex(DENY, prefix="bash-guard: the event could not be read"), raw="{not json")
make("d_empty_stdin_strict", ex(DENY, prefix="bash-guard: the event could not be read"), raw="")
make("d_json_not_an_object_strict", ex(DENY, prefix="bash-guard: the event could not be read"), raw="[1, 2]")
make("a_corrupt_transcript_line", ex(ALLOW), cmd="python send.py",
     tr=lambda P: reads_all(base(P), P).raw('{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read" BROKEN').say("Fine."))
make("a_first_sources_line_wins", ex(ALLOW), cmd="python send.py",
     adp="---\nsources: jobs/demo/plan.pdf\npublish: python send.py\n---\nsources: jobs/demo/photos/*.jpg\n", tr=lambda P: base(P).read(P + "/" + PLAN))
make("a_keys_in_the_body", ex(ALLOW), cmd="python send.py", adp=adapter(front=False), tr=lambda P: reads_all(base(P), P))
make("a_crlf_adapter", ex(ALLOW), cmd="python send.py", adp=adapter(eol="\r\n"), tr=lambda P: reads_all(base(P), P))
make("a_exactly_200_files", ex(ALLOW), cmd="python send.py", adp=adapter(sources="big/*.txt"), files=[], nfiles=("big", 200),
     tr=lambda P: reads_many(base(P), P, "big", 200))
make("a_big_2mb", ex(ALLOW), cmd="python send.py", tr=lambda P: reads_all(base(P).junk(1000, 1000, mention=True), P).junk(1000, 1000))
make("a_replay_second_call", ex(ALLOW), cmd="python send.py", tr=lambda P: reads_all(base(P).bash("python send.py"), P).say("Read them; sending again."))
make("a_env_dir_beats_cwd", ex(ALLOW), cmd="python send.py", tr=lambda P: reads_all(base(P), P), cwd="other", env=True)
if MSYS:
    make("a_cwd_in_msys_form", ex(ALLOW), cmd="python send.py", tr=lambda P: reads_all(base(P), P), cwd="msys")

# ================= F1b review fixes
SRC = "sources not opened"
# 1 + 2: a script word is matched by the end of its path; the command word by its base name; the python family is one name
for nm, cm in (("abs_drive_path", "python C:/work/send.py"), ("abs_backslash_path", 'python "C:\\work\\send.py"'), ("abs_posix_path", "python /home/u/proj/send.py"),
               ("dotdot_path", "python ../send.py"), ("dot_path", "python ./send.py"), ("relative_dir_path", "python tools/send.py"),
               ("path_case_insensitive", "python C:/Work/SEND.PY"), ("python3", "python3 send.py"), ("python3_minor", "python3.12 send.py"),
               ("py_launcher", "py -3 send.py"), ("python_exe_path", "C:/Python313/python.exe send.py"),
               ("python_exe_quoted", '"C:\\Python313\\python.exe" send.py'), ("python_option_then_abs_path", "python -u C:/work/send.py --to client"),
               ("git_abs_path", "/usr/bin/git push"), ("git_exe", "git.exe push"), ("git_exe_windows_path", '"C:\\Program Files\\Git\\cmd\\git.exe" -C dir push'),
               ("wrapped_abs_path", "timeout 60 /usr/bin/python3 /home/u/proj/send.py")):
    make("d_match_" + nm, ex(DENY, has=[SRC]), cmd=cm, tr=lambda P: base(P))
make("d_match_pattern_dir_path", ex(DENY, has=[SRC]), cmd='python "C:\\p\\tools\\send.py"', adp=adapter(publish="python tools/send.py"), tr=lambda P: base(P))
make("d_match_pattern_dir_path_posix", ex(DENY, has=[SRC]), cmd="python /home/u/tools/send.py", adp=adapter(publish="python tools/send.py"), tr=lambda P: base(P))
make("d_match_pattern_python3_head", ex(DENY, has=[SRC]), cmd="python send.py", adp=adapter(publish="python3 send.py"), tr=lambda P: base(P))
make("d_match_pattern_py_head", ex(DENY, has=[SRC]), cmd="python3.11 C:/work/send.py", adp=adapter(publish="py send.py"), tr=lambda P: base(P))
make("d_match_pattern_git_exe_head", ex(DENY, has=[SRC]), cmd="git push", adp=adapter(publish="git.exe push"), tr=lambda P: base(P))
# one letter as the first part of a path is a drive: /c/proj/send.py and C:/proj/send.py are the same file, whichever side holds which spelling
make("d_match_msys_drive_command_drive_pattern", ex(DENY, has=[SRC]), cmd="python /c/proj/send.py", adp=adapter(publish="python C:/proj/send.py"), tr=lambda P: base(P))
make("d_match_msys_drive_command_backslash_pattern", ex(DENY, has=[SRC]), cmd='python "\\c\\proj\\send.py"', adp=adapter(publish="python C:/proj/send.py"), tr=lambda P: base(P))
make("d_match_drive_command_msys_pattern", ex(DENY, has=[SRC]), cmd="python C:/proj/send.py", adp=adapter(publish="python /c/proj/send.py"), tr=lambda P: base(P))
make("d_match_backslash_drive_command_msys_pattern", ex(DENY, has=[SRC]), cmd='python "C:\\proj\\send.py"', adp=adapter(publish="python /c/proj/send.py"), tr=lambda P: base(P))
make("d_match_msys_drive_upper_letter", ex(DENY, has=[SRC]), cmd="python /C/proj/send.py", adp=adapter(publish="python c:/proj/send.py"), tr=lambda P: base(P))
make("d_match_posix_dir_pattern_for_a_posix_dir", ex(DENY, has=[SRC]), cmd="python /a/proj/send.py", adp=adapter(publish="python a/proj/send.py"), tr=lambda P: base(P))
make("a_match_two_letter_dir_is_not_a_drive", ex(ALLOW), cmd="python /cc/proj/send.py", adp=adapter(publish="python C:/proj/send.py"), tr=lambda P: base(P))
make("a_match_two_letter_dir_is_not_a_drive_reverse", ex(ALLOW), cmd="python C:/proj/send.py", adp=adapter(publish="python /cc/proj/send.py"), tr=lambda P: base(P))
make("a_match_other_drive", ex(ALLOW), cmd="python /d/proj/send.py", adp=adapter(publish="python C:/proj/send.py"), tr=lambda P: base(P))
make("d_match_all_opened_still_allows", ex(ALLOW), cmd="python C:/work/send.py", tr=lambda P: reads_all(base(P), P))
# allow: other scripts, other names, other families
for nm, cm in (("other_script", "python other.py"), ("other_script_deeper", "python tools/other/send2.py"), ("other_script_abs", "python C:/work/other.py"),
               ("longer_name_abs", "python /home/u/proj/mysend.py"), ("git_pull", "git pull"), ("git_abs_pull", "/usr/bin/git pull"), ("git_exe_pull", "git.exe pull"),
               ("python3_other", "python3 other.py"), ("py_other", "py -3 other.py"), ("gitx", "gitx push"), ("node_is_not_python", "node send.py"),
               ("python_head_only_as_a_word", "echo python send.py"), ("send_as_a_directory", "python send.py/other.py")):
    make("a_match_" + nm, ex(ALLOW), cmd=cm, tr=lambda P: base(P))
make("a_match_pattern_dir_path_other_dir", ex(ALLOW), cmd="python C:/p/send.py", adp=adapter(publish="python tools/send.py"), tr=lambda P: base(P))
make("a_match_pattern_dir_path_longer_dir", ex(ALLOW), cmd="python xtools/send.py", adp=adapter(publish="python tools/send.py"), tr=lambda P: base(P))
make("a_match_pattern_dir_path_bare_name", ex(ALLOW), cmd="python send.py", adp=adapter(publish="python tools/send.py"), tr=lambda P: base(P))
make("a_match_pattern_python3_head_other", ex(ALLOW), cmd="python other.py", adp=adapter(publish="python3 send.py"), tr=lambda P: base(P))
# 5: matcher gaps
for nm, cm in (("dquote_subst", 'echo "$(python send.py)"'), ("dquote_subst_text_around", 'echo "done: $(python send.py) ok"'),
               ("backtick", "echo `python send.py`"), ("dquote_backtick", 'echo "went `python send.py` ok"'),
               ("subst_nested", 'echo "$(echo "$(python send.py)")"'), ("subst_in_bash_c", "bash -c 'echo \"$(python send.py)\"'"),
               ("subst_assignment", 'X="$(git push)"'), ("subst_with_inner_quote", 'echo "$(echo \')\'; python send.py)"'),
               ("subst_after_apostrophe_in_dquotes", 'echo "it\'s $(python send.py)"'),
               ("winpty", "winpty python send.py"), ("winpty_option", "winpty -Xallow-non-tty python send.py"),
               ("ksh_c", "ksh -c 'python send.py'"), ("bash_c_dashdash", "bash -c -- 'python send.py'"), ("bash_lc_dashdash", 'bash -lc -- "python send.py"'),
               ("xargs_i", "echo x | xargs -i python send.py"), ("xargs_l", "echo x | xargs -l python send.py"), ("xargs_i_attached", "echo x | xargs -i{} python send.py"),
               ("xargs_I_valued", "echo x | xargs -I % python send.py")):
    make("d_gap_" + nm, ex(DENY, has=[SRC]), cmd=cm, tr=lambda P: base(P))
for nm, cm in (("dquote_subst_other", 'echo "$(python other.py)"'), ("backtick_other", "echo `ls`"), ("dquote_subst_pull", 'echo "$(git pull)"'),
               ("subst_text_only", 'echo "python send.py is $(date)"'), ("winpty_other", "winpty python other.py"),
               ("xargs_i_other", "echo x | xargs -i python other.py"), ("xargs_l_other", "echo x | xargs -l python other.py")):
    make("a_gap_" + nm, ex(ALLOW), cmd=cm, tr=lambda P: base(P))
# (round G: a string run by another shell is not read into, so with the sources unopened these two no-publish commands count as a send)
make("d_gap_ksh_c_other_complex", ex(DENY, has=cx("a nested shell string")), cmd="ksh -c 'python other.py'", tr=lambda P: base(P))
make("d_gap_bash_c_dashdash_other_complex", ex(DENY, has=cx("a nested shell string")), cmd="bash -c -- 'python other.py'", tr=lambda P: base(P))
make("a_gap_subst_all_opened", ex(ALLOW), cmd='echo "$(python send.py)"', tr=lambda P: reads_all(base(P), P))
# a quoted-delimiter heredoc inside $( … ) is text, not commands (Claude Code's own commit and PR form); one a shell runs still is code
EOFQ = "<<'EOF'"
COMMIT = 'git commit -m "$(cat ' + EOFQ + '\n%s\n\nCo-Authored-By: Test <t@example.com>\nEOF\n)"'
PRBODY = 'gh pr create --title "demo" --body "$(cat ' + EOFQ + '\n## Summary\n%s\n\n## Test plan\n- ran it\nEOF\n)"'
for nm, cm in (("commit_line_is_the_publish_command", COMMIT % "fix the parser\ngit push\nand more"),
               ("commit_backtick_span_names_the_script", COMMIT % "run `python send.py` after the build"),
               ("commit_apostrophes_and_parentheses", COMMIT % "don't (really) break it, 1) then\ngit push\nit's `python send.py` fine"),
               ("pr_body_line_is_the_publish_command", PRBODY % "- git push\ngit push origin main"),
               ("pr_body_backtick_span", PRBODY % "- `python send.py` stays manual")):
    make("a_heredoc_text_" + nm, ex(ALLOW), cmd=cm, tr=lambda P: base(P))
# an UNQUOTED heredoc still substitutes $( … ) and backticks in its body lines (strip_heredocs removes the body either way); plain lines stay data
EOFU, EOFQ2, EOFB = "<<EOF", '<<"EOF"', "<<\\EOF"
COMMITU = 'git commit -m "$(cat <<EOF\n%s\nEOF\n)"'
for nm, cm in (("commit_dollar_paren", COMMITU % "$(python send.py)"), ("commit_backticks", COMMITU % "`python send.py`"),
               ("commit_text_around", COMMITU % "notes\nrun $(git push) now\nmore"), ("commit_single_quotes_do_not_protect", COMMITU % "'$(python send.py)'"),
               ("top_level_dollar_paren", "cat " + EOFU + "\n$(python send.py)\nEOF"), ("top_level_backticks", "cat " + EOFU + "\n`python send.py`\nEOF\n"),
               ("top_level_dash_tab_terminator", "cat <<-EOF\n\t$(git push)\n\tEOF\n"), ("top_level_other_publish_command", "cat " + EOFU + "\nx $(git push origin main) y\nEOF"),
               ("pr_body", 'gh pr create --body "$(cat ' + EOFU + '\n- `python send.py`\nEOF\n)"'),
               ("nested_in_a_bash_c", "bash -c 'echo \"$(cat " + EOFU + "\n$(python send.py)\nEOF\n)\"'"),
               ("after_other_text", "echo start; cat " + EOFU + " > out.txt\nline\n$(python send.py)\nEOF\necho end")):
    make("d_unquoted_heredoc_" + nm, ex(DENY, has=[SRC]), cmd=cm, tr=lambda P: base(P))
for nm, cm in (("quoted_single", "cat <<'EOF'\n$(python send.py)\nEOF"), ("quoted_double", "cat " + EOFQ2 + "\n$(python send.py)\nEOF"),
               ("backslashed", "cat " + EOFB + "\n$(python send.py)\nEOF"), ("quoted_single_backticks", "cat <<'EOF'\n`python send.py`\nEOF\n"),
               ("commit_quoted_single", COMMIT % "$(python send.py)"), ("commit_quoted_double", 'git commit -m "$(cat ' + EOFQ2 + '\n$(python send.py)\nEOF\n)"'),
               ("commit_backslashed", 'git commit -m "$(cat ' + EOFB + '\n$(python send.py)\nEOF\n)"'),
               ("plain_line", "cat " + EOFU + "\npython send.py\nEOF"), ("plain_lines_in_a_commit", COMMITU % "run python send.py\ngit push"),
               ("dash_plain_line", "cat <<-EOF\n\tpython send.py\n\tEOF\n"),
               ("escaped_dollar_paren", "cat " + EOFU + "\n\\$(python send.py)\nEOF"), ("escaped_backtick", "cat " + EOFU + "\n\\`python send.py\\`\nEOF"),
               ("other_substitution", "cat " + EOFU + "\nnow $(date) and `hostname`\nEOF")):
    make("a_unquoted_heredoc_" + nm, ex(ALLOW), cmd=cm, tr=lambda P: base(P))
for nm, cm in (("plain_subst_still_denies", 'echo "$(python send.py)"'),
               ("shell_heredoc_in_subst", 'echo "$(bash ' + EOFQ + '\npython send.py\nEOF\n)"'),
               ("command_after_the_heredoc_in_subst", 'echo "$(cat ' + EOFQ + '\ntext\nEOF\npython send.py)"'),
               ("commit_then_a_real_publish", COMMIT % "fix the parser" + " && git push"),
               ("commit_with_subst_publish_in_the_message_command", 'git commit -m "$(python send.py)"'),
               ("pr_then_a_real_publish", PRBODY % "- text" + "; python send.py")):
    make("d_heredoc_text_" + nm, ex(DENY, has=[SRC]), cmd=cm, tr=lambda P: base(P))

# 3: brackets in the project path are only a name; a relative source with wildcard characters that is a literal file is that file
BR = "3 of 3 sources not opened since the last compaction"
for pj in ("p[a]x", "[1]p", "p[!x]"):
    make("a_bracket_project_" + pj.replace("[", "L").replace("]", "R").replace("!", "N"), ex(ALLOW), cmd="python send.py", proj=pj, tr=lambda P: reads_all(base(P), P))
    make("d_bracket_project_" + pj.replace("[", "L").replace("]", "R").replace("!", "N"),
         ex(DENY, has=[BR, "jobs/demo/plan.pdf, jobs/demo/photos/a.jpg, jobs/demo/photos/b.jpg."], no=["matches no file"]), cmd="python send.py", proj=pj, tr=lambda P: base(P))
make("d_bracket_project_two_of_three", ex(DENY, has=["2 of 3 sources not opened", "jobs/demo/photos/a.jpg, jobs/demo/photos/b.jpg."], no=["matches no file", "jobs/demo/plan.pdf"]),
     cmd="python send.py", proj="p[a]x", tr=lambda P: base(P).read(P + "/" + PLAN))
make("d_bracket_project_env_dir", ex(DENY, has=[BR], no=["matches no file"]), cmd="python send.py", proj="p[a]x", tr=lambda P: base(P), cwd="other", env=True)
make("d_bracket_project_missing_glob_still_says_so", ex(DENY, has=["source pattern matches no file: jobs/demo/nothing/*.png"]), cmd="python send.py",
     proj="p[a]x", adp=adapter(sources="jobs/demo/nothing/*.png"), tr=lambda P: base(P))
LIT = ["jobs/demo/plan.pdf", "jobs/demo/photo[1].jpg"]
make("a_literal_bracket_file", ex(ALLOW), cmd="python send.py", adp=adapter(sources=", ".join(LIT)), files=LIT,
     tr=lambda P: base(P).read(P + "/" + LIT[0]).read(P + "/" + LIT[1]))
make("d_literal_bracket_file_unread", ex(DENY, has=["1 of 2 sources not opened", "jobs/demo/photo[1].jpg."], no=["matches no file"]), cmd="python send.py",
     adp=adapter(sources=", ".join(LIT)), files=LIT, tr=lambda P: base(P).read(P + "/" + LIT[0]))
make("d_literal_bracket_file_missing", ex(DENY, has=["source pattern matches no file: jobs/demo/photo[2].jpg."]), cmd="python send.py",
     adp=adapter(sources="jobs/demo/photo[2].jpg"), files=LIT, tr=lambda P: base(P))
# a file named like the pattern is a source beside whatever the wildcards match (lit[1].pdf is not hidden by lit1.pdf)
BOTH = ["lit[1].pdf", "lit1.pdf"]
make("d_literal_and_wildcard_match_both_required", ex(DENY, has=["2 of 2 sources not opened", "lit1.pdf", "lit[1].pdf"]), cmd="python send.py",
     adp=adapter(sources="lit[1].pdf"), files=BOTH, tr=lambda P: base(P))
make("d_literal_opened_wildcard_match_not", ex(DENY, has=["1 of 2 sources not opened", "lit1.pdf."], no=["lit[1].pdf"]), cmd="python send.py",
     adp=adapter(sources="lit[1].pdf"), files=BOTH, tr=lambda P: base(P).read(P + "/lit[1].pdf"))
make("d_wildcard_match_opened_literal_not", ex(DENY, has=["1 of 2 sources not opened", "lit[1].pdf."], no=["lit1.pdf"]), cmd="python send.py",
     adp=adapter(sources="lit[1].pdf"), files=BOTH, tr=lambda P: base(P).read(P + "/lit1.pdf"))
make("a_literal_and_wildcard_match_both_opened", ex(ALLOW), cmd="python send.py", adp=adapter(sources="lit[1].pdf"), files=BOTH,
     tr=lambda P: base(P).read(P + "/lit[1].pdf").read(P + "/lit1.pdf"))
make("d_only_the_wildcard_match_exists", ex(DENY, has=["1 of 1 sources not opened", "lit1.pdf."]), cmd="python send.py",
     adp=adapter(sources="lit[1].pdf"), files=["lit1.pdf"], tr=lambda P: base(P))
make("d_only_the_literal_exists", ex(DENY, has=["1 of 1 sources not opened", "lit[1].pdf."], no=["matches no file"]), cmd="python send.py",
     adp=adapter(sources="lit[1].pdf"), files=["lit[1].pdf"], tr=lambda P: base(P))
make("a_glob_class_still_a_glob", ex(ALLOW), cmd="python send.py", adp=adapter(sources="jobs/demo/photos/[ab].jpg"), tr=lambda P: reads_all(base(P), P))
make("a_glob_skips_hidden_names", ex(ALLOW), cmd="python send.py", files=FILES + ["jobs/demo/photos/.h.jpg"], tr=lambda P: reads_all(base(P), P))
make("d_glob_dot_pattern_reaches_hidden_names", ex(DENY, has=["1 of 1 sources not opened", "jobs/demo/photos/.h.jpg."]), cmd="python send.py",
     adp=adapter(sources="jobs/demo/photos/.*.jpg"), files=FILES + ["jobs/demo/photos/.h.jpg"], tr=lambda P: base(P))
make("a_glob_double_star_finds_the_nested_file", ex(ALLOW), cmd="python send.py", adp=adapter(sources="jobs/**/b.jpg"), tr=lambda P: reads_all(base(P), P))
make("d_glob_double_star_finds_the_nested_file", ex(DENY, has=["1 of 1 sources not opened", "jobs/demo/photos/b.jpg."], no=["matches no file"]), cmd="python send.py",
     adp=adapter(sources="jobs/**/b.jpg"), tr=lambda P: base(P).read(P + "/" + PA))
DEEP = FILES + ["jobs/x.jpg", "jobs/demo/y.jpg"]
make("d_glob_double_star_several_depths", ex(DENY, has=["4 of 4 sources not opened", "jobs/demo/photos/a.jpg, jobs/demo/photos/b.jpg, jobs/demo/y.jpg, jobs/x.jpg."]),
     cmd="python send.py", adp=adapter(sources="jobs/**/*.jpg"), files=DEEP, tr=lambda P: base(P))
make("a_glob_double_star_several_depths_opened", ex(ALLOW), cmd="python send.py", adp=adapter(sources="jobs/**/*.jpg"), files=DEEP,
     tr=lambda P: base(P).read(P + "/jobs/x.jpg").read(P + "/jobs/demo/y.jpg").read(P + "/" + PA).read(P + "/" + PB))
make("d_glob_double_star_zero_levels_counts", ex(DENY, has=["1 of 2 sources not opened", "jobs/x.jpg."]), cmd="python send.py",
     adp=adapter(sources="jobs/**/x.jpg, jobs/**/a.jpg"), files=DEEP, tr=lambda P: base(P).read(P + "/" + PA))
make("a_glob_double_star_skips_hidden_folders", ex(ALLOW), cmd="python send.py", adp=adapter(sources="jobs/**/*.jpg"), files=FILES + ["jobs/.hid/z.jpg"],
     tr=lambda P: base(P).read(P + "/" + PA).read(P + "/" + PB))
make("d_glob_double_star_last_names_every_file", ex(DENY, has=["4 of 4 sources not opened", "jobs/demo/photos/a.jpg, jobs/demo/photos/b.jpg, jobs/demo/plan.pdf, jobs/x.jpg."]),
     cmd="python send.py", adp=adapter(sources="jobs/**"), files=FILES + ["jobs/x.jpg"], tr=lambda P: base(P))
make("d_glob_double_star_one_level_matches", ex(DENY, has=["1 of 1 sources not opened", "jobs/demo/plan.pdf."]), cmd="python send.py",
     adp=adapter(sources="jobs/**/plan.pdf"), tr=lambda P: base(P))
make("d_glob_dir_is_not_a_file", ex(DENY, has=["source pattern matches no file: jobs/demo/photos."]), cmd="python send.py",
     adp=adapter(sources="jobs/demo/photos"), tr=lambda P: reads_all(base(P), P))

# 4: a link on a relative source is refused, never followed; a link elsewhere in the project is not on the path and is no business of the gate
def linkmsg(pat, link):
    return pat + " passes through a link (" + link + "); sources must be plain local files. The owner fixes sources: in .claude/smartuse.local.md. Nothing was sent."


def reads_and(P, *extra):
    t = reads_all(base(P), P)
    for e in extra:
        t.read(P + "/" + e)
    return t


make("d_link_source_file", ex(DENY, has=[linkmsg("jobs/demo/link.pdf", "jobs/demo/link.pdf")], no=["not opened"]), cmd="python send.py",
     adp=adapter(sources="jobs/demo/link.pdf"), links=[("jobs/demo/link.pdf", "jobs/demo/plan.pdf", "file")], tr=lambda P: reads_and(P, "jobs/demo/link.pdf"))
make("d_link_source_folder", ex(DENY, has=[linkmsg("jobs/linked/plan.pdf", "jobs/linked")], no=["not opened"]), cmd="python send.py",
     adp=adapter(sources="jobs/linked/plan.pdf"), links=[("jobs/linked", "jobs/demo", "dir")], tr=lambda P: reads_and(P, "jobs/linked/plan.pdf"))
make("d_link_folder_matched_by_a_wildcard", ex(DENY, has=[linkmsg("jobs/*/plan.pdf", "jobs/linked")], no=["not opened"]), cmd="python send.py",
     adp=adapter(sources="jobs/*/plan.pdf"), links=[("jobs/linked", "jobs/demo", "dir")], tr=lambda P: reads_all(base(P), P))
make("d_link_file_matched_by_a_wildcard", ex(DENY, has=[linkmsg("jobs/demo/photos/*.jpg", "jobs/demo/photos/c.jpg")], no=["not opened"]), cmd="python send.py",
     adp=adapter(sources="jobs/demo/photos/*.jpg"), links=[("jobs/demo/photos/c.jpg", "jobs/demo/photos/a.jpg", "file")], tr=lambda P: reads_all(base(P), P))
make("d_link_source_file_tool", ex(DENY, has=[linkmsg("jobs/demo/link.pdf", "jobs/demo/link.pdf")]), tool="mcp__demo__file_upload",
     adp=adapter(sources="jobs/demo/link.pdf"), links=[("jobs/demo/link.pdf", "jobs/demo/plan.pdf", "file")], tr=lambda P: reads_all(base(P), P))
make("d_link_after_a_local_source", ex(DENY, has=[linkmsg("jobs/linked/a.jpg", "jobs/linked")]), cmd="python send.py",
     adp=adapter(sources="jobs/demo/plan.pdf, jobs/linked/a.jpg"), links=[("jobs/linked", "jobs/demo/photos", "dir")], tr=lambda P: reads_all(base(P), P))
make("d_junction_source_folder", ex(DENY, has=[linkmsg("jobs/jn/photos/*.jpg", "jobs/jn")], no=["not opened"]), cmd="python send.py",
     adp=adapter(sources="jobs/jn/photos/*.jpg"), links=[("jobs/jn", "jobs/demo", "junction")], tr=lambda P: reads_all(base(P), P))
make("d_junction_matched_by_a_wildcard", ex(DENY, has=[linkmsg("jobs/*/photos/*.jpg", "jobs/jn")], no=["not opened"]), cmd="python send.py",
     adp=adapter(sources="jobs/*/photos/*.jpg"), links=[("jobs/jn", "jobs/demo", "junction")], tr=lambda P: reads_all(base(P), P))
make("d_link_folder_under_double_star", ex(DENY, has=[linkmsg("jobs/**/b.jpg", "jobs/demo/linked")], no=["not opened"]), cmd="python send.py",
     adp=adapter(sources="jobs/**/b.jpg"), links=[("jobs/demo/linked", "jobs/demo/photos", "dir")], tr=lambda P: reads_all(base(P), P))
make("d_link_file_under_double_star", ex(DENY, has=[linkmsg("jobs/**/*.jpg", "jobs/demo/photos/c.jpg")], no=["not opened"]), cmd="python send.py",
     adp=adapter(sources="jobs/**/*.jpg"), links=[("jobs/demo/photos/c.jpg", "jobs/demo/photos/a.jpg", "file")], tr=lambda P: reads_all(base(P), P))
make("d_junction_under_double_star", ex(DENY, has=[linkmsg("jobs/**/b.jpg", "jobs/demo/jn")], no=["not opened"]), cmd="python send.py",
     adp=adapter(sources="jobs/**/b.jpg"), links=[("jobs/demo/jn", "jobs/demo/photos", "junction")], tr=lambda P: reads_all(base(P), P))
make("d_link_folder_under_trailing_double_star", ex(DENY, has=[linkmsg("jobs/**", "jobs/linked")], no=["not opened"]), cmd="python send.py",
     adp=adapter(sources="jobs/**"), links=[("jobs/linked", "jobs/demo", "dir")], tr=lambda P: reads_all(base(P), P))
make("a_link_outside_the_double_star_tree", ex(ALLOW), cmd="python send.py", adp=adapter(sources="jobs/**/b.jpg"), links=[("other/l", "jobs/demo", "dir")],
     tr=lambda P: reads_all(base(P), P))
make("a_link_elsewhere_in_the_project", ex(ALLOW), cmd="python send.py", links=[("other/l", "jobs/demo", "dir"), ("other/f", "jobs/demo/plan.pdf", "file")],
     tr=lambda P: reads_all(base(P), P))
make("a_junction_elsewhere_in_the_project", ex(ALLOW), cmd="python send.py", links=[("other/j", "jobs/demo", "junction")], tr=lambda P: reads_all(base(P), P))
make("a_link_no_publish_is_no_business", ex(ALLOW), cmd="python other.py", adp=adapter(sources="jobs/demo/link.pdf"),
     links=[("jobs/demo/link.pdf", "jobs/demo/plan.pdf", "file")], tr=lambda P: base(P))
# an absolute source is owner-written and taken literally: a link on its path IS followed (documented in the guard)
make("a_absolute_source_through_a_link_is_followed", ex(ALLOW), cmd="python send.py", adp=lambda P: adapter(sources=P + "/jobs/linked/plan.pdf"),
     links=[("jobs/linked", "jobs/demo", "dir")], tr=lambda P: base(P).read(P + "/jobs/linked/plan.pdf"))
# the automount trees are network paths whatever their spelling
for nm, val in (("net_tree", "/net/192.0.2.7/x"), ("network_tree", "/Network/x"), ("net_upper", "/NET/192.0.2.7/x"), ("network_lower", "/network/x/y.pdf"),
                ("net_backslashes_after_slash", "/net\\192.0.2.7\\x"), ("net_through_dotdot", "/xx/../net/192.0.2.7/s/a.pdf"),
                ("network_through_dot", "/./Network/x/a.pdf"), ("net_through_dotdot_backslash", "/x\\..\\NET\\192.0.2.7\\s\\a.pdf"),
                ("net_bare_folder_through_dotdot", "/xx/../net")):
    make("d_not_plain_" + nm, ex(DENY, has=[val + NET], max=5), cmd="python send.py", adp=adapter(sources=val), tr=lambda P: base(P))
make("d_net_lookalike_is_a_plain_path", ex(DENY, has=["source pattern matches no file: /netflix/x.pdf."], max=5), cmd="python send.py",
     adp=adapter(sources="/netflix/x.pdf"), tr=lambda P: base(P))
make("d_netx_is_a_plain_path", ex(DENY, has=["source pattern matches no file: /netx/a.pdf."], max=5), cmd="python send.py",
     adp=adapter(sources="/netx/a.pdf"), tr=lambda P: base(P))
make("d_netx_through_dotdot_is_a_plain_path", ex(DENY, has=["source pattern matches no file: /xx/../netx/a.pdf."], max=5), cmd="python send.py",
     adp=adapter(sources="/xx/../netx/a.pdf"), tr=lambda P: base(P))
make("a_netx_no_publish", ex(ALLOW, max=5), cmd="python other.py", adp=adapter(sources="/netx/a.pdf"), tr=lambda P: base(P))
make("d_net_folder_inside_a_drive_is_a_plain_path", ex(DENY, has=["source pattern matches no file: C:/net/x.pdf."], max=5), cmd="python send.py",
     adp=adapter(sources="C:/net/x.pdf"), tr=lambda P: base(P))
make("a_net_path_no_publish", ex(ALLOW, max=5), cmd="python other.py", adp=adapter(sources="/net/192.0.2.7/x"), tr=lambda P: base(P))

# 6: a value echoed in a reason is cut at 200 characters, a whole reason at 2,000 (a 1 MB sources value; the unit checks are below)
X200 = "x" * 200
make("d_size_1mb_pattern", ex(DENY, has=["source pattern matches no file: " + X200 + "\u2026."], no=["x" * 201], maxlen=2000), cmd="python send.py",
     adp=adapter(sources="x" * 1000000), tr=lambda P: base(P))
make("d_size_long_glob_pattern", ex(DENY, has=["source pattern matches no file: " + "jobs/" + "y" * 195 + "\u2026."], no=["y" * 196], maxlen=2000), cmd="python send.py",
     adp=adapter(sources="jobs/" + "y" * 100000 + "*"), tr=lambda P: base(P))
make("d_size_1mb_not_plain", ex(DENY, has=["../" + "z" * 197 + "\u2026" + NET], no=["z" * 198], maxlen=2000, max=5), cmd="python send.py",
     adp=adapter(sources="../" + "z" * 1000000), tr=lambda P: base(P))
make("d_size_1mb_link", ex(DENY, has=[linkmsg("jobs/linked/" + "w" * 188 + "\u2026", "jobs/linked")], maxlen=2000), cmd="python send.py",
     adp=adapter(sources="jobs/linked/" + "w" * 1000000), links=[("jobs/linked", "jobs/demo", "dir")], tr=lambda P: base(P))
make("d_size_many_unopened_still_capped", ex(DENY, has=["12 of 12 sources not opened"], maxlen=2000), cmd="python send.py",
     adp=adapter(sources="many/*.txt"), files=[], nfiles=("many", 12), tr=lambda P: base(P))

# --- review fixes (round 7). M1: a pattern whose FIRST word is a wrapper the guard skips (uv, poetry, hatch, pdm, rye, pipx, wsl,
# start, setsid, busybox, Start-Process, saps) still matches: the pattern is tried from every wrapper position of a statement, not only
# from the command word after the wrappers. Other uses of the same runner stay allowed.
WPUB = "uv publish, poetry publish, hatch publish, pdm publish, rye publish, pipx run twine upload, wsl ./deploy.sh, start deploy.bat, setsid ./ship.sh, busybox sh ship.sh, Start-Process ./go.ps1, saps ./go2.ps1"
for nm, cm in (("uv", "uv publish dist/*"), ("poetry", "poetry publish --build"), ("hatch", "hatch publish"), ("pdm", "pdm publish"), ("rye", "rye publish"),
               ("pipx", "pipx run twine upload dist/*"), ("wsl", "wsl ./deploy.sh"), ("start", "start deploy.bat"), ("setsid", "setsid ./ship.sh"),
               ("busybox", "busybox sh ship.sh"), ("env_uv", "env A=1 uv publish"), ("timeout_uv", "timeout 60 uv publish dist/*"), ("var_uv", "A=1 uv publish"),
               ("compound_uv", "if true; then uv publish; fi"), ("startprocess", "Start-Process ./go.ps1"), ("saps", "saps ./go2.ps1"),
               ("nohup_poetry", "nohup poetry publish")):
    make("d_m1_" + nm, ex(DENY, has=["sources not opened"]), cmd=cm, adp=adapter(publish=WPUB), tr=lambda P: base(P))
    make("d_m1_ps_" + nm, ex(DENY, has=["sources not opened"]), adp=adapter(publish=WPUB), tr=lambda P: base(P), **PS(cm))
for nm, cm in (("uv_run_other", "uv run python other.py"), ("uv_pip", "uv pip list"), ("poetry_run", "poetry run pytest"), ("pipx_run_other", "pipx run black ."),
               ("wsl_other", "wsl ls"), ("start_other", "start other.bat"), ("hatch_build", "hatch build"), ("env_other", "env A=1 python other.py")):
    make("a_m1_" + nm, ex(ALLOW), cmd=cm, adp=adapter(publish=WPUB), tr=lambda P: base(P))
    if nm == "start_other":   # round K: a start word in PowerShell is tagged (its arguments are not read), so it counts as a send until the sources are opened
        make("d_m1_ps_" + nm + "_complex", ex(DENY, has=cx("Start-Process (its arguments are not read)")), adp=adapter(publish=WPUB), tr=lambda P: base(P), **PS(cm))
        make("a_m1_ps_" + nm + "_opened", ex(ALLOW), adp=adapter(publish=WPUB), tr=lambda P: reads_all(base(P), P), **PS(cm))
        continue
    make("a_m1_ps_" + nm, ex(ALLOW), adp=adapter(publish=WPUB), tr=lambda P: base(P), **PS(cm))
# M3: one PowerShell statement of 6,000 words that all match the pattern's first word, then a real publish: decided inside the hook's
# 10 s timeout (the time went quadratic: the words after every head match were scanned again)
make("d_m3_ps_many_heads", ex(DENY, has=["3 of 3 sources not opened"], max=9), tr=lambda P: base(P), **PS("Write-Output " + "git " * 6000 + "; git push"))
# 1.0.4: a text over RULES_TEXT_MAX (8,192 characters) is denied as too long to check, not read by the old rules (the next four cases are of that size)
make("d_m3_ps_many_heads_no_publish_too_long", ex(DENY, prefix="bash-guard: command too long to check", has=["too long to check"], max=9), tr=lambda P: base(P), **PS("Write-Output " + "git " * 6000))
make("d_m3_ps_start_process_many_heads", ex(DENY, has=["3 of 3 sources not opened"], max=9), tr=lambda P: base(P),
     **PS("Start-Process git -ArgumentList " + "git " * 6000 + " push"))
# M2: a quoted word that spans lines must not hide the lines inside it. (a) the cap: 17 heredocs read as code, an apostrophe in one body
# and another in a later one used to pair up and hide the publish line between them; (b) PowerShell: an apostrophe in a here-string
# and one in a comment, two here-strings that each hold one quote, an escaped quote; (c) a Bash quote that spans lines (a known limit)
CAP17 = "cat > a.md <<EOF\nit's data\nEOF\ngit push\ncat > b.md <<EOF\ndon't\nEOF\n" + "".join("cat > f%d.md <<EOF\nnote %d\nEOF\n" % (i, i) for i in range(15))
make("d_m2a_cap_apostrophes", ex(DENY, has=["3 of 3 sources not opened"]), cmd=CAP17, tr=lambda P: base(P))
make("d_m2a_cap_apostrophes_no_publish_complex", ex(DENY, has=cx("heredocs past the scan cap")), cmd=CAP17.replace("git push", "git status"), tr=lambda P: base(P))
make("d_m2b_herestring_apostrophes", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P),
     **PS('git commit -m @"\nFix the user\'s login\n"@\ngit push  # it\'s ready'))
make("a_m2b_herestring_apostrophes_no_publish", ex(ALLOW), tr=lambda P: base(P),
     **PS('git commit -m @"\nFix the user\'s login\n"@\ngit status  # it\'s ready'))
make("d_m2b_two_herestrings_one_quote_each", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P),
     **PS('$a = @"\nsize 5"\n"@\ngit push\n$n = @"\n"quoted\n"@'))
make("d_m2b_escaped_quotes", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS('Write-Host "a`""; git push; Write-Host "`"b"'))
# PowerShell reads the first part of this as ONE string (a backtick is literal inside single quotes and '' is a doubled quote: the string is
# a`'; git push; Write-Host ), and what trails it is not a valid statement, so PowerShell reports a parse error and runs nothing. The git
# push sits inside that string; the guard reads the same string and allows
# (round G: a PowerShell command with an escaped quote is too complex to read, so with the sources unopened these count as a send)
make("d_ps_single_quoted_string_holds_publish_text_complex", ex(DENY, has=cx("an escaped quote")), tr=lambda P: base(P), **PS("Write-Host 'a`''; git push; Write-Host '`'b'"))
# the valid twin that pins the rule: in 'a`''; git push' the doubled quote is one escaped quote, so PowerShell reads ONE string, a`'; git push
make("d_ps_single_quoted_doubled_quote_holds_publish_text_complex", ex(DENY, has=cx("an escaped quote")), tr=lambda P: base(P), **PS("Write-Host 'a`''; git push'"))
# F3: PowerShell's tokenizer reads U+2018..U+201B as single quotes and U+201C..U+201E as double quotes, mixed freely with the ASCII ones: a
# typographic quote closes an ASCII one, so the statement between two strings runs
CURLY = dict(ls="‘", rs="’", ld="“", rd="”", lw="‚", rw="‛", dl="„")
make("d_f3_curly_single_closes_ascii", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P),
     **PS("Write-Host 'a%(rs)s; git push; Write-Host %(ls)sb'" % CURLY))
make("d_f3_curly_double_closes_ascii", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P),
     **PS('Write-Host "a%(rd)s; git push; Write-Host %(ld)sb"' % CURLY))
make("d_f3_low9_and_reversed_single", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P),
     **PS("Write-Host '%(lw)s; git push; Write-Host %(rw)s'" % CURLY))
make("d_f3_low9_double", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P),
     **PS('Write-Host "%(dl)s; git push; Write-Host %(ld)s"' % CURLY))
make("d_f3_curly_then_publish_encoded", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P),
     **PS("pwsh -enc " + __import__("base64").b64encode(("Write-Host 'a%(rs)s; git push; Write-Host %(ls)sb'" % CURLY).encode("utf-16-le")).decode()))
# (round G: typographic quotes and dashes in a PowerShell command make it too complex to read: with the sources unopened these count as a send)
make("d_f3_curly_single_no_publish_complex", ex(DENY, has=cx("typographic quotes or dashes")), tr=lambda P: base(P), **PS("Write-Host 'a%(rs)s; git status; Write-Host %(ls)sb'" % CURLY))
make("d_f3_curly_double_no_publish_complex", ex(DENY, has=cx("typographic quotes or dashes")), tr=lambda P: base(P), **PS('Write-Host "a%(rd)s; git status; Write-Host %(ld)sb"' % CURLY))
make("d_f3_curly_string_no_command_complex", ex(DENY, has=cx("typographic quotes or dashes")), tr=lambda P: base(P), **PS("Write-Host %(ls)sit%(rs)ss fine%(rs)s" % CURLY))
make("d_f3_curly_double_quoted_publish_text_complex", ex(DENY, has=cx("typographic quotes or dashes")), tr=lambda P: base(P), **PS("Write-Host %(ld)sgit push%(rd)s" % CURLY))
make("d_f3_curly_single_quoted_publish_text_complex", ex(DENY, has=cx("typographic quotes or dashes")), tr=lambda P: base(P), **PS("Write-Host %(ls)sgit push%(rs)s" % CURLY))
make("d_f3_curly_double_quoted_then_publish", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS("Write-Host %(ld)sgit push%(rd)s; git push" % CURLY))
# a single quote that is never closed has nothing to pair with: it is dropped and the rest is read as it stands (the twin of the case above)
make("d_ps_unclosed_single_quote_then_publish", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS("Write-Host 'a; git push"))
make("d_m2b_escaped_quotes_no_publish_complex", ex(DENY, has=cx("an escaped quote")), tr=lambda P: base(P), **PS('Write-Host "a`""; git status; Write-Host "`"b"'))
# N1: inside a PowerShell single-quoted string a backtick is a plain character, so a backtick before the closing quote does not escape it:
# the string ends there and the statements after it run (dropping the pair re-paired the quotes and hid them). An escaped quote is dropped
# only outside single-quoted strings.
N1A = "git commit -m 'Fix `x`'; git push  # it's done"
N1B = "git commit -m 'Use `a`'; git push; git tag -m 'Tag `b`' v1"
make("d_n1_single_quoted_backtick_then_publish", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS(N1A))
make("d_n1_two_single_quoted_backticks_then_publish", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS(N1B))
make("d_n1_encoded", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS("pwsh -enc " + __import__("base64").b64encode(N1A.encode("utf-16-le")).decode()))
make("d_n1_single_quoted_backtick_no_publish_complex", ex(DENY, has=cx("an escaped quote")), tr=lambda P: base(P), **PS(N1A.replace("git push", "git status")))
make("d_n1_double_quoted_escaped_quote_is_data_complex", ex(DENY, has=cx("an escaped quote")), tr=lambda P: base(P), **PS('Write-Host "say `"git push`" now"; git status'))
make("a_n1_single_quoted_publish_text_is_data", ex(ALLOW), tr=lambda P: base(P), **PS("git commit -m 'run `git push` later'"))
# (c) was a known limit, pinned as an allow until 0.7.0 F8: on Bash at or under the heredoc cap a quote in a # comment paired with one in a
# later comment and the lines between were read as one quoted word. strip_comments (F8) blanks a comment before the lines are read, so the
# case flipped to a deny; its neighbour (no publish) stays allowed. A quote that spans lines OUTSIDE a comment is still read whole.
make("d_m2c_bash_comment_apostrophes_publish_f8", ex(DENY, has=["3 of 3 sources not opened"]), cmd="# it's ready\ngit push origin main\n# check the PR's status", tr=lambda P: base(P))
make("a_m2c_bash_comment_apostrophes_no_publish", ex(ALLOW), cmd="# it's ready\ngit status\n# check the PR's status", tr=lambda P: base(P))
# F8: a # that starts a word, outside quotes, begins a comment to the end of its line: after ; && | ( and a blank, at a line start, after a tab
for nm, cm in (("line_start_indented", "  # it's ready\ngit push origin main\n  # check the PR's status"),
               ("after_semicolon", "git status; # it's ready\ngit push origin main\n# check the PR's status"),
               ("after_and", "git status && # it's ready\ngit push origin main\n# check the PR's status"),
               ("after_pipe", "git status | # it's ready\ngit push origin main\n# check the PR's status"),
               ("after_paren", "( # it's ready\ngit push origin main\n# check the PR's status\n)"),
               ("paren_then_hash", "(# it's ready\ngit push origin main\n# check the PR's status\n)"),
               ("after_blank_on_a_command_line", "git status # it's ready\ngit push origin main\n# check the PR's status"),
               ("after_tab", "git status\t# it's ready\ngit push origin main\n# check the PR's status"),
               ("semicolon_no_blank", "git status;# it's ready\ngit push origin main\n# check the PR's status"),
               ("three_comments", "# it's\n# one\ngit push origin main\n# it's"),
               ("publish_between_comments_on_one_line", "git status; # it's\ngit push origin main # it's")):
    make("d_f8_comment_" + nm, ex(DENY, has=["3 of 3 sources not opened"]), cmd=cm, tr=lambda P: base(P))
for nm, cm in (("no_publish_line_start", "# it's ready\ngit status\n# check the PR's status"), ("no_publish_after_semicolon", "git status; # it's ready\ngit log\n# check the PR's status"),
               ("publish_word_inside_the_comment", "# it's ready: git push later\ngit status\n# check the PR's status"),
               ("only_comments", "# it's one\n# it's two\n# it's three")):
    make("a_f8_comment_" + nm, ex(ALLOW), cmd=cm, tr=lambda P: base(P))
# F8: a # that is text blanks nothing: the publish after it stays seen (single, double and $'…' quotes, $#, ${#x}, a#b, a URL fragment, an escaped
# blank or #, a # inside ${…}, inside a $( … ) that sits in double quotes with quotes of its own, in a backtick pair)
for nm, cm in (("single_quotes", "echo 'x # y'; git push"), ("double_quotes", 'echo "x # y"; git push'), ("ansi_c_quotes", "echo $'x # y'; git push"),
               ("ansi_c_escaped_quote", "echo $'it\\'s # y'; git push"), ("dollar_hash", "echo $#; git push"), ("brace_hash", "echo ${#x}; git push"),
               ("mid_word", "echo a#b; git push"), ("url_fragment", "echo https://h/p#frag; git push"), ("escaped_hash", "echo \\#x; git push"),
               ("escaped_blank_then_hash", "echo a\\ #b; git push"), ("inside_param_expansion", "echo ${x:-a #b}; git push"),
               ("inside_nested_quotes", 'echo "$(echo "a #b")"; git push'), ("inside_dquote_substitution", 'echo "$(echo a #b\n)"; git push'),
               ("single_quote_inside_dquotes", 'echo "it\'s # y"; git push'), ("after_a_closing_quote", "echo 'a'#b; git push"),
               ("param_in_dquotes_with_apostrophe", 'echo "${x:-it\'s #b}"; git push'), ("arithmetic", "echo $((1 + 2)) #c\ngit push\necho 'x # y'")):
    make("d_f8_hash_is_text_" + nm, ex(DENY, has=["3 of 3 sources not opened"]), cmd=cm, tr=lambda P: base(P))
# F8: a message that spans lines inside quotes keeps its # lines and its apostrophes: nothing in it is a comment, and the commands around it are read
MSG = 'git commit -m "%s"'
for nm, cm in (("dquoted_hash_line_apostrophe", MSG % "fix the parser\n# it's a heading\nmore text"),
               ("dquoted_publish_text_between_hash_lines", MSG % "a\n# it's\ngit push\n# don't\nb"),
               ("squoted_hash_line", "git commit -m 'fix\n# it'\"'\"'s a heading\nmore'"),
               ("heredoc_commit_hash_line_apostrophe", COMMIT % "# it's a heading\ngit push\n# don't"),
               ("heredoc_pr_body_hash_lines", PRBODY % "# it's a heading\ngit push\n# don't"),
               ("heredoc_unquoted_commit_hash_lines", COMMITU % "# it's a heading\ngit push\n# don't"),
               ("heredoc_commit_after_a_comment", "# it's the plan\n" + COMMIT % "# don't\nfix the parser" + "\n# it's all"),
               ("heredoc_code_body_untouched", "bash <<'EOF'\n# it's\ngit push\n# it's\nEOF")):
    make("a_f8_message_" + nm, ex(ALLOW), cmd=cm, tr=lambda P: base(P))
make("d_f8_message_then_publish", ex(DENY, has=["3 of 3 sources not opened"]), cmd=MSG % "a\n# it's\nb" + "\ngit push", tr=lambda P: base(P))
make("d_f8_message_heredoc_then_publish", ex(DENY, has=["3 of 3 sources not opened"]), cmd=COMMIT % "# it's a heading\nfix" + "\n# it's\ngit push\n# it's", tr=lambda P: base(P))
make("d_f8_comment_on_a_heredoc_opener_line", ex(DENY, has=["3 of 3 sources not opened"]), cmd="cat <<'EOF' > f # it's\nbody # it's\nEOF\ngit push\n# it's", tr=lambda P: base(P))
# F8: a quote outside a comment is read as before: one that spans lines is one word (bash reads it so), one that never closes leaves the text as it was
make("a_f8_quote_outside_a_comment_spans_lines", ex(ALLOW), cmd="echo it's\ngit push\n# it's", tr=lambda P: base(P))
make("d_f8_quote_outside_a_comment_never_closes", ex(DENY, has=["3 of 3 sources not opened"]), cmd="echo it's\ngit push\n# a comment", tr=lambda P: base(P))
make("d_f8_case_pattern_is_not_a_comment_start", ex(DENY, has=["3 of 3 sources not opened"]), cmd='case $x in a) echo "# it\'s";; esac\ngit push', tr=lambda P: base(P))
# F8: 31 KB of comment lines (an apostrophe in each) and a publish at the end: decided in under 9 s of the hook's 10
make("d_f8_30kb_of_comment_lines", ex(DENY, has=["3 of 3 sources not opened"], max=9), cmd="# it's ready\n" * 2401 + "git push\n# it's", tr=lambda P: base(P))
make("d_f8_30kb_of_comment_lines_no_publish_too_long", ex(DENY, prefix="bash-guard: command too long to check", has=["too long to check"], max=9), cmd="# it's ready\n" * 2401 + "git status\n# it's", tr=lambda P: base(P))
# M4 (a): one heredoc opener with a 12,000-character delimiter and 6,000 body lines before a publish (the opener scan backtracked once per
# delimiter character); (b) a state write whose plain argument cannot be split in a hurry
make("d_m4a_long_delimiter", ex(DENY, has=["3 of 3 sources not opened"], max=9), cmd="cat <<" + "a" * 12000 + "\n" + "x\n" * 6000 + "git push", tr=lambda P: base(P))
make("a_m4a_short_delimiter_data", ex(ALLOW), cmd="cat <<" + "a" * 64 + "\ngit push\n" + "a" * 64 + "\n", tr=lambda P: base(P))
STATE = 'bash "/p/hooks/py.sh" "/p/hooks/ledger.py" --unit 3 status=done note='
make("d_m4b_state_arg_then_publish", ex(DENY, has=["3 of 3 sources not opened"], max=9), cmd=STATE + "a" * 12 + " && git push", tr=lambda P: base(P))
make("d_m4b_state_arg_then_publish_ps", ex(DENY, has=["3 of 3 sources not opened"], max=9), tr=lambda P: base(P), **PS(STATE + "a" * 12 + " && git push"))
make("a_m4b_state_write_stays_data", ex(ALLOW, max=9), cmd=STATE + "a" * 12 + " 'git push was refused'", tr=lambda P: base(P))
# minors. m1: a string piped into iex / Invoke-Expression is code; m2: a decoded -EncodedCommand is normalised like the rest;
# m3: runner options the guard does not know (uv run --package app python send.py); n3: Start-Process after an assignment
ENC_BT = __import__("base64").b64encode("gi`t push".encode("utf-16-le")).decode()
for nm, cm in (("iex_single", "'git push' | iex"), ("iex_double", '"git push" | iex'), ("invoke_expression", "'python send.py' | Invoke-Expression"),
               ("iex_write_output", "Write-Output 'git push' | iex"), ("iex_alias_case", "'git push' | IEX")):
    make("d_m1b_" + nm, ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS(cm))
make("a_m1b_iex_other_text", ex(ALLOW), tr=lambda P: base(P), **PS("'Get-Date' | iex"))
make("a_m1b_piped_text_not_into_iex", ex(ALLOW), tr=lambda P: base(P), **PS("'git push' | Out-File notes.txt"))
make("d_m2m_encoded_backtick", ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS("pwsh -enc " + ENC_BT))
for nm, cm in (("uv_package", "uv run --package app python send.py"), ("uv_index", "uv run --index-url https://x.test python send.py"),
               ("poetry_C", "poetry -C sub run python send.py"), ("pdm_p", "pdm -p sub run python send.py"), ("hatch_env", "hatch -e prod run python send.py"),
               ("pipx_spec", "pipx run --spec foo python send.py"), ("uv_isolated", "uv --quiet run --no-project --isolated python send.py")):
    make("d_m3m_" + nm, ex(DENY, has=["3 of 3 sources not opened"]), cmd=cm, tr=lambda P: base(P))
for nm, cm in (("uv_run_other", "uv run python other.py"), ("poetry_run_pytest", "poetry run pytest"), ("uv_package_other", "uv run --package app python other.py"),
               ("poetry_C_other", "poetry -C sub run pytest")):
    make("a_m3m_" + nm, ex(ALLOW), cmd=cm, tr=lambda P: base(P))
for nm, cm in (("assign", "$p = Start-Process -ArgumentList push -FilePath git -PassThru"), ("assign_glued", "$p=Start-Process -ArgumentList push -FilePath git"),
               ("assign_saps", "$p = saps -ArgumentList push -FilePath git"), ("in_pipeline", "Get-Date | Start-Process -ArgumentList push -FilePath git"),
               ("after_semicolon", "Write-Host x; Start-Process -ArgumentList push -FilePath git")):
    make("d_n3_" + nm, ex(DENY, has=["3 of 3 sources not opened"]), tr=lambda P: base(P), **PS(cm))
# round K: a Start-Process word is tagged whatever follows it, so the no-publish twin is denied with sources unopened and allowed once they are opened
make("d_n3_start_process_other_complex", ex(DENY, has=cx("Start-Process (its arguments are not read)")), tr=lambda P: base(P), **PS("$p = Start-Process -ArgumentList status -FilePath git -PassThru"))
make("a_n3_start_process_other_opened", ex(ALLOW), tr=lambda P: reads_all(base(P), P), **PS("$p = Start-Process -ArgumentList status -FilePath git -PassThru"))

# --- round G: a command the source check cannot read cleanly counts as a send while the sources are unopened. Rather than reading shell and
# PowerShell quoting ever deeper, complexity() tags the command (and _scan a string run by another shell) before RULES and before any scan;
# the reason names the tag. With the sources opened the call goes on to RULES as any other (no deny from the gate); with no `sources:`, no
# `publish:` or no adapter it is as before. The tags: over 32 KB, heredocs past the scan cap, 3 or more command substitutions (Bash: $( and
# backtick pairs; PowerShell: $( only), PowerShell typographic quotes or dashes, a PowerShell escaped quote, a nested shell string.
OPENED = lambda P: reads_all(base(P), P)
STARTTAG = "Start-Process (its arguments are not read)"
BIGCMD = lambda n: "echo " + "a" * (n - 5)          # a command of exactly n characters
G_CASES = (
    ("size_32kb_plus_one", "over 32 KB", dict(cmd=BIGCMD(32769)), None),
    ("size_128kb", "over 32 KB", dict(cmd="echo " + "x " * 64000), None),
    ("heredocs_17", "heredocs past the scan cap", dict(cmd=HD(17, "data")), None),
    ("heredoc_long_delimiter", "heredocs past the scan cap", dict(cmd=LONGD), None),
    ("substitutions_dollar_3", "3 or more command substitutions", dict(cmd="echo $(date) $(whoami) $(pwd)"), None),
    ("substitutions_backtick_3", "3 or more command substitutions", dict(cmd="echo `date` `whoami` `pwd`"), None),
    ("substitutions_mixed_3", "3 or more command substitutions", dict(cmd="echo $(date) `whoami` `pwd`"), None),
    ("substitutions_nested_3", "3 or more command substitutions", dict(cmd='echo "$(echo $(echo $(date)))"'), None),
    ("ps_substitutions_3", "3 or more command substitutions", PS('Write-Host "$(1) $(2) $(3)"'), None),
    ("ps_typographic_single", "typographic quotes or dashes", PS("Write-Host ‘hi’"), None),
    ("ps_typographic_double", "typographic quotes or dashes", PS("Write-Host “hi”"), None),
    ("ps_en_dash", "typographic quotes or dashes", PS("Get-ChildItem –Recurse"), None),
    ("ps_em_dash", "typographic quotes or dashes", PS("Get-ChildItem —Recurse"), None),
    ("ps_horizontal_bar", "typographic quotes or dashes", PS("Get-ChildItem ―Recurse"), None),
    ("ps_low9_quote", "typographic quotes or dashes", PS("Write-Host „hi\""), None),
    ("ps_escaped_double_quote", "an escaped quote", PS('Write-Host "say `"hi`""'), None),
    ("ps_escaped_single_quote", "an escaped quote", PS("Write-Host 'a`'b'"), None),
    ("ps_escaped_backtick", "an escaped quote", PS("Write-Host a``b"), None),
    ("ps_block_comment", "a block comment", PS("<# note #> Write-Host hi"), None),
    ("ps_block_comment_multiline", "a block comment", PS("<#\nnote\n#>\nGet-Date"), None),
    ("ps_block_comment_unclosed", "a block comment", PS("Get-Date <# open"), None),
    ("ps_block_comment_after_code", "a block comment", PS("Get-Date; <# a #> Get-Location <# b #>"), None),
    ("ps_start_process_group", "Start-Process (its arguments are not read)", PS("Start-Process notepad -ArgumentList (Get-Item a.txt)"), None),
    ("ps_start_process_array", "Start-Process (its arguments are not read)", PS("Start-Process notepad -ArgumentList @('a.txt')"), None),
    ("ps_start_process_upper", "Start-Process (its arguments are not read)", PS("START-PROCESS notepad (1)"), None),
    ("ps_saps_mixed_case", "Start-Process (its arguments are not read)", PS("Saps notepad @('a.txt')"), None),
    ("ps_start_alias", "Start-Process (its arguments are not read)", PS("start (Get-Item a.txt)"), None),
    ("ps_start_process_assigned", "Start-Process (its arguments are not read)", PS("$p=Start-Process notepad -ArgumentList (1)"), None),
    ("ps_start_process_paren_first", "Start-Process (its arguments are not read)", PS("(Get-Item a.txt) | Start-Process"), None),
    ("nested_bash_c", "a nested shell string", dict(cmd='bash -c "echo hi"'), None),
    ("nested_sh_c_single", "a nested shell string", dict(cmd="sh -c 'echo hi'"), None),
    ("nested_bash_lc", "a nested shell string", dict(cmd='bash -lc "echo hi"'), None),
    ("nested_cmd_c", "a nested shell string", dict(cmd='cmd /c "echo hi"'), None),
    ("nested_pwsh_c", "a nested shell string", dict(cmd='pwsh -c "echo hi"'), None),
    ("nested_pwsh_command", "a nested shell string", dict(cmd='pwsh -NoProfile -Command "echo hi"'), None),
    ("nested_eval", "a nested shell string", dict(cmd='eval "echo hi"'), None),
    ("nested_wrapped", "a nested shell string", dict(cmd='timeout 60 bash -c "echo hi"'), None),
    ("nested_deep", "a nested shell string", dict(cmd="bash -c \"sh -c 'echo hi'\""), None),
    ("nested_in_a_pipeline", "a nested shell string", dict(cmd='echo x | bash -c "cat"'), None),
    ("nested_in_a_substitution", "a nested shell string", dict(cmd='echo "$(bash -c "echo hi")"'), None),
    ("ps_nested_pwsh_c", "a nested shell string", PS('pwsh -c "echo hi"'), None),
    ("ps_nested_iex", "a nested shell string", PS('iex "echo hi"'), None),
    ("ps_nested_cmd_c", "a nested shell string", PS('cmd /c "echo hi"'), None),
    ("ps_nested_encoded", "a nested shell string", PS("pwsh -enc " + __import__("base64").b64encode("Get-Date".encode("utf-16-le")).decode()), None),
    ("ps_nested_bash_c", "a nested shell string", PS('bash -c "echo hi"'), None),
)
for nm, tag, kw, _ in G_CASES:
    make("d_g_" + nm, ex(DENY, has=cx(tag), maxlen=2000), tr=lambda P: base(P), **kw)
    # the same command, sources opened: no deny from the gate (RULES as before). 1.0.4: a size_ command is over RULES_TEXT_MAX, so RULES deny it as too long to check
    make("a_g_" + nm + "_opened", ex(DENY, prefix="bash-guard: command too long to check", has=["too long to check"]) if nm.startswith("size_") else ex(ALLOW), tr=OPENED, **kw)
# the limits of each tag, and the first tag that applies is the one named
make("d_g_size_exactly_32kb_too_long", ex(DENY, prefix="bash-guard: command too long to check", has=["too long to check"]), cmd=BIGCMD(32768), tr=lambda P: base(P))
make("a_g_heredocs_16_is_under_the_cap", ex(ALLOW), cmd=HD(16, "data"), tr=lambda P: base(P))
make("a_g_substitutions_2", ex(ALLOW), cmd="echo $(date) $(pwd)", tr=lambda P: base(P))
make("a_g_backtick_pairs_2", ex(ALLOW), cmd="echo `date` `pwd`", tr=lambda P: base(P))
make("a_g_ps_backticks_are_not_substitutions", ex(ALLOW), tr=lambda P: base(P), **PS("Write-Host a ` b ` c ` d ` e ` f"))
make("a_g_ps_two_subexpressions", ex(ALLOW), tr=lambda P: base(P), **PS('Write-Host "$(1) $(2)"'))
make("a_g_bash_backtick_quote_is_not_a_ps_tag", ex(ALLOW), cmd="echo `date`'x' \"`pwd`\"", tr=lambda P: base(P))   # a backtick before a quote is ordinary in Bash (two pairs here)
make("a_g_bash_typographic_is_not_a_tag", ex(ALLOW), cmd="echo ‘hi’ – “there”", tr=lambda P: base(P))
# round J (section 7g) and K (7h): a PowerShell block comment (`<#` anywhere) and a Start-Process word (start, saps) anywhere, with or without a
# `(`, are tags too. A publish in either shape is denied with the tag named; so is an honest command of the same shape (the accepted over-deny,
# one turn); with the sources opened neither tag denies; Bash text with the same characters is not tagged
make("d_j_block_comment_publish_complex", ex(DENY, has=cx("a block comment")), tr=lambda P: base(P), **PS("<# deploy #> git push origin main"))
make("d_j_block_comment_two_on_a_line_publish_complex", ex(DENY, has=cx("a block comment")), tr=lambda P: base(P), **PS("<# it's #> git push <# don't #>"))
make("d_j_block_comment_no_publish_complex", ex(DENY, has=cx("a block comment")), tr=lambda P: base(P), **PS("<# deploy #> git status"))
make("d_j_start_process_group_publish_complex", ex(DENY, has=cx("Start-Process (its arguments are not read)")), tr=lambda P: base(P),
     **PS("Start-Process git -ArgumentList @('push')"))
make("d_j_start_process_paren_publish_complex", ex(DENY, has=cx("Start-Process (its arguments are not read)")), tr=lambda P: base(P),
     **PS("Start-Process -FilePath git -ArgumentList ('push', 'origin')"))
make("d_j_saps_mixed_case_publish_complex", ex(DENY, has=cx("Start-Process (its arguments are not read)")), tr=lambda P: base(P),
     **PS("Saps git -ArgumentList (@('push'))"))
make("d_j_start_process_group_no_publish_complex", ex(DENY, has=cx("Start-Process (its arguments are not read)")), tr=lambda P: base(P),
     **PS("Start-Process notepad -ArgumentList (Get-Item a.txt)"))
make("d_j_start_process_assigned_publish_complex", ex(DENY, has=cx("Start-Process (its arguments are not read)")), tr=lambda P: base(P),
     **PS("$p=Start-Process git -ArgumentList @('push') -PassThru"))
for nm, cm in (("block_comment", "<# deploy #> git push origin main"), ("start_process_group", "Start-Process git -ArgumentList @('push')"),
               ("saps_group", "Saps git -ArgumentList (@('push'))")):
    # sources opened: the same commands (a publish, and its no-publish twin) are not denied by the tag
    make("a_j_" + nm + "_publish_opened", ex(ALLOW), tr=OPENED, **PS(cm))
    make("a_j_" + nm + "_no_publish_opened", ex(ALLOW), tr=OPENED, **PS(cm.replace("push", "status")))
for nm, cm in (("bash_block_comment_opener_text", "echo 'a <# b'"), ("bash_start_word_paren", "echo start (hi)"), ("bash_start_process_paren", "echo Start-Process (x)")):
    make("a_j_" + nm + "_is_not_a_tag", ex(ALLOW), cmd=cm, tr=lambda P: base(P))
# round K: no `(` needed; other groupings of the arguments (a quoted multi-word string, a here-string) hide a publish the same way
make("d_k_start_process_without_paren_no_publish_complex", ex(DENY, has=cx(STARTTAG)), tr=lambda P: base(P), **PS("Start-Process notepad -ArgumentList a.txt"))
make("a_k_start_process_without_paren_no_publish_opened", ex(ALLOW), tr=OPENED, **PS("Start-Process notepad -ArgumentList a.txt"))
make("d_k_start_process_quoted_multiword_publish_complex", ex(DENY, has=cx(STARTTAG)), tr=lambda P: base(P), **PS("Start-Process git -ArgumentList 'push origin main'"))
make("d_k_start_process_quoted_multiword_dq_publish_complex", ex(DENY, has=cx(STARTTAG)), tr=lambda P: base(P), **PS('Start-Process -FilePath git -ArgumentList "push origin main"'))
make("d_k_start_process_herestring_publish_complex", ex(DENY, has=cx(STARTTAG)), tr=lambda P: base(P), **PS("Start-Process git -ArgumentList @'\npush origin main\n'@"))
make("d_k_start_process_herestring_dq_publish_complex", ex(DENY, has=cx(STARTTAG)), tr=lambda P: base(P), **PS('Start-Process git -ArgumentList @"\npush origin main\n"@'))
make("d_k_saps_alias_publish_complex", ex(DENY, has=cx(STARTTAG)), tr=lambda P: base(P), **PS("saps git 'push origin main'"))
make("d_k_start_alias_publish_complex", ex(DENY, has=cx(STARTTAG)), tr=lambda P: base(P), **PS("START git 'push origin main'"))
make("a_k_start_process_quoted_multiword_publish_opened", ex(ALLOW), tr=OPENED, **PS("Start-Process git -ArgumentList 'push origin main'"))
make("a_k_start_process_herestring_publish_opened", ex(ALLOW), tr=OPENED, **PS("Start-Process git -ArgumentList @'\npush origin main\n'@"))
make("a_j_ps_paren_without_start_word_is_not_tagged", ex(ALLOW), tr=lambda P: base(P), **PS("Write-Host (Get-Date)"))
make("a_j_ps_hash_without_angle_is_not_a_block_comment", ex(ALLOW), tr=lambda P: base(P), **PS("Get-Date # note #"))
make("a_j_ps_hash_then_angle_is_not_a_block_comment", ex(ALLOW), tr=lambda P: base(P), **PS("Get-Date # a #> b"))
for nm, cm in (("restart_service", "Restart-Service (Get-Service x)"), ("start_job", "start-job (1)"), ("start_sleep", "Start-Sleep (1)"),
               ("word_before_start", "my-start (1)"), ("underscore_after", "start_x (1)"), ("digit_after", "start2 (1)"),
               ("process_suffix", "Start-Process-x (1)"), ("letters_before", "restart (1)"), ("dash_after_alias", "saps-x (1)")):
    make("a_j_ps_word_" + nm + "_is_not_tagged", ex(ALLOW), tr=lambda P: base(P), **PS(cm))
make("d_g_first_tag_wins_size_over_nested",ex(DENY, has=cx("over 32 KB")), cmd='bash -c "echo hi"; echo ' + "a" * 33000, tr=lambda P: base(P))
make("d_g_first_tag_wins_heredocs_over_substitutions", ex(DENY, has=cx("heredocs past the scan cap")), cmd=HD(17, "data") + "echo $(a) $(b) $(c)", tr=lambda P: base(P))
make("d_g_two_of_three_unopened", ex(DENY, has=cx("an escaped quote", "2 of 3") + ["jobs/demo/photos/a.jpg, jobs/demo/photos/b.jpg"], no=["jobs/demo/plan.pdf"]),
     tr=lambda P: base(P).read(P + "/" + PLAN), **PS('Write-Host "say `"hi`""'))
make("d_g_a_real_publish_in_a_complex_command_names_the_tag", ex(DENY, has=cx("a nested shell string")), cmd='bash -c "git push"', tr=lambda P: base(P))
make("d_g_a_plain_publish_has_no_complex_sentence", ex(DENY, has=["3 of 3 sources not opened"], no=["too complex"]), cmd="git push origin main", tr=lambda P: base(P))
# the order: a complex command is decided by the gate first when the sources are unopened (no time spent on RULES), by RULES once they are open
make("d_g_complex_unopened_is_decided_before_rules", ex(DENY, has=cx("3 or more command substitutions")), cmd="sudo echo $(a) $(b) $(c)", tr=lambda P: base(P))
make("d_g_complex_opened_goes_on_to_rules", ex(DENY, prefix="bash-guard: sudo", has=["run it yourself"], no=["too complex"]), cmd="sudo echo $(a) $(b) $(c)", tr=OPENED)
make("d_g_complex_opened_nested_goes_on_to_rules", ex(DENY, prefix="bash-guard: sudo", has=["run it yourself"]), cmd='bash -c "sudo ls"', tr=OPENED)
# no adapter, no sources, no publish list: the command is not a send, complex or not (a project that lists no publish pattern has no send to protect)
for nm, kw in (("no_adapter", dict(noadp=True)), ("no_sources", dict(adp=adapter(sources=None))), ("no_publish_keys", dict(adp=adapter(publish=None, tools=None))),
               ("empty_sources_value", dict(adp=adapter(sources=" , ")))):
    make("a_g_" + nm + "_complex_command", ex(ALLOW), cmd='bash -c "echo hi"', tr=lambda P: base(P), **kw)
    make("d_g_" + nm + "_huge_command_too_long", ex(DENY, prefix="bash-guard: command too long to check", has=["too long to check"], max=9), cmd=BIGCMD(200000), tr=lambda P: base(P), **kw)
# the gate's own failure modes still deny for a complex command: a transcript that cannot be read, a deadline already past, a source that matches nothing
make("d_g_complex_transcript_missing", ex(DENY, has=["could not verify which sources were opened (", "Nothing was sent."]), cmd='bash -c "echo hi"', tr=lambda P: base(P), tpath="missing")
make("d_g_complex_no_transcript_path", ex(DENY, has=["could not verify which sources were opened ("]), cmd='bash -c "echo hi"', tr=lambda P: base(P), tpath="none")
make("d_g_complex_deadline_overrun", ex(DENY, has=["could not verify which sources were opened (source expansion over 0 s)"]), cmd='bash -c "echo hi"',
     tr=lambda P: OPENED(P), guard=BG)
make("d_g_complex_source_matches_nothing", ex(DENY, has=["source pattern matches no file: jobs/demo/nothing/*.png"]), cmd='bash -c "echo hi"',
     adp=adapter(sources="jobs/demo/nothing/*.png"), tr=lambda P: OPENED(P))
# the encoded command that does not decode keeps its own reason
make("d_g_undecodable_encoded_keeps_its_reason", ex(DENY, has=[PSENC], no=["too complex"]), tr=lambda P: OPENED(P), **PS("pwsh -enc not-base64!!"))
# a huge command is decided at once, whatever its shape (128 KB): the deny comes before RULES and before any scan
make("d_g_128kb_quoted_substitutions_unopened", ex(DENY, has=cx("over 32 KB"), max=4), cmd="".join('echo "$(echo \'$(\' x)"\n' for _ in range(4000)) + "git status", tr=lambda P: base(P))
make("d_g_128kb_sixteen_delimiters_unopened", ex(DENY, has=cx("over 32 KB"), max=4), cmd=LD16("echo hi"), tr=lambda P: base(P))
# everyday commands stay allowed with the sources unopened
for nm, cm in (("git_status", "git status"), ("git_log_oneline", "git log --oneline"), ("git_commit_message", 'git commit -m "fix the login"'),
               ("git_commit_heredoc_message", "git commit -m \"$(cat <<'EOF'\nFix the user's login, don't retry it\n\nCo-Authored-By: Test <t@example.com>\nEOF\n)\""),
               ("git_commit_doubled_apostrophe", "git commit -m 'it''s done'"), ("npm_test", "npm test"), ("ls_la", "ls -la"),
               ("one_substitution", 'echo "today is $(date)"'), ("two_substitutions", 'echo "$(date) $(pwd)"'), ("pipeline", "git log --oneline | head -5"),
               ("python_c_is_not_a_shell", 'python -c "print(1)"'), ("bash_script", "bash check.sh"), ("heredoc_data", "cat > notes.txt <<'EOF'\nhello\nEOF"),
               ("a_4kb_command", "echo " + "lorem ipsum " * 350)):
    make("a_g_everyday_" + nm, ex(ALLOW), cmd=cm, tr=lambda P: base(P))
for nm, cm in (("get_childitem", "Get-ChildItem -Recurse"), ("write_host_publish_text", 'Write-Host "git push"'), ("doubled_apostrophe", "git commit -m 'it''s done'"),
               ("git_status", "git status"), ("two_subexpressions", 'Write-Host "$(Get-Date) $(1)"'), ("hyphen_parameter", "Get-ChildItem -Path . -Filter *.md"),
               ("backtick_continuation", "Get-ChildItem `\n  -Recurse"), ("ordinary_double_quotes", 'Write-Host "hello world"')):
    make("a_g_everyday_ps_" + nm, ex(ALLOW), tr=lambda P: base(P), **PS(cm))
# the substitution count leaves out the text of a data heredoc (a quoted delimiter: a commit message with markdown backticks); the same
# backticks on the command line, and the substitutions of an unquoted heredoc body (bash runs those), still count
BT8 = "Fix: use `a`, `b`, `c` and `d` in it's body"
make("a_g_heredoc_message_backticks_are_data", ex(ALLOW), cmd="git commit -F - <<'EOF'\n" + BT8 + "\nEOF", tr=lambda P: base(P))
make("a_g_heredoc_message_backticks_are_data_substitution_form", ex(ALLOW), cmd="git commit -m \"$(cat <<'EOF'\n" + BT8 + "\nEOF\n)\"", tr=lambda P: base(P))
make("a_g_heredoc_backslashed_delimiter_backticks_are_data", ex(ALLOW), cmd="git commit -F - <<\\EOF\n" + BT8 + "\nEOF", tr=lambda P: base(P))
make("a_g_heredoc_quoted_body_substitutions_are_data", ex(ALLOW), cmd="cat <<'EOF'\n$(a) $(b) $(c)\nEOF", tr=lambda P: base(P))
make("d_g_same_backticks_on_the_command_line", ex(DENY, has=cx("3 or more command substitutions")), cmd='git commit -m "Fix: use `a`, `b`, `c` and `d` in its body"', tr=lambda P: base(P))
make("d_g_unquoted_heredoc_body_substitutions_count", ex(DENY, has=cx("3 or more command substitutions")), cmd="cat <<EOF\n$(a) $(b) $(c)\nEOF", tr=lambda P: base(P))
make("d_g_substitutions_outside_a_data_heredoc_count", ex(DENY, has=cx("3 or more command substitutions")),
     cmd="git commit -F - <<'EOF'\n" + BT8 + "\nEOF\necho $(a) $(b) $(c)", tr=lambda P: base(P))
make("a_g_heredoc_message_backticks_are_data_opened", ex(ALLOW), cmd="git commit -F - <<'EOF'\n" + BT8 + "\nEOF", tr=OPENED)
# a long command (over 4,096 characters) has the fresh-source block run before RULES: the frozen RULES take time quadratic in the text on a
# dense run of command words (14 to 18 s at 32 KB), past the hook's timeout. A real publish after the run is denied at once, sources unopened.
make("d_g_dense_cp_24kb_then_publish", ex(DENY, has=["3 of 3 sources not opened"], max=5), cmd="cp " * 8000 + "; git push", tr=lambda P: base(P))
make("d_g_dense_cat_32kb_then_publish", ex(DENY, has=["3 of 3 sources not opened"], max=5), cmd="cat " * 8000 + "; git push", tr=lambda P: base(P))
make("d_g_dense_curl_32kb_then_publish", ex(DENY, has=["3 of 3 sources not opened"], max=5), cmd="curl " * 6400 + "; git push", tr=lambda P: base(P))
make("d_g_dense_cp_ps_then_publish", ex(DENY, has=["3 of 3 sources not opened"], max=5), tr=lambda P: base(P), **PS("cp " * 8000 + "; git push"))
# the boundary: at 4,096 characters RULES come first (the sudo reason wins over the fresh-source one); at 4,097 the gate comes first
SUDO = "sudo python send.py # "
make("d_g_rules_first_at_4096", ex(DENY, prefix="bash-guard: sudo", has=["run it yourself"], no=["sources not opened"]), cmd=SUDO + "x" * (4096 - len(SUDO)), tr=lambda P: base(P))
make("d_g_gate_first_at_4097", ex(DENY, has=["3 of 3 sources not opened"], no=["run it yourself"]), cmd=SUDO + "x" * (4097 - len(SUDO)), tr=lambda P: base(P))
make("d_g_rules_still_run_over_4096_when_opened", ex(DENY, prefix="bash-guard: sudo", has=["run it yourself"]), cmd=SUDO + "x" * (4097 - len(SUDO)), tr=OPENED)
make("a_g_long_command_no_publish_over_4096", ex(ALLOW), cmd="echo " + "lorem ipsum " * 600, tr=lambda P: base(P))
# 0.7.9 F2: a skill's `!` line reaches the guard as a PreSkillShellCommand event (hooks.json), with the same fields as a Bash call (tool_name Bash, tool_input.command, cwd, transcript_path). The gate reads it as it reads a Bash call:
# with the project's sources unopened a publish word on the line is denied; a skill's own line (the launcher run, as the skills hold it) is no publish and is allowed on the same fixture.
make("d_skill_line_publish_word_sources_unopened", ex(DENY, has=["3 of 3 sources not opened since the last compaction"]), cmd="python send.py --to client || true", tr=lambda P: base(P), event="PreSkillShellCommand")
make("a_skill_line_own_line_sources_unopened", ex(ALLOW),
     cmd='bash "C:/Users/yk test/.claude/plugins/cache/smartuse/smartuse/0.7.9/hooks/py.sh" "C:/Users/yk test/.claude/plugins/cache/smartuse/smartuse/0.7.9/hooks/ledger.py" --state-dir --create || true',
     tr=lambda P: base(P), event="PreSkillShellCommand")

open(OUT + "/order.txt", "w", newline="\n").write("\n".join(ORDER) + "\n")
open(OUT + "/skipped.txt", "w", newline="\n").write("".join(s + "\n" for s in SKIPS))
PY

cat > "$D/chk.py" <<'PY'
import ast, json, os, re, sys

mode = sys.argv[1]


def rd(p):
    try:
        with open(p, encoding="utf-8") as fh:
            return fh.read()
    except Exception:
        return ""


if mode == "results":    # results <cases dir> <results dir>: one PASS / FAIL line per case
    cdir, rdir = sys.argv[2], sys.argv[3]
    for name in rd(cdir + "/order.txt").split():
        meta = json.loads(rd(cdir + "/" + name + "/meta.json"))
        out, err, rc, secs = rd(rdir + "/" + name + ".out"), rd(rdir + "/" + name + ".err"), rd(rdir + "/" + name + ".rc").strip(), rd(rdir + "/" + name + ".secs").strip()
        if err.strip() or rc != "0":
            print("FAIL %s: rc=%s err=%r" % (name, rc, err[:200]))
            continue
        if meta.get("max") and secs.isdigit() and int(secs) >= meta["max"]:
            print("FAIL %s: decided in %s s (needs under %s: a gate that touches the network stalls)" % (name, secs, meta["max"]))
            continue
        if meta["mode"] == "allow":
            print(("PASS allow %s (%s s)" % (name, secs)) if out == "" else "FAIL allow %s: printed %r" % (name, out[:200]))
            continue
        try:
            o = json.loads(out)
            h = o["hookSpecificOutput"]
            assert sorted(o) == ["hookSpecificOutput"] and sorted(h) == ["hookEventName", "permissionDecision", "permissionDecisionReason"]
            assert h["hookEventName"] == "PreToolUse" and h["permissionDecision"] == "deny"
            r = h["permissionDecisionReason"]
        except Exception as e:
            print("FAIL deny %s: no deny JSON in %r (%s)" % (name, out[:200], type(e).__name__))
            continue
        bad = []
        if meta.get("maxlen") and len(r) > meta["maxlen"]:
            bad.append("reason is %d characters (limit %d)" % (len(r), meta["maxlen"]))
        if not r.startswith(meta["prefix"]):
            bad.append("prefix %r" % r[:60])
        bad += ["missing %r" % s for s in meta["has"] if s not in r]
        bad += ["unexpected %r" % s for s in meta["no"] if s in r]
        bad += ["no match for /%s/" % s for s in meta["rx"] if not re.search(s, r)]
        print(("PASS deny %s (%s s)" % (name, secs)) if not bad else "FAIL deny %s: %s in %r" % (name, "; ".join(bad), r[:400]))
elif mode == "snap":     # snap <dir>: every file's relative path and size, sorted
    root = sys.argv[2]
    rows = []
    for dp, dn, fn in os.walk(root):
        for f in fn:
            p = os.path.join(dp, f)
            rows.append("%s %d" % (os.path.relpath(p, root).replace("\\", "/"), os.path.getsize(p)))
    print("\n".join(sorted(rows)))
elif mode == "imports":  # imports <bash-guard.py>: stdlib only, no process or network, the 3.9 grammar
    src = rd(sys.argv[2])
    tree = ast.parse(src, feature_version=(3, 9))
    mods = sorted({a.name.split(".")[0] for n in ast.walk(tree) if isinstance(n, ast.Import) for a in n.names} |
                  {n.module.split(".")[0] for n in ast.walk(tree) if isinstance(n, ast.ImportFrom) and n.module})
    calls = sorted({n.attr for n in ast.walk(tree) if isinstance(n, ast.Attribute) and isinstance(n.value, ast.Name) and n.value.id == "os"
                    and (n.attr in ("system", "popen", "fork", "startfile") or n.attr.startswith(("exec", "spawn")))})
    ok = set(mods) <= {"json", "os", "re", "sys", "time", "stat", "posixpath", "glob", "fnmatch", "datetime", "itertools", "threading", "base64", "hashlib", "pathlib", "winreg"} and not calls   # hashlib and pathlib: 0.7.0 F3, imported inside the paid path only; winreg: 0.7.1 D8, inside fit_key only (a read of LongPathsEnabled)
    print("ok" if ok else "imports %s, process calls %s" % (mods, calls))
elif mode == "execsilent":   # execsilent <bash-guard.py>: until-done.py's way of reusing RULES prints nothing, and the file has one main() line to cut
    src = rd(sys.argv[2])
    if src.count("\nmain()\n") != 1:
        print("the file has %d lines that are exactly main() (until-done.py cuts them all)" % src.count("\nmain()\n"))
    else:
        ns = {}
        exec(compile(src.replace("\nmain()\n", "\n"), "bash-guard", "exec"), ns)
        print("ok" if ns.get("RULES") else "no RULES")
elif mode == "units":    # units <bash-guard.py> <empty dir>: the size caps on the functions themselves (file names too long for a temp path are not needed)
    import contextlib, io
    ns = {}
    exec(compile(rd(sys.argv[2]).replace("\nmain()\n", "\n"), "bash-guard", "exec"), ns)

    def denied(why):
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            ns["deny"](why)
        return json.loads(buf.getvalue())["hookSpecificOutput"]["permissionDecisionReason"]
    bad = []
    r = denied("z" * 5000)
    if len(r) != 2000 or not r.startswith("bash-guard: zzz") or not r.endswith("…"):
        bad.append("a 5000-character reason came out as %d characters" % len(r))
    if denied("short") != "bash-guard: short":
        bad.append("a short reason was changed")
    out, why = ns["expand_sources"](sys.argv[3], ["a" * 300])
    if out is not None or ("a" * 200 + "….") not in why or "a" * 201 in why:
        bad.append("a 300-character pattern is echoed as %r" % why[:80])
    ns["expand_by_deadline"] = lambda project, sources, deadline: ([("k" + str(i), "n" * 300 + str(i)) for i in range(12)], "")
    ns["opened_since_compaction"] = lambda tp, project, deadline: (set(), None)
    why = ns["fresh_verdict"]({"transcript_path": "t.jsonl"}, sys.argv[3], ["x"], 10 ** 12)
    if "n" * 201 in why or ("n" * 200 + "…") not in why or "and 2 more" not in why:
        bad.append("unopened file names are not cut at 200 characters")
    # the link predicate on fake lstat results: only link-like reparse points count (the name-surrogate bit of the tag), not cloud-sync ones
    import collections
    St = collections.namedtuple("St", "st_mode st_file_attributes st_reparse_tag")
    Posix = collections.namedtuple("Posix", "st_mode")
    REG, LNK, RP = 0o100644, 0o120777, 0x400
    try:
        for label, st, want in (("cloud-sync tag 0x9000001A", St(REG, RP | 0x20, 0x9000001A), False), ("cloud-sync tag 0x8000001E", St(REG, RP, 0x8000001E), False),
                                ("symlink tag 0xA000000C", St(REG, RP, 0xA000000C), True), ("mount point / junction tag 0xA0000003", St(REG, RP | 0x10, 0xA0000003), True),
                                ("no reparse attribute", St(REG, 0x20, 0), False), ("a tag without the reparse attribute", St(REG, 0x20, 0xA000000C), False),
                                ("S_ISLNK mode", St(LNK, 0, 0), True), ("plain POSIX stat", Posix(REG), False), ("POSIX symlink", Posix(LNK), True)):
            if bool(ns["is_link_stat"](st)) != want:
                bad.append("is_link_stat(%s) is not %s" % (label, want))
    except Exception as e:
        bad.append("is_link_stat: " + type(e).__name__)
    print("ok" if not bad else "; ".join(bad))
elif mode == "bounded":  # bounded <bash-guard.py> <empty dir>: the heredoc scan is capped, the deadline is a parameter
    import time
    ns = {}
    exec(compile(rd(sys.argv[2]).replace("\nmain()\n", "\n"), "bash-guard", "exec"), ns)
    bad = []
    # three shapes of 8,000 unclosed openers (the publish word last) are found in under 1 s each, measured around the stripping and
    # the match (no interpreter start in the number); the stripping is cap_strip, else gate_strip (the guard before the cap)
    strip = ns.get("cap_strip") or ns["gate_strip"]
    opens = "x <<a\n" * 8000
    for label, cmd in (("plain openers", opens + "git push"), ("openers inside $( )", 'echo "$(' + opens + 'git push)"'),
                       ("openers inside backticks", 'echo "`' + opens + 'git push`"')):
        t0 = time.perf_counter()
        hit = ns["publish_hit"](strip(cmd), ["git push"], 0, cmd)
        took = time.perf_counter() - t0
        if hit is not True or took >= 1.0:
            bad.append("8000 %s: publish_hit=%r in %.1f s (needs True in under 1 s)" % (label, hit, took))
    # a deadline already past: the gate denies (never lets a matched publish through) with the budget in the reason
    proj = sys.argv[3] + "/f2proj"
    os.makedirs(proj + "/.claude", exist_ok=True)
    with open(proj + "/.claude/smartuse.local.md", "w", encoding="utf-8", newline="\n") as fh:
        fh.write("sources: a.pdf\npublish: git push\n")
    os.environ["CLAUDE_PROJECT_DIR"] = proj
    try:
        why = ns["fresh_gate"]({"cwd": proj, "transcript_path": proj + "/t.jsonl"}, "git push", None, time.monotonic() - 1)
        if not why or "could not verify" not in why or "(source expansion over 4 s)" not in why:
            bad.append("fresh_gate with a deadline in the past returned %r" % (why,))
    except Exception as e:
        bad.append("fresh_gate(data, text, raw, deadline): " + type(e).__name__)
    # the unreadable-encoded-command flag belongs to one call: a second call in the same namespace must not inherit it
    try:
        data = {"cwd": proj, "transcript_path": proj + "/t.jsonl"}
        first = ns["fresh_gate"](data, "pwsh -enc not-base64!!", None, None, True)
        second = ns["fresh_gate"](data, "git push", None, time.monotonic() - 1, True)
        if not first or "encoded command" not in first:
            bad.append("an undecodable encoded command gave %r" % (first,))
        if not second or "encoded command" in second or "could not verify" not in second:
            bad.append("a second fresh_gate call inherited the first call's unreadable flag: %r" % (second,))
    except Exception as e:
        bad.append("per-call flag: " + type(e).__name__)
    print("ok" if not bad else "; ".join(bad))
elif mode == "linear":   # linear <bash-guard.py>: the pattern match, the state-write strip and the heredoc pre-check take time linear in the text
    import time
    ns = {}
    exec(compile(rd(sys.argv[2]).replace("\nmain()\n", "\n"), "bash-guard", "exec"), ns)
    bad = []

    def timed(label, f, want, limit=1.0):
        """True when f() gives `want` in under `limit` s (function time: no interpreter start in the number); else a note is added."""
        t0 = time.perf_counter()
        got = f()
        took = time.perf_counter() - t0
        if got != want or took >= limit:
            bad.append("%s: %r in %.2f s (needs %r in under %g s)" % (label, got, took, want, limit))
            return False
        return True

    def ps(t, pats):
        return ns["publish_hit"](ns["ps_text"](t).replace("\\", "/"), pats, 0, None, True)

    def sh(t, pats):
        return ns["publish_hit"](t, pats, 0)

    def shc(t, pats):   # the Bash path of the gate (0.7.0 F8): the comments are blanked, then the text is read
        return ns["publish_hit"](ns["strip_comments"](t), pats, 0)
    # (label, function, wanted): each family is run at 24 KB and at 96 KB; a family that is already slow at 24 KB is not run at 96 KB
    for label, mk in (
            ("PowerShell: heads then a publish", lambda n: (lambda: ps("Write-Output " + "git " * n + "; git push", ["git push"]), True)),
            ("PowerShell: heads, no publish", lambda n: (lambda: ps("Write-Output " + "git " * n, ["git push"]), False)),
            ("PowerShell: Start-Process heads, no publish", lambda n: (lambda: ps("Start-Process " + "git " * n, ["git push"]), False)),
            ("PowerShell: Start-Process heads then the argument", lambda n: (lambda: ps("Start-Process git -ArgumentList " + "git " * n + " push", ["git push"]), True)),
            ("PowerShell: a string piped into iex", lambda n: (lambda: ps("'" + "git " * n + "push' | iex", ["git push"]), True)),
            ("Bash: runner words then a publish", lambda n: (lambda: sh("uv run " + "x " * n + "python send.py", ["python send.py"]), True)),
            ("Bash: runner words, no publish", lambda n: (lambda: sh("uv run " + "python " * n, ["python send.py"]), False)),
            ("Bash: a chain of wrappers", lambda n: (lambda: sh("env " * n + "uv publish", ["uv publish"]), True)),
            ("Bash: a chain of runners", lambda n: (lambda: sh("uv " * n + "x", ["uv publish"]), False)),
            ("PowerShell: many lines, an apostrophe in each", lambda n: (lambda: ps("# it's\n" * (n // 2) + "git push\n# it's", ["git push"]), True)),
            ("Bash: 17 heredocs read as code, many lines", lambda n: (lambda: sh("x <<a\n" * 17 + "# it's\n" * (n // 2) + "git push\n# it's", ["git push"]), True)),
            ("Bash: many comment lines, an apostrophe in each, then a publish", lambda n: (lambda: shc("# it's\n" * (n // 2) + "git push\n# it's", ["git push"]), True)),
            ("Bash: many comment lines, an apostrophe in each, no publish", lambda n: (lambda: shc("# it's\n" * (n // 2) + "git status\n# it's", ["git push"]), False)),
            ("Bash: a comment after every separator, then a publish", lambda n: (lambda: shc("git status; # it's\n" * (n // 4) + "git push\n# it's", ["git push"]), True)),
            ("Bash: many quoted words that hold a #", lambda n: (lambda: shc("echo 'a # b' \"c # d\" $'e # f' $# ${#x}; " * (n // 8) + "git push", ["git push"]), True)),
            ("strip_comments: substitutions and quotes opened and never closed", lambda n: (lambda: bool(ns["strip_comments"]("$(\"" * (n // 2) + "# it's\ngit push")), True)),
            ("strip_comments: substitutions and quotes nested and closed", lambda n: (lambda: bool(ns["strip_comments"]("echo \"$(" * (n // 8) + "# c\n" + ")\"" * (n // 8) + "\ngit push")), True)),
            ("strip_comments: heredocs under the cap, comment lines between", lambda n: (lambda: bool(ns["strip_comments"]("cat <<E\nx\nE\n# it's\n" * 8 + "# it's\n" * (n // 2) + "git push\n# it's")), True)),
            ("strip_comments: backticks, parentheses and braces", lambda n: (lambda: bool(ns["strip_comments"]("`(${" * (n // 4) + "# it's\ngit push")), True)),
            ("strip_comments: backslashes and quotes", lambda n: (lambda: bool(ns["strip_comments"]("\\' \"\\\"' # \\\n" * (n // 8) + "git push")), True))):
        for size, n in (("24 KB", 6000), ("96 KB", 24000)):
            f, want = mk(n)
            if not timed("%s, %s" % (label, size), f, want):
                break
    # 0.7.0 F8: 30 KB of comment lines, an apostrophe in each, decided in under 1 s; and the quote in a comment hides nothing
    timed("strip_comments: 30 KB of comment lines then a publish", lambda: shc("# it's ready\n" * 2401 + "git push\n# it's", ["git push"]), True)
    timed("strip_comments: 30 KB of comment lines, no publish", lambda: shc("# it's ready\n" * 2401 + "git status\n# it's", ["git push"]), False)
    timed("strip_comments: the text an ordinary command has (no #) is returned as it is", lambda: ns["strip_comments"]("git status") == "git status", True)
    # the heredoc opener with a very long delimiter: read as code, not scanned; found at 96 KB too
    for body in (6000, 24000):
        cmd = "cat <<" + "a" * 12000 + "\n" + "x\n" * body + "git push"
        timed("one heredoc opener with a 12,000-character delimiter, %d lines" % body, lambda: ns["publish_hit"](ns["cap_strip"](cmd), ["git push"], 0, cmd), True)
    # 16 unterminated openers with 64-character delimiters (the worst shape of the pre-check): read as code, found at 96 and 128 KB
    DL = "D" * 64
    for size, filler in (("96 KB", "x\n"), ("128 KB", "x\n"), ("128 KB, delimiter-like lines", "D" * 63 + "b\n")):
        cmd = "git push\necho " + " ".join(["<<" + DL] * 16) + "\n" + filler * ((131072 if size.startswith("128") else 98304) // len(filler))
        timed("16 unterminated openers with 64-character delimiters, %s" % size, lambda: ns["publish_hit"](ns["cap_strip"](cmd), ["git push"], 0, cmd), True)
    # one heredoc budget per command: 16 $( ) bodies, each holding openers whose delimiter lengths times the body length stay just under
    # HEREDOC_BUDGET (so no body is over the budget on its own) while the command as a whole is far over it. The command is decided as
    # read-as-code once and every body inherits that, so the bodies are not each scanned for heredocs. 125 KB and 250 KB, no publish word
    # (the whole command is read), then the same with a publish after the bodies.
    def nested_bodies(each, openers, last):
        head = "echo " + " ".join(["<<" + "D" * 64] * openers) + "\n"
        body = head + ("x" * 63 + "\n") * ((each - len(head)) // 64)
        return "".join('echo "$(%s)"\n' % body for _ in range(16)) + last
    for size, each, openers in (("125 KB", 7800, 16), ("250 KB", 15600, 7)):
        for last, want in (("git status", False), ("git push", True)):
            cmd = nested_bodies(each, openers, last)
            timed("16 nested $( ) bodies just under the heredoc budget each, %s, then %s" % (size, last),
                  lambda: ns["publish_hit"](ns["cap_strip"](cmd), ["git push"], 0, cmd), want, 1.5)
    # the same bodies with the publish inside one body's substitution (an apostrophe line, read with quotes as plain characters when a text
    # is read as it stands): found, and no slower than the bound above
    for size, each, openers in (("125 KB", 7800, 16), ("250 KB", 15600, 7)):
        head = "echo " + " ".join(["<<" + "D" * 64] * openers) + "\n"
        body = head + ("x" * 63 + "\n") * ((each - len(head)) // 64)
        for line, want in (("it's $(git push) don't", True), ("it's $(git status) don't", False),
                           ("cat <<EOF\nit's $(git push) don't\nEOF", True), ("cat <<EOF\nit's $(git status) don't\nEOF", False)):
            cmd = "".join('echo "$(%s)"\n' % (body + (line if k == 9 else "")) for k in range(16))
            timed("16 nested $( ) bodies just under the heredoc budget each, %s, %s inside one body" % (size, line.replace("\n", " ")[:32]),
                  lambda: ns["publish_hit"](ns["cap_strip"](cmd), ["git push"], 0, cmd), want, 1.5)
    # ps_text: a left-to-right scan of single quotes, double quotes, backticks, here-strings and comments, 96 KB of them mixed
    mix = "git commit -m 'a `b`' ; Write-Host \"c `\"d`\" it's\" ; @'\nq's `x\n'@ # e'f\n<# g'h #> ''`'' \"\"\n"
    timed("ps_text: 96 KB of mixed quotes, backticks, here-strings and comments", lambda: bool(ns["ps_text"](mix * (98304 // len(mix)))), True)
    timed("ps_text: 96 KB of single quotes with backticks", lambda: bool(ns["ps_text"]("'a`'" * 24576)), True)
    timed("ps_text: 24,000 unterminated here-string openers", lambda: bool(ns["ps_text"]("@'\n" * 24000)), True)
    # the state-write strip: a plain argument that cannot be split in a hurry, at a length that took over 10 s before; the shape stays data
    st = 'bash "/p/hooks/py.sh" "/p/hooks/ledger.py" --unit 3 status=done note='
    for plain in (12, 4000, 100000):
        c = st + "a" * plain + " && git push"
        if not timed("state write, %d plain characters then && git push" % plain, lambda: ns["strip_state_args"](c) == c, True):
            break
    ok_c = st + "a" * 100000 + " 'git push was refused'"
    timed("state write, a 100,000-character plain argument and a quoted note", lambda: "git push" not in ns["strip_state_args"](ok_c), True)
    print("ok" if not bad else "; ".join(bad))
elif mode == "hooks":    # hooks <hooks.json>
    d = json.loads(rd(sys.argv[2]))
    pre = d["hooks"]["PreToolUse"]
    bg = [e for e in pre if any("bash-guard.py" in h["command"] for h in e["hooks"])]
    bash = [e for e in pre if e.get("matcher") == "Bash|PowerShell|Monitor"]   # 0.7.0 F3 (D-YK12): a Monitor command is a shell command to the guard
    pub = [e for e in bg if e.get("matcher") == "mcp__.*(upload|send|publish|post|share|submit).*"]
    others = [(e.get("matcher"), re.search(r"hooks/([a-z-]+)\.py", e["hooks"][0]["command"]).group(1), e["hooks"][0].get("timeout")) for e in pre if e not in bg]
    good = (len(bash) == 1 and len(bash[0]["hooks"]) == 1 and len(pub) == 1 and len(bg) == 2 and len(pub[0]["hooks"]) == 1
            and pub[0]["hooks"][0]["command"] == bash[0]["hooks"][0]["command"] and pub[0]["hooks"][0].get("timeout") == 10
            and pub[0]["hooks"][0].get("type") == "command"
            and sorted(others, key=str) == sorted([("Write|Edit|MultiEdit|NotebookEdit", "file-guard", 10), ("*", "heartbeat", 5)], key=str))
    print("ok" if good else "PreToolUse: bash-guard %r, others %r" % ([(e.get("matcher"), e["hooks"][0].get("timeout")) for e in bg], others))
PY

py "$D/mk.py" "$(wp "$D/c")" "$MSYS" "$(wp "$BG")" </dev/null || { echo "FAIL could not build the synthetic cases"; exit 1; }
[ -s "$D/c/order.txt" ] || { echo "FAIL the synthetic cases are missing"; exit 1; }

# --- drive the guard once per case; the answers go to $D/r (outside the cases, so the "nothing written" snapshot is of the inputs only)
py "$D/chk.py" snap "$D/c" > "$D/snap.before" </dev/null
for n in $(cat "$D/c/order.txt"); do
  c="$D/c/$n"; gd="$G"; [ -f "$c/guard" ] && gd=$(cat "$c/guard")
  E=(env -u CLAUDE_PROJECT_DIR)
  [ -f "$c/env" ] && E=(env "CLAUDE_PROJECT_DIR=$(cat "$c/env")")
  R=(bash "$H/py.sh")
  [ -f "$c/pyenc" ] && { E+=("PYTHONUTF8=1" "PYTHONIOENCODING=$(cat "$c/pyenc")"); R=("$REAL"); }   # 0.7.5 F3: a case with a code page starts the interpreter itself, the way hooks started before 0.7.5 (the launcher's -I ignores PYTHONIOENCODING)
  for try in 1 2; do   # a case with a time limit gets a second go: the laptop's interpreter start alone can take seconds under load, a gate stalled on the network takes tens of seconds every time
    t0=$(date +%s)
    "${E[@]}" "${R[@]}" "$gd" < "$c/event.json" > "$D/r/$n.out" 2> "$D/r/$n.err"; echo $? > "$D/r/$n.rc"
    echo $(( $(date +%s) - t0 )) > "$D/r/$n.secs"
    [ "$(grep -o '"max": [0-9]*' "$c/meta.json" | grep -o '[0-9]*$')" -gt "$(cat "$D/r/$n.secs")" ] 2>/dev/null && break
    grep -q '"max": [1-9]' "$c/meta.json" || break
  done
done
py "$D/chk.py" results "$D/c" "$D/r" </dev/null > "$D/results.txt"
cat "$D/results.txt"
grep -q '^FAIL' "$D/results.txt" && fail=1
while IFS= read -r l; do [ -n "$l" ] && skip "the link cases: $l"; done < "$D/c/skipped.txt"
[ "$(grep -c '^PASS\|^FAIL' "$D/results.txt")" = "$(grep -c . "$D/c/order.txt")" ] && ok "every case printed exactly one result ($(grep -c . "$D/c/order.txt") cases)" || ko "some case printed no result line"

# --- the 2 MB transcript: the pass has a 3 s budget of its own and a pass over it ends in an allow, not a "could not verify" deny
#     (above). The wall time here is mostly the laptop's Python start (0.4 to 3.6 s, sometimes more under load), so it only has to stay sane.
for n in a_big_2mb d_big_2mb_one_unopened; do
  sz=$(wc -c < "$D/c/$n/t.jsonl" | tr -d ' '); s=$(cat "$D/r/$n.secs")
  if [ "$sz" -gt 2000000 ] && [ "$s" -lt 30 ]; then ok "$n: transcript of $sz bytes decided in $s s (interpreter start included; hook timeout 10 s)"; else ko "$n: transcript of $sz bytes, $s s (needs > 2 MB and < 30 s)"; fi
done

# --- nothing is written: not in the project, not in the state dir
py "$D/chk.py" snap "$D/c" > "$D/snap.after" </dev/null
cmp -s "$D/snap.before" "$D/snap.after" && ok "no file was created, changed or removed in any project dir (adapter, sources, transcript)" || ko "the gate wrote into a project dir: $(diff "$D/snap.before" "$D/snap.after" | head -3 | tr '\n' ' ')"
[ -z "$(ls -A "$HOME/.claude/smartuse" | grep -v '^interpreter$')" ] && ok "no state file in ~/.claude/smartuse (the launcher's interpreter hint aside)" || ko "state written: $(ls -A "$HOME/.claude/smartuse")"

# --- structure
r=$(py "$D/chk.py" imports "$G" </dev/null); [ "$r" = ok ] && ok "stdlib only (json os re sys time stat fnmatch datetime threading), no process call, Python 3.9 grammar" || ko "imports: $r"
mkdir -p "$D/empty"; r=$(py "$D/chk.py" units "$G" "$(wp "$D/empty")" </dev/null 2>&1 | tail -1); [ "$r" = ok ] && ok "unit checks on the functions: a value echoed in a reason is cut at 200 characters, a whole reason at 2,000; only link-like reparse points are links" || ko "size caps: $r"
r=$(py "$D/chk.py" bounded "$G" "$(wp "$D/empty")" </dev/null 2>&1 | tail -1); [ "$r" = ok ] && ok "bounded scan: three 8,000-opener shapes found in under 1 s each; a deadline in the past denies ('source expansion over 4 s')" || ko "bounded scan: $r"
r=$(py "$D/chk.py" linear "$G" </dev/null 2>&1 | tail -1); [ "$r" = ok ] && ok "linear time: ten shapes of 6,000 and 24,000 words (PowerShell heads, Start-Process, iex, runner and wrapper chains, apostrophe lines), a 12,000-character heredoc delimiter and a state-write argument of 100,000 characters each decided in under 1 s; 16 nested bodies just under the heredoc budget each (125 KB and 250 KB) in under 1.5 s" || ko "linear time: $r"
r=$(py "$D/chk.py" execsilent "$G" </dev/null); [ "$r" = ok ] && ok "until-done.py's exec of this file without main() prints nothing and yields RULES" || ko "exec without main(): $r"
r=$(py "$D/chk.py" hooks "$H/hooks.json" </dev/null); [ "$r" = ok ] && ok "hooks.json: one Bash|PowerShell|Monitor entry, one mcp__ entry (same command, timeout 10), file-guard and heartbeat entries unchanged" || ko "hooks.json: $r"

[ $fail = 0 ] && echo "ALL PASS" || { echo "FAILURES"; exit 1; }
