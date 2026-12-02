#!/usr/bin/env python3
"""track-drive.py: the Python side of track-test.sh (hooks/track.py, P1 capture). Started through hooks/py.sh, so it runs on the same Python the hooks do.
Modes:
  unit <track.py> <cases-track.txt> <tmp>   the unit cases, in this one process (track.py loaded as a module; no launcher start per case)
  pins <plugin-root>                         the hooks.json, skill and all.sh pins of track
  mk   <tmp>                                 the synthetic transcripts and hook events of the integration cases, under <tmp>/t and <tmp>/ev
  inbox <state-dir>                          the inbox rows as `id|state|prompt_id|text` (a newline in the text written \\n)
  cursor <state-dir>                         the Stop pass bookkeeping, one `session|offset` line per session
Every line printed by `unit` is `PASS <label>`, `FAIL <label>: <why>` or `SKIP <label>`; the exit code is 1 when any case failed.
All text is synthetic (yk dummy text); every folder is under <tmp>; HOME and USERPROFILE are set to <tmp>/home before the hook is loaded.
"""
import ast, collections, importlib.machinery, io, json, os, pathlib, re, shutil, subprocess, sys, threading, time, types

SEQ = [0]


def uid():
    SEQ[0] += 1
    return "00000000-0000-4000-8000-%012d" % SEQ[0]


def ts(n=0):
    return "2026-12-02T10:%02d:%02d.000Z" % ((n // 60) % 60, n % 60)


class T(object):
    """One synthetic transcript, records in the shapes Claude Code 2.1.334 writes (docs/plans/auto-tracking.md section 5a, E1)."""

    def __init__(self, session="s-yk1"):
        self.rows, self.n, self.session = [], 0, session

    def add(self, r):
        self.n += 1
        r.setdefault("timestamp", ts(self.n))
        r.setdefault("sessionId", self.session)
        self.rows.append(r)
        return r

    def user(self, text, pid, **kw):
        r = {"parentUuid": None, "isSidechain": False, "promptId": pid, "type": "user", "message": {"role": "user", "content": text}, "uuid": uid(),
             "permissionMode": "default", "promptSource": "sdk", "rowSource": "local", "turnOrigin": "sdk", "turnPromptId": pid, "userType": "external"}
        r.update(kw)
        return self.add(r)

    def result(self, pid, **kw):
        r = {"parentUuid": None, "isSidechain": False, "promptId": pid, "type": "user", "uuid": uid(), "userType": "external",
             "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "toolu_yk1", "content": "yk output"}]}}
        r.update(kw)
        return self.add(r)

    def assistant(self, text="yk reply"):
        return self.add({"parentUuid": None, "isSidechain": False, "type": "assistant", "uuid": uid(), "message": {"role": "assistant", "content": [{"type": "text", "text": text}]}})

    def queue(self, op, content=None, **kw):
        r = {"type": "queue-operation", "operation": op}
        if content is not None:
            r["content"] = content
        r.update(kw)
        return self.add(r)

    def attach(self, prompt, cu, **kw):
        a = {"type": "queued_command", "prompt": prompt, "source_uuid": cu, "delivery_id": uid(), "commandMode": "prompt", "rowSource": "local"}
        a.update(kw)
        return self.add({"parentUuid": None, "isSidechain": False, "attachment": a, "type": "attachment", "uuid": uid()})

    def midturn(self, text, pid):
        """A message typed while a turn runs: an enqueue, an attachment, a tool result of the same turn, a remove (absorbed_mid_turn). No user record, no promptId of its own."""
        cu = uid()
        self.queue("enqueue", text)
        self.attach(text, cu)
        self.result(pid)
        self.queue("remove", text, reason="absorbed_mid_turn", commandUuid=cu, deliveryId=uid())

    def prompt(self, text, pid):
        """A prompt typed at an idle prompt: enqueue, dequeue, one user record."""
        self.queue("enqueue", text)
        self.queue("dequeue")
        return self.user(text, pid)

    def write(self, path, tail=None):
        data = "".join(json.dumps(r, separators=(",", ":"), ensure_ascii=False) + "\n" for r in self.rows)
        with open(path, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(data + (tail or ""))
        return path


MID = "yk also: mention the print library"
IDEA = "yk idea: export the report as a PDF"


def build_main(path, session="s-yk1", pid="p-yk-1"):
    """The integration transcript: two human messages (a typed prompt and a mid-turn one) among everything that is not one."""
    t = T(session)
    t.prompt(IDEA, pid)
    t.assistant("yk reply one")
    t.result(pid)
    t.midturn(MID, pid)
    t.user("Stop hook feedback:\nyk card gate: say what ran", pid, isMeta=True, rowSource="hook", promptSource=None, turnOrigin=None)
    cu = uid()
    t.queue("enqueue", '<agent-message from="yk-agent"> [Subagent hand-back] yk report')
    t.attach('<agent-message from="yk-agent"> [Subagent hand-back] yk report', cu, origin={"kind": "peer", "from": "yk-agent"}, commandMode="prompt")
    t.queue("remove", '<agent-message from="yk-agent">', reason="absorbed_mid_turn", commandUuid=cu, deliveryId=uid())
    t.user('<agent-message from="yk-agent"> [Subagent hand-back] yk report', "p-yk-2", isMeta=True, rowSource="peer", origin={"kind": "peer", "from": "yk-agent"}, promptSource=None, turnOrigin=None)
    t.user("yk peer words that look human", "p-yk-2", rowSource="peer")
    t.user("yk task words that look human", "p-yk-3", rowSource="task_notification")
    t.queue("enqueue", "<task-notification>\n<task-id>yk1</task-id>\n</task-notification>")
    t.queue("dequeue")
    t.user("<task-notification>\n<task-id>yk1</task-id>\n</task-notification>", "p-yk-3", rowSource="recorded", turnOrigin="task_notification", promptSource="system",
           origin={"kind": "task-notification", "producer": "session-task"})
    t.user("yk sidechain words that look human", pid, isSidechain=True)
    t.user("<command-message>yk:cmd</command-message>\n<command-name>/yk:cmd</command-name>", "p-yk-4")
    t.user("This session is being continued from a previous conversation yk", "p-yk-5", isCompactSummary=True, isMeta=True)
    t.user("yk reminder", "p-yk-5", isMeta=True, rowSource="recorded", promptSource="system", turnOrigin=None)
    t.assistant("yk reply two")
    return t.write(path)


def ev(kind, session, cwd, tp=None, prompt=None, pid=None, **kw):
    d = {"hook_event_name": kind, "session_id": session, "transcript_path": tp or "", "cwd": cwd, "permission_mode": "default"}
    if kind == "UserPromptSubmit":
        d["prompt"], d["prompt_id"] = prompt, pid
    else:
        d["stop_hook_active"], d["last_assistant_message"] = False, "yk reply two"
    d.update(kw)
    return d


def dump(path, obj):
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(obj, fh, ensure_ascii=False)
    return path


def read_rows(sdir):
    out = []
    try:
        with open(os.path.join(str(sdir), "inbox.jsonl"), "rb") as fh:
            for raw in fh:
                try:
                    out.append(json.loads(raw.decode("utf-8")))
                except Exception:
                    pass
    except OSError:
        pass
    return out


# ---------------------------------------------------------------- mode mk / inbox / cursor

def mode_mk(tmp):
    os.makedirs(os.path.join(tmp, "t"), exist_ok=True)
    os.makedirs(os.path.join(tmp, "ev"), exist_ok=True)
    p1, p2, p0 = [os.path.join(tmp, n) for n in ("proj", "proj2", "proj0")]
    for p in (p1, p2, p0):
        os.makedirs(os.path.join(p, ".claude"), exist_ok=True)
    for p in (p1, p2):
        with open(os.path.join(p, ".claude", "smartuse.local.md"), "w", encoding="utf-8", newline="\n") as fh:
            fh.write("# yk adapter\ntrack: docs/track\n")
    with open(os.path.join(p0, ".claude", "smartuse.local.md"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("# yk adapter without the switch\nhandoff: STATUS.md\ntrack_claims: off\n")
    tp1 = build_main(os.path.join(tmp, "t", "main.jsonl"), "s-yk1", "p-yk-1")
    tp2 = build_main(os.path.join(tmp, "t", "second.jsonl"), "s-yk2", "p-yk-1")
    tp0 = build_main(os.path.join(tmp, "t", "off.jsonl"), "s-yk0", "p-yk-1")
    E = os.path.join(tmp, "ev")
    dump(os.path.join(E, "ups-idea.json"), ev("UserPromptSubmit", "s-yk1", p1, tp1, IDEA, "p-yk-1"))
    dump(os.path.join(E, "ups-g.json"), ev("UserPromptSubmit", "s-yk1", p1, tp1, "g", "p-yk-6"))
    dump(os.path.join(E, "ups-q.json"), ev("UserPromptSubmit", "s-yk1", p1, tp1, "yk: what is open?", "p-yk-7"))
    dump(os.path.join(E, "ups-slash.json"), ev("UserPromptSubmit", "s-yk1", p1, tp1, "/smartuse:track", "p-yk-8"))
    dump(os.path.join(E, "ups-task.json"), ev("UserPromptSubmit", "s-yk1", p1, tp1, "<task-notification>\n<task-id>yk1</task-id>", "p-yk-3"))
    dump(os.path.join(E, "ups-agent.json"), ev("UserPromptSubmit", "s-yk1", p1, tp1, '<agent-message from="yk-agent"> hand-back', "p-yk-2"))
    dump(os.path.join(E, "ups-sub.json"), ev("UserPromptSubmit", "s-yk1", p1, tp1, "yk subagent words", "p-yk-9", agent_id="a-yk-1", agent_type="Explore"))
    dump(os.path.join(E, "stop-1.json"), ev("Stop", "s-yk1", p1, tp1))
    dump(os.path.join(E, "stop-2.json"), ev("Stop", "s-yk2", p2, tp2))
    dump(os.path.join(E, "stop-sub.json"), ev("Stop", "s-yk1", p1, tp1, agent_id="a-yk-1"))
    dump(os.path.join(E, "stop-0.json"), ev("Stop", "s-yk0", p0, tp0))
    dump(os.path.join(E, "ups-0.json"), ev("UserPromptSubmit", "s-yk0", p0, tp0, IDEA, "p-yk-1"))
    dump(os.path.join(E, "ups-0b.json"), ev("UserPromptSubmit", "s-yk0", os.path.join(tmp, "nowhere"), tp0, IDEA, "p-yk-1"))
    print("OK")


def mode_inbox(sdir):
    for r in read_rows(sdir):
        print("%s|%s|%s|%s" % (r.get("id"), r.get("state"), r.get("prompt_id"), str(r.get("text")).replace("\n", "\\n")))


def mode_cursor(sdir):
    try:
        d = json.load(open(os.path.join(sdir, "track-pass.json"), encoding="utf-8"))
        for k, v in sorted((d.get("passes") or {}).items()):
            print("%s|%s" % (k, v.get("offset")))
    except OSError:
        pass



# ---------------------------------------------------------------- mode pins

def mode_pins(root):
    """The files around the hook: hooks.json (22 commands, track on UserPromptSubmit and Stop only), the skill, all.sh."""
    fails = []
    nl = chr(10)

    def check(label, fn):
        try:
            fn()
            print("PASS " + label)
        except BaseException as e:
            fails.append(label)
            print("FAIL %s: %s %s" % (label, type(e).__name__, str(e)[:300].replace(nl, " ")))
    D = chr(36)   # a dollar sign: the plugin root variable is written as text in the files read below
    want = 'bash -p "' + D + '{CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "' + D + '{CLAUDE_PLUGIN_ROOT}/hooks/track.py"'

    def hooks():
        h = json.load(open(os.path.join(root, "hooks", "hooks.json"), encoding="utf-8"))["hooks"]
        n = sum(len(ent.get("hooks", [])) for ents in h.values() for ent in ents)
        assert n == 22, "%d commands, wanted 22 (the 20 of 0.7.9 and the two of track)" % n
        found = {}
        for ev, ents in h.items():
            for ent in ents:
                for hd in ent.get("hooks", []):
                    if "track.py" in hd.get("command", ""):
                        assert hd["command"] == want and hd.get("type") == "command" and hd.get("timeout") == 5 and (hd.get("async") is True if ev == "UserPromptSubmit" else not hd.get("async")) and "matcher" not in ent, "%s: %r (UserPromptSubmit async, Stop blocking)" % (ev, hd)
                        found.setdefault(ev, []).append(ent["hooks"].index(hd))
        assert sorted(found) == ["Stop", "UserPromptSubmit"] and all(len(v) == 1 for v in found.values()), found
        cmds = lambda ev: [re.search(r"hooks/([a-z-]+)[.]py", hd["command"]).group(1) for hd in h[ev][0]["hooks"]]
        assert cmds("UserPromptSubmit") == ["heartbeat", "track"], cmds("UserPromptSubmit")
        assert cmds("Stop") == ["ledger", "until-done", "wait-gate", "heartbeat", "track"], cmds("Stop")
        assert len(h["Stop"]) == 1 and len(h["UserPromptSubmit"]) == 1
    check("hooks.json: 22 commands; track.py runs on UserPromptSubmit (after heartbeat) and on Stop (after heartbeat), as bash -p py.sh track.py, timeout 5, async on the prompt (E3: it waited over 0.5 s) and blocking on Stop, nowhere else", hooks)

    def skill():
        t = open(os.path.join(root, "skills", "track", "SKILL.md"), encoding="utf-8", newline="").read().replace(chr(13) + nl, nl)
        m = re.match(r"---" + nl + "(.*?)" + nl + "---", t, re.S)
        assert m, "no frontmatter"
        fm = m.group(1)
        assert re.search(r"^name: track$", fm, re.M), "name"
        assert re.search(r"^description: .{40,}", fm, re.M), "description"
        q = chr(34)
        launch = "bash " + q + D + "{CLAUDE_PLUGIN_ROOT}/hooks/py.sh" + q + " " + q + D + "{CLAUDE_PLUGIN_ROOT}/hooks/track.py" + q + " --list"
        grant = "  - 'Bash(" + launch + ")'"
        assert (fm + nl).count("allowed-tools:" + nl + grant + nl) == 1 and fm.count("allowed-tools") == 1 and (fm + nl).split(grant + nl, 1)[1].lstrip(" ").startswith("-") is False, "allowed-tools is not exactly the one grant: the launcher, track.py, --list"
        line = "!`" + launch + " || true`"
        assert t.count(line) == 1 and len(re.findall(r"(?:^|(?<=\s))!`", t, re.M)) == 1, "the one `!` line"
        assert "ARGUMENTS" not in t and "argument-hint" not in fm, "the skill takes no words in P1"
    check("skills/track/SKILL.md: name, description, one grant (launcher, track.py, --list), one `!` line that prints --list", skill)

    def allsh():
        t = open(os.path.join(root, "hooks", "tests", "all.sh"), encoding="utf-8").read()
        assert re.search(r'^NAMES="[^"]*\btrack\b[^"]*"', t, re.M), "track is not in NAMES"
        assert "track-test.sh" in t, "all.sh does not know track-test.sh"
    check("all.sh: track is in NAMES and its script is track-test.sh", allsh)
    sys.exit(1 if fails else 0)


# ---------------------------------------------------------------- mode unit

def mode_unit(hook, cases, tmp):
    home = os.path.join(tmp, "home")
    os.makedirs(home, exist_ok=True)
    os.environ["HOME"] = os.environ["USERPROFILE"] = home   # never the real profile, whatever the caller exported
    os.environ.pop("CLAUDE_PROJECT_DIR", None)
    results = []
    M, loaderr = None, ""
    try:
        loader = importlib.machinery.SourceFileLoader("track_under_test", hook)
        M = types.ModuleType("track_under_test")
        M.__file__ = hook
        sys.modules["track_under_test"] = M
        exec(loader.get_code("track_under_test"), M.__dict__)
    except BaseException as e:   # a missing or broken hook: every case below fails with this reason (the red run)
        M, loaderr = None, "%s: %s" % (type(e).__name__, str(e)[:120])
    work = os.path.join(tmp, "u")
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(work)
    counter = [0]

    def mkproj(name, adapter="track: docs/track\n", sub=None):
        counter[0] += 1
        p = pathlib.Path(work) / ("%s-%d" % (name, counter[0]))
        (p / ".claude").mkdir(parents=True)
        if adapter is not None:
            with open(p / ".claude" / "smartuse.local.md", "w", encoding="utf-8", newline="\n") as fh:   # not Path.write_text(newline=): that is Python 3.10+
                fh.write(adapter)
        return p

    def state_rows(p):
        return read_rows(M.state_dir(p))

    class Skip(Exception):
        pass

    registry = []

    def case(label):
        def deco(fn):
            registry.append((label, fn))
            return fn
        return deco

    def event(p, text, session="s-u", pid="p-u", **kw):
        d = {"hook_event_name": "UserPromptSubmit", "session_id": session, "prompt_id": pid, "prompt": text, "cwd": str(p), "transcript_path": ""}
        d.update(kw)
        return d

    def stopev(p, tp, session="s-u", **kw):
        d = {"hook_event_name": "Stop", "session_id": session, "transcript_path": str(tp), "cwd": str(p), "stop_hook_active": False}
        d.update(kw)
        return d

    def quiet(fn, *a):
        old, out = sys.stdout, io.StringIO()
        sys.stdout = out
        try:
            fn(*a)
        finally:
            sys.stdout = old
        return out.getvalue()

    # ---- ids
    @case("ids: two writers, 1,000 rounds each, one process: M-0001 to M-2000 in order, no gap, no twin")
    def _():
        p = mkproj("race")
        sdir, errs, bar = M.state_dir(p), [], threading.Barrier(2)
        real_max = M.inbox_max_id

        def slow_max(path):   # a slow disk between "read the highest id" and "write the row": without the lock the two writers would take the same id
            v = real_max(path)
            time.sleep(0.001)
            return v
        M.inbox_max_id = slow_max

        def w(tag):
            try:
                for i in range(1000):
                    bar.wait(timeout=60)
                    rows = M.capture(sdir, None, [{"session_id": tag, "prompt_id": "p%d" % i, "text": "yk %s %d" % (tag, i)}])
                    assert len(rows) == 1, "capture returned %r" % (rows,)
            except BaseException as e:
                errs.append("%s: %r" % (tag, e))
                bar.abort()
        ts_ = [threading.Thread(target=w, args=(t,)) for t in ("a", "b")]
        try:
            for t in ts_:
                t.start()
            for t in ts_:
                t.join(300)
        finally:
            M.inbox_max_id = real_max
        assert not errs, errs[:2]
        ids = [r["id"] for r in read_rows(sdir)]
        assert ids == ["M-%04d" % k for k in range(1, 2001)], "ids differ: %d rows, first bad at %s" % (len(ids), next((i for i, (a, b) in enumerate(zip(ids, ["M-%04d" % k for k in range(1, 2001)])) if a != b), "-"))
        assert {r["text"] for r in read_rows(sdir)} == {"yk %s %d" % (t, i) for t in "ab" for i in range(1000)}, "a text was lost or doubled"

    @case("ids: never below the highest M- id in the inbox, nor in IDEAS.md, DECISIONS.md or TASKS.md under the track folder")
    def _():
        p = mkproj("floor")
        sdir = M.state_dir(p)
        sdir.mkdir(parents=True)
        (sdir / "inbox.jsonl").write_text('{"id":"M-0900","at":"x","session_id":"s","prompt_id":"p","text":"yk","state":"unfiled"}\n', encoding="utf-8")
        r = M.capture(sdir, None, [{"session_id": "s", "prompt_id": "p1", "text": "yk one"}])
        assert r[0]["id"] == "M-0901", r[0]["id"]
        folder = p / "docs" / "track"
        folder.mkdir(parents=True)
        (folder / "IDEAS.md").write_text("- I-0001 | open | 2026-12-02 | yk idea | note M-0950\n", encoding="utf-8")
        (folder / "TASKS.md").write_text("- T-0001 | todo | 2026-12-02 | yk | plan x | M-0007\n", encoding="utf-8")
        (folder / "DECISIONS.md").write_text("- D-0001 | picked | 2026-12-02 | yk | answer M-1203\n", encoding="utf-8")
        st, f = M.track_folder(p, "docs/track")
        assert st == "ok" and f is not None, (st, f)
        r = M.capture(sdir, f, [{"session_id": "s", "prompt_id": "p2", "text": "yk two"}])
        assert r[0]["id"] == "M-1204", r[0]["id"]
        (sdir / "inbox.jsonl").write_text("", encoding="utf-8")   # an emptied inbox: the record files still hold the floor (they name M-1203, so the next is M-1204)
        r = M.capture(sdir, f, [{"session_id": "s", "prompt_id": "p3", "text": "yk three"}])
        assert r[0]["id"] == "M-1204", r[0]["id"]

    @case("ids: a last row longer than 64 KB does not hide the highest id")
    def _():
        p = mkproj("bigrow")
        sdir = M.state_dir(p)
        sdir.mkdir(parents=True)
        with open(sdir / "inbox.jsonl", "w", encoding="utf-8", newline="\n") as fh:
            fh.write('{"id":"M-0005","text":"yk"}\n{"id":"M-0006","text":"' + "x" * 150000 + '"}\n')
        r = M.capture(sdir, None, [{"session_id": "s", "prompt_id": "p", "text": "yk"}])
        assert r[0]["id"] == "M-0007", r[0]["id"]

    # ---- the table
    rows_ = []
    for ln in open(cases, encoding="utf-8"):
        ln = ln.rstrip("\n")
        if ln.strip() and not ln.startswith("#"):
            rows_.append(ln.split("|||"))
    unesc = lambda s: s.replace("\\n", "\n").replace("\\t", "\t").replace("\\s", " ")

    @case("table: %d cases of cases-track.txt (auto-ack, the asked-decision exception, injected text) decided as written" % len(rows_))
    def _():
        bad = []
        for kind, text, want in rows_:
            got = M.decide(unesc(text), kind == "asked")
            if got != want:
                bad.append("%s %r -> %s (wanted %s)" % (kind, unesc(text)[:40], got, want))
        assert not bad, "; ".join(bad[:4])
        assert len(rows_) >= 65, "only %d cases" % len(rows_)

    @case("table: the same cases through the whole hook (an event in, the inbox out), with and without an asked decision in DECISIONS.md")
    def _():
        bad = []
        for asked in (False, True):
            p = mkproj("tbl")
            folder = p / "docs" / "track"
            folder.mkdir(parents=True)
            if asked:
                (folder / "DECISIONS.md").write_text("- D-0412 | picked | 2026-12-02 | yk older\n- D-0413 | asked | 2026-12-02 | yk question | pick a, b\n", encoding="utf-8")
            n = 0
            for kind, text, want in rows_:
                if (kind == "asked") != asked:
                    continue
                M.handle_event(event(p, unesc(text), pid="p%d" % n))
                n += 1
            got = state_rows(p)
            want_rows = [(unesc(t), w) for k, t, w in rows_ if (k == "asked") == asked and w != "skip"]
            have = [(r["text"], r["state"]) for r in got]
            if have != want_rows:
                bad.append("asked=%s: %d rows, wanted %d; first difference %r" % (asked, len(have), len(want_rows), next(((a, b) for a, b in zip(have, want_rows) if a != b), "-")))
        assert not bad, "; ".join(bad)

    @case("asked decision: only a decision whose state is asked counts (picked, accepted, a line that merely says asked, and a missing file do not)")
    def _():
        p = mkproj("asked")
        folder = p / "docs" / "track"
        folder.mkdir(parents=True)
        assert M.has_asked(folder) is False
        (folder / "DECISIONS.md").write_text("- D-1 | picked | 2026-12-02 | yk asked | pick x\n- D-2 | accepted | 2026-12-02 | yk\n- D-3 | open | 2026-12-02 | yk | asked later\n", encoding="utf-8")
        assert M.has_asked(folder) is False
        with open(folder / "DECISIONS.md", "a", encoding="utf-8") as fh:
            fh.write("- D-4 | asked | 2026-12-02 | yk question | pick a, b\n")
        assert M.has_asked(folder) is True
        assert M.has_asked(None) is False

    @case("the row: id, at, session_id, prompt_id, text word for word (quotes, backslashes, newlines, non-ASCII), state; one JSON object per line")
    def _():
        p = mkproj("row")
        text = 'yk: caf\u00e9 "quoted" back\\slash\nline two\t\u65e5\u672c\u8a9e \U0001f600 <b>&amp;</b> {"a": 1} M-0001'
        M.handle_event(event(p, text, session="s-row", pid="p-row"))
        raw = (M.state_dir(p) / "inbox.jsonl").read_bytes()
        assert raw.count(b"\n") == 1 and raw.endswith(b"\n"), raw[:80]
        r = json.loads(raw.decode("utf-8"))
        assert r["id"] == "M-0001" and r["text"] == text and r["state"] == "unfiled", r
        assert r["session_id"] == "s-row" and r["prompt_id"] == "p-row", r
        assert re.match(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d", r["at"]), r["at"]
        assert list(r)[:2] == ["id", "at"], list(r)

    @case("a text of 150,000 characters is kept whole; one over 200,000 is cut and marked")
    def _():
        p = mkproj("big")
        M.handle_event(event(p, "y" * 150000, pid="p1"))
        M.handle_event(event(p, "z" * 250000, pid="p2"))
        a, b = state_rows(p)
        assert a["text"] == "y" * 150000 and "cut" not in a
        assert b["text"] == "z" * 200000 and b.get("cut") is True, (len(b["text"]), b.get("cut"))

    # ---- skips
    @case("skip: injected text, a task notification, an agent message, an empty prompt and any event with agent_id store nothing")
    def _():
        p = mkproj("skip")
        for text in ("<task-notification>\n<task-id>x</task-id>", '<agent-message from="a1"> yk', "<system-reminder> yk", "Stop hook feedback: yk", "   \n", "", None, 7):
            M.handle_event(event(p, text))
        M.handle_event(event(p, "yk subagent words", agent_id="a-1", agent_type="Explore"))
        M.handle_event(event(p, "/compact", agent_id="a-1"))
        assert state_rows(p) == [], state_rows(p)
        M.handle_event(event(p, "yk after the skips"))
        assert [r["text"] for r in state_rows(p)] == ["yk after the skips"]

    # ---- off
    @case("off: no adapter, an adapter without a track: line, or only track_claims: makes no file and no folder, for a prompt and for a Stop")
    def _():
        tp = T()
        tp.prompt(IDEA, "p1")
        tpath = tp.write(os.path.join(work, "off.jsonl"))
        def tree(root):
            return sorted(os.path.join(d, n) for d, ds, fs in os.walk(root) for n in ds + fs)
        for adapter in (None, "", "# yk\nhandoff: STATUS.md\n", "track_claims: off\n", "  track: docs/track\n", "xtrack: docs/track\n", "<!-- track: docs/track -->\n"):
            p = mkproj("off", adapter)
            before_home, before_repo = tree(home), tree(str(p))
            M.handle_event(event(p, "yk idea nobody asked to keep"))
            M.handle_event(stopev(p, tpath))
            assert tree(home) == before_home, "made %s for adapter %r" % (sorted(set(tree(home)) - set(before_home))[:3], adapter)
            assert tree(str(p)) == before_repo, "changed the repo for adapter %r" % (adapter,)
        assert quiet(M.handle_event, event(p, "yk")) == ""

    @case("on: a track: line (any value, empty included) switches capture on; the first track: line wins")
    def _():
        for adapter in ("track:\n", "track: docs/track\n", "track: docs/track/\n", "# yk\ntrack: notes\n", "track: a, b\n", "\ufefftrack: docs/track\n", "track:docs/track\r\n", "track: docs/x\ntrack: ../y\n"):
            p = mkproj("on", adapter)
            M.handle_event(event(p, "yk idea " + adapter[:6]))
            assert len(state_rows(p)) == 1, "adapter %r captured nothing" % adapter

    @case("track: value is checked as handoff: is: a relative folder inside the project; a drive, a .. part, a network or device path, a stream, a link means off")
    def _():
        bad = ["../x", "/etc", "\\\\host\\share", "//host/share/x", "C:\\x", "C:x", "docs/../x", "a:b", "docs/track:s", "...", "docs/ /x", "docs/.. /x", "//?/C:/x", "\\\\?\\C:\\x", "/abs/track", "\\rooted"]
        for v in bad:
            st, f = M.track_folder(mkproj("path"), v)
            assert st == "denied" and f is None, "%r -> %s" % (v, st)
        good = {"": "docs/track", "docs/track": "docs/track", "docs/track/": "docs/track", "./track": "track", "track": "track", "my notes/track": "my notes/track", "docs\\track": "docs/track"}
        for v, want in good.items():
            p = mkproj("path")
            st, f = M.track_folder(p, v)
            assert st == "ok" and f is None, "%r -> %s %s (a missing folder is fine, and not made)" % (v, st, f)
            assert not (p / "docs").exists() and not (p / "track").exists() and not (p / "my notes").exists()
            assert M.folder_text(p, v) == want, (v, M.folder_text(p, v))
        p = mkproj("pathevent", "track: ../out\n")
        M.handle_event(event(p, "yk idea with a bad track value"))
        assert not os.path.exists(os.path.join(home, ".claude", "smartuse", "projects", M.project_key(p))), "a denied track: value still captured"

    @case("track: a folder that is a link (symlink or junction), or has a link in its path, or is a file, means off")
    def _():
        p = mkproj("link")
        out = pathlib.Path(work) / "outside"
        out.mkdir(exist_ok=True)
        (p / "docs").mkdir()

        def link(target, where):   # a symlink; on Windows without the right to make one, a junction (a reparse point of the other kind)
            try:
                os.symlink(str(target), str(where), target_is_directory=True)
                return "symlink"
            except (OSError, NotImplementedError, AttributeError):
                if os.name == "nt":
                    r = subprocess.run(["cmd", "/c", "mklink", "/J", str(where), str(target)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
                    if r.returncode == 0:
                        return "junction"
                raise Skip("neither a symlink nor a junction can be made here")
        kind = link(out, p / "docs" / "track")
        st, f = M.track_folder(p, "docs/track")
        assert st == "denied", "%s: %s" % (kind, st)
        p2 = mkproj("linkdir")
        link(out, p2 / "docs")
        assert M.track_folder(p2, "docs/track")[0] == "denied"
        p4 = mkproj("linkevent", "track: docs/track\n")
        (p4 / "docs").mkdir()
        link(out, p4 / "docs" / "track")
        M.handle_event(event(p4, "yk idea behind a linked folder"))
        assert not os.path.exists(M.state_dir(p4)), "a linked track folder still captured"
        p3 = mkproj("filefolder")
        (p3 / "docs").mkdir()
        (p3 / "docs" / "track").write_text("yk", encoding="utf-8")
        assert M.track_folder(p3, "docs/track")[0] == "denied"

    # ---- the review round of P1 (p1fix-080)
    def mklink(target, where):   # a symlink; on Windows without the right to make one, a junction
        try:
            os.symlink(str(target), str(where), target_is_directory=True)
            return "symlink"
        except (OSError, NotImplementedError, AttributeError):
            if os.name == "nt":
                r = subprocess.run(["cmd", "/c", "mklink", "/J", str(where), str(target)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
                if r.returncode == 0:
                    return "junction"
            raise Skip("neither a symlink nor a junction can be made here")

    @case("track: off, no, false, disabled, none (any case, quoted, or first of a list) switch tracking OFF: no state file, --list says off; a worktree's own off beats the main checkout's line")
    def _():
        for v in ("off", "OFF", "No", " false ", "Disabled", "none", "'off'", '"None"', "off, docs/track"):
            p = mkproj("offword", "track: %s\n" % v)
            M.handle_event(event(p, "yk idea behind track: %s" % v))
            assert not os.path.exists(M.state_dir(p)), "track: %r captured" % v
            assert M.list_text(p).startswith("track: off"), (v, M.list_text(p))
        main, wt = linked("track: docs/track\n", "track: off\n", "offown")
        M.handle_event(event(wt, "yk the worktree said off"))
        assert state_rows(main) == [], "a worktree's own track: off fell back to the main checkout's line"
        p = mkproj("offfolder", "track: offices\n")
        M.handle_event(event(p, "yk a folder that only starts with off"))
        assert len(state_rows(p)) == 1

    @case("3.9 grammar: no write_text / read_text with newline= and no zip strict= (3.10+ APIs) in track.py or track-drive.py")
    def _():
        bad = []
        for path in (hook, __file__):
            tree = ast.parse(open(path, encoding="utf-8").read(), feature_version=(3, 9))
            for n in ast.walk(tree):
                if isinstance(n, ast.Call):
                    kws = {k.arg for k in n.keywords}
                    if isinstance(n.func, ast.Attribute) and n.func.attr in ("write_text", "read_text") and "newline" in kws:
                        bad.append("%s:%d %s(newline=)" % (os.path.basename(path), n.lineno, n.func.attr))
                    if isinstance(n.func, ast.Name) and n.func.id == "zip" and "strict" in kws:
                        bad.append("%s:%d zip(strict=)" % (os.path.basename(path), n.lineno))
        assert not bad, "; ".join(bad)

    @case("injected tags: bash-input, bash-stdout, bash-stderr, cross-session-message, local-command-caveat / stdout / stderr rows are not messages (Stop pass, queue records and the hook)")
    def _():
        tags = ["<bash-input>ls</bash-input>", "<bash-stdout>yk out</bash-stdout>", "<bash-stderr>yk err</bash-stderr>", "<cross-session-message>yk</cross-session-message>",
                "<local-command-caveat>yk</local-command-caveat>", "<local-command-stdout>yk</local-command-stdout>", "<local-command-stderr>yk</local-command-stderr>", "  \n<bash-stdout>yk"]
        for i, text in enumerate(tags):
            t = T()
            t.user(text, "p%d" % i)
            t.midturn(text, "p%d" % i)
            res = M.scan_transcript(t.write(os.path.join(work, "tags.jsonl")), 0, "", time.monotonic() + 30)
            assert res["entries"] == [], "%r was taken: %r" % (text, pass_texts(res))
            p = mkproj("tag")
            M.handle_event(event(p, text))
            assert state_rows(p) == [], "the hook took %r" % text

    @case("a prompt over 200,000 characters is one row, not two: the hook's cut text and the Stop pass's full text compare in the cut form")
    def _():
        p = mkproj("cut")
        text = "w" * 200500
        M.handle_event(event(p, text, session="s-u", pid="p-cut"))
        t = T()
        t.user(text, "p-cut")
        t.assistant()
        M.handle_event(stopev(p, t.write(os.path.join(work, "cut.jsonl"))))
        rows = state_rows(p)
        assert len(rows) == 1 and rows[0].get("cut") is True and len(rows[0]["text"]) == 200000, [(r["id"], len(r["text"])) for r in rows]

    @case("twin row, the live order: idea enqueued, g enqueued, the idea's user row written after, g absorbed mid-turn, then a question: three hook events give three rows after Stop, not four")
    def _():
        p = mkproj("live")
        t = T()
        t.queue("enqueue", "yk idea: export the report as a PDF")
        t.queue("dequeue")
        t.queue("enqueue", "g")
        t.user("yk idea: export the report as a PDF", "p-live-1")
        t.result("p-live-1")
        cu = uid()
        t.attach("g", cu)
        t.queue("remove", "g", reason="absorbed_mid_turn", commandUuid=cu, deliveryId=uid())
        t.result("p-live-1")
        t.prompt("yk: what is open?", "p-live-2")
        M.handle_event(event(p, "yk idea: export the report as a PDF", pid="p-live-1"))
        M.handle_event(event(p, "g", pid="p-live-1"))
        M.handle_event(event(p, "yk: what is open?", pid="p-live-2"))
        M.handle_event(stopev(p, t.write(os.path.join(work, "live.jsonl"))))
        assert [(r["text"], r["state"], r["prompt_id"]) for r in state_rows(p)] == [("yk idea: export the report as a PDF", "unfiled", "p-live-1"), ("g", "ack", "p-live-1"), ("yk: what is open?", "unfiled", "p-live-2")], [(r["id"], r["text"], r["prompt_id"]) for r in state_rows(p)]

    @case("twin row, no prompt id known (the pass starts after the turn's user row): a mid-turn message the hook already stored is not added again; a truly missed second identical one is")
    def _():
        p = mkproj("twin")
        t = T()
        t.midturn("g", "p-x")
        t.midturn("g", "p-x")
        t.user("yk after", "p-2")
        tp = t.write(os.path.join(work, "twin.jsonl"))
        res = M.scan_transcript(tp, 0, "", time.monotonic() + 30)   # the pass has no prompt id for the two mid-turn messages: no kept human row came before them
        assert [e["prompt_id"] for e in res["entries"]] == ["", "", "p-2"], [e["prompt_id"] for e in res["entries"]]
        M.handle_event(event(p, "g", pid="p-1"))   # the hook stored the first one, with the turn's prompt id
        M.handle_event(stopev(p, tp))
        assert [(r["text"], r["prompt_id"]) for r in state_rows(p)] == [("g", "p-1"), ("g", ""), ("yk after", "p-2")], [(r["text"], r["prompt_id"]) for r in state_rows(p)]
        q = mkproj("twin0")
        M.handle_event(stopev(q, tp))
        assert [r["text"] for r in state_rows(q)] == ["g", "g", "yk after"], "with no hook rows both messages are added"
        M.handle_event(stopev(q, tp))
        assert len(state_rows(q)) == 3
        r = mkproj("twin2")
        M.handle_event(event(r, "g", pid="p-1"))
        M.handle_event(event(r, "g", session="s-other", pid="p-9"))   # another session's identical word does not count for this one
        M.handle_event(stopev(r, tp))
        assert sorted((x["session_id"], x["text"]) for x in state_rows(r)) == sorted([("s-u", "g"), ("s-other", "g"), ("s-u", "g"), ("s-u", "yk after")]), [(x["session_id"], x["text"]) for x in state_rows(r)]

    @case("a mid-turn message takes the prompt id of the last human prompt, not of a peer, meta or hook row between: the hook's row and the pass's are one row")
    def _():
        p = mkproj("pid")
        M.handle_event(event(p, "yk first", session="s-u", pid="p-1"))
        M.handle_event(event(p, "yk typed mid-turn", session="s-u", pid="p-1"))   # the hook says: the prompt id of the turn's first prompt
        t = T()
        t.user("yk first", "p-1")
        t.user('<agent-message from="yk-agent"> hand-back yk', "p-peer", isMeta=True, rowSource="peer", origin={"kind": "peer", "from": "yk-agent"}, promptSource=None, turnOrigin=None)
        t.user("Stop hook feedback:\nyk", "p-hook", isMeta=True, rowSource="hook", promptSource=None, turnOrigin=None)
        t.midturn("yk typed mid-turn", "p-peer")
        M.handle_event(stopev(p, t.write(os.path.join(work, "pid.jsonl"))))
        assert [(r["text"], r["prompt_id"]) for r in state_rows(p)] == [("yk first", "p-1"), ("yk typed mid-turn", "p-1")], [(r["text"], r["prompt_id"]) for r in state_rows(p)]

    @case("state folder: a linked key folder, a linked projects folder, or a linked ~/.claude/smartuse writes nothing (no file in the target), prompt and Stop alike")
    def _():
        out = pathlib.Path(work) / "linkout"
        out.mkdir(exist_ok=True)
        p = mkproj("slink")
        sdir = M.state_dir(p)
        sdir.parent.mkdir(parents=True, exist_ok=True)
        mklink(out, sdir)
        M.handle_event(event(p, "yk idea into a linked key folder"))
        tp = T()
        tp.user("yk in the transcript", "p1")
        M.handle_event(stopev(p, tp.write(os.path.join(work, "slink.jsonl"))))
        assert os.listdir(str(out)) == [], "wrote through the key folder link: %r" % os.listdir(str(out))
        for name in ("projects", "smartuse"):
            h2 = pathlib.Path(work) / ("home-" + name)
            tgt = pathlib.Path(work) / ("linkout-" + name)
            tgt.mkdir(exist_ok=True)
            base = h2 / ".claude" / "smartuse" if name == "projects" else h2 / ".claude"
            base.mkdir(parents=True, exist_ok=True)
            mklink(tgt, base / name)
            old = M.HOME
            M.HOME = h2
            try:
                M.handle_event(event(p, "yk idea into a linked %s folder" % name))
            finally:
                M.HOME = old
            left = [os.path.join(d, n) for d, ds, fs in os.walk(str(tgt)) for n in ds + fs]
            assert left == [], "wrote through the %s link: %r" % (name, left[:3])

    @case("ids: a record file or an inbox row with an M- id of thousands of digits is ignored (bounded to 9 digits); the capture still happens")
    def _():
        p = mkproj("bigid")
        folder = p / "docs" / "track"
        folder.mkdir(parents=True)
        (folder / "IDEAS.md").write_text("- I-0001 | open | x | yk | M-" + "7" * 5000 + " and M-0042\n", encoding="utf-8")
        st, f = M.track_folder(p, "docs/track")
        sdir = M.state_dir(p)
        sdir.mkdir(parents=True)
        with open(sdir / "inbox.jsonl", "w", encoding="utf-8", newline="\n") as fh:
            fh.write('{"id":"M-0010","text":"yk"}\n{"id":"M-' + "9" * 5000 + '","text":"yk"}\n')
        r = M.capture(sdir, f, [{"session_id": "s", "prompt_id": "p", "text": "yk after the huge ids"}])
        assert [x["id"] for x in r] == ["M-0043"], r

    @case("lock: a lock held by someone else for good: one capture waits about 2 s, writes nothing, raises nothing; the hook event returns in under 3.5 s; afterwards it works")
    def _():
        p = mkproj("lockheld")
        sdir = M.state_dir(p)
        fd = M.lock(sdir)
        assert fd is not None, "the test could not take the lock"
        try:
            t0 = time.monotonic()
            rows = M.capture(sdir, None, [{"session_id": "s", "prompt_id": "p", "text": "yk behind a held lock"}])
            dt = time.monotonic() - t0
            assert rows == [] and 1.5 <= dt <= 3.5, "rows %r after %.1f s" % (rows, dt)
            t0 = time.monotonic()
            assert quiet(M.handle_event, event(p, "yk again behind the held lock")) == ""
            assert time.monotonic() - t0 <= 3.5
        finally:
            M.unlock(fd)
        assert state_rows(p) == [], "a row was written without the lock"
        M.handle_event(event(p, "yk after the lock was let go"))
        assert [r["id"] for r in state_rows(p)] == ["M-0001"]

    # ---- keys
    git = shutil.which("git")

    def run_git(cwd, *args):
        subprocess.run(["git", "-c", "user.name=yk", "-c", "user.email=yk@example.invalid", "-c", "commit.gpgsign=false", "-C", str(cwd)] + list(args), check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)

    @case("key: a linked worktree shares the main checkout's state folder (real git worktree), and its prompts land in the one inbox")
    def _():
        if not git:
            raise Skip("no git")
        main = mkproj("main")
        run_git(main, "init", "-q")
        (main / "a.txt").write_text("yk\n", encoding="utf-8")
        run_git(main, "add", "a.txt")
        run_git(main, "commit", "-q", "-m", "yk")
        wt = pathlib.Path(work) / ("wt-%d" % counter[0])
        run_git(main, "worktree", "add", "-q", "-b", "yk-wt", str(wt))
        (wt / ".claude").mkdir(exist_ok=True)
        (wt / ".claude" / "smartuse.local.md").write_text("track: docs/track\n", encoding="utf-8")
        assert (wt / ".git").is_file(), "git made no .git file"
        assert M.state_dir(wt) == M.state_dir(main), "%s != %s" % (M.state_dir(wt), M.state_dir(main))
        assert M.main_checkout(wt) == main.resolve(), M.main_checkout(wt)
        assert M.main_checkout(main) == main.resolve()
        M.handle_event(event(main, "yk from the main checkout", session="s-main", pid="p1"))
        M.handle_event(event(wt, "yk from the worktree", session="s-wt", pid="p2"))
        got = [(r["id"], r["session_id"]) for r in read_rows(M.state_dir(main))]
        assert got == [("M-0001", "s-main"), ("M-0002", "s-wt")], got
        sub = wt / "src"
        sub.mkdir()
        assert M.state_dir(sub) != M.state_dir(main), "a sub folder is its own project, as for every other hook"

    def linked(main_adapter, wt_adapter, name="fb"):
        """A main checkout and a linked worktree built by hand (the shape git writes), each with the adapter given (None: no adapter file)."""
        main = mkproj(name + "-main", main_adapter)
        (main / ".git" / "worktrees" / "wt").mkdir(parents=True)
        wt = mkproj(name + "-wt", wt_adapter)
        (wt / ".git").write_text("gitdir: %s\n" % (main / ".git" / "worktrees" / "wt").as_posix(), encoding="utf-8")
        (main / ".git" / "worktrees" / "wt" / "gitdir").write_text((wt / ".git").as_posix() + "\n", encoding="utf-8")
        return main, wt

    @case("adapter: a linked worktree with no adapter of its own reads the main checkout's track: line and captures into the main key's inbox (a list shows it too)")
    def _():
        main, wt = linked("track: docs/track\n", None)
        assert not (wt / ".claude" / "smartuse.local.md").exists()
        M.handle_event(event(wt, "yk idea typed in the worktree", session="s-wt", pid="p1"))
        M.handle_event(event(main, "g", session="s-main", pid="p2"))
        assert [(r["id"], r["session_id"], r["state"]) for r in state_rows(main)] == [("M-0001", "s-wt", "unfiled"), ("M-0002", "s-main", "ack")], state_rows(main)
        assert M.list_text(wt) == "track: 1 unfiled\nM-0001 yk idea typed in the worktree\nack: 1", M.list_text(wt)
        assert not (wt / "docs").exists() and not (main / "docs").exists(), "nothing is made in either working tree"

    @case("adapter: the worktree's own track: line wins, even a bad one (no fallback to the main checkout's); neither having a line means no file")
    def _():
        main, wt = linked("track: docs/track\n", "track: other\n", "own")
        M.handle_event(event(wt, "yk with its own line"))
        assert [r["text"] for r in state_rows(main)] == ["yk with its own line"]
        main, wt = linked("track: docs/track\n", "track: ../x\n", "bad")
        M.handle_event(event(wt, "yk with its own bad line"))
        assert state_rows(main) == [] and not os.path.exists(M.state_dir(main)), "a bad own line must not fall back"
        main, wt = linked("# yk\nhandoff: STATUS.md\n", "track_claims: off\n", "none")
        tree = lambda r: sorted(os.path.join(d, n) for d, ds, fs in os.walk(r) for n in ds + fs)
        before = tree(home)
        M.handle_event(event(wt, "yk where nobody switched track on"))
        M.handle_event(stopev(wt, os.path.join(work, "nothing.jsonl")))
        assert tree(home) == before and M.list_text(wt).startswith("track: off"), "a file was made, or --list is not off"
        main, wt = linked(None, None, "noadapter")
        M.handle_event(event(wt, "yk no adapter anywhere"))
        assert tree(home) == before

    @case("adapter: the fallback only follows a .git file that leads back; a spoofed one, a plain folder and a submodule do not borrow the main checkout's line")
    def _():
        main, wt = linked("track: docs/track\n", None, "spoof")
        evil = mkproj("spoof-evil", None)
        (evil / ".git").write_text("gitdir: %s\n" % (main / ".git" / "worktrees" / "wt").as_posix(), encoding="utf-8")
        sm = mkproj("spoof-sub", None)
        (sm / ".git").write_text("gitdir: ../.git/modules/yk\n", encoding="utf-8")
        plain = mkproj("spoof-plain", None)
        for p in (evil, sm, plain):
            M.handle_event(event(p, "yk must not be captured"))
            assert not os.path.exists(M.state_dir(p)), "captured in %s" % p.name
        assert state_rows(main) == []

    @case("key: a .git file that does not lead back (a spoofed gitdir, a submodule, a relative or odd target) keeps its own state folder")
    def _():
        main = mkproj("main2")
        (main / ".git" / "worktrees" / "wt").mkdir(parents=True)
        (main / ".git" / "HEAD").write_text("ref: refs/heads/main\n", encoding="utf-8")
        wt = mkproj("wt2")
        (wt / ".git").write_text("gitdir: %s\n" % (main / ".git" / "worktrees" / "wt").as_posix(), encoding="utf-8")
        (main / ".git" / "worktrees" / "wt" / "gitdir").write_text((wt / ".git").as_posix() + "\n", encoding="utf-8")
        assert M.state_dir(wt) == M.state_dir(main), "the genuine back-pointer is followed"
        evil = mkproj("evil")
        (evil / ".git").write_text("gitdir: %s\n" % (main / ".git" / "worktrees" / "wt").as_posix(), encoding="utf-8")
        assert M.state_dir(evil) != M.state_dir(main) and M.main_checkout(evil) == evil.resolve(), "a .git file whose target points elsewhere must not borrow another project's folder"
        sm = mkproj("sub")
        (sm / ".git").write_text("gitdir: ../.git/modules/yk\n", encoding="utf-8")
        assert M.state_dir(sm) != M.state_dir(main) and M.main_checkout(sm) == sm.resolve()
        for target in ("//host/share/x/.git/worktrees/wt", "\\\\?\\C:\\x\\.git\\worktrees\\wt", "C:x", "/net/host/x/.git/worktrees/wt", "", "yk no prefix"):
            odd = mkproj("odd")
            (odd / ".git").write_text(("gitdir: " + target + "\n") if target != "yk no prefix" else target + "\n", encoding="utf-8")
            assert M.main_checkout(odd) == odd.resolve(), "target %r" % target
        plain = mkproj("plain")
        (plain / ".git").mkdir()
        assert M.main_checkout(plain) == plain.resolve()
        assert M.main_checkout(pathlib.Path(work) / "does-not-exist") == (pathlib.Path(work) / "does-not-exist").resolve()

    @case("key: a long Windows or POSIX path gets the shortened key fit_key gives (the last 40 characters, a hyphen and 12 hex), and capture still works")
    def _():
        long_full = "C--Users-yk-" + "-".join("deep%d" % i * 6 for i in range(12))
        assert len(long_full) > 255
        short = M.fit_key(long_full, "C:/Users/yk/.claude/smartuse/projects", True)
        assert re.fullmatch(r"[A-Za-z0-9._-]{0,40}-[0-9a-f]{12}", short) and len(short) <= 53 and short.rstrip("0123456789abcdef").endswith("-") and long_full[-30:] in short, short
        assert M.fit_key("C--Users-yk-proj", "C:/Users/yk/.claude/smartuse/projects", True) == "C--Users-yk-proj"
        nt_long = "C--" + "x" * 190
        assert M.fit_key(nt_long, "C:/Users/yk/.claude/smartuse/projects", True) != nt_long, "Windows: a state file would pass 259 characters"
        assert M.fit_key(nt_long, "/home/yk/.claude/smartuse/projects", False) == nt_long, "elsewhere only 255 characters count"
        p = pathlib.Path(work)
        for i in range(3):
            p = p / (("long%d" % i) * 22)
        p = p / "proj"
        try:
            (p / ".claude").mkdir(parents=True)
        except OSError:
            raise Skip("a project path past the Windows limit cannot be made here (long paths are off): fit_key is checked above on strings")
        (p / ".claude" / "smartuse.local.md").write_text("track: docs/track\n", encoding="utf-8")
        assert len(str(p.resolve())) > 200 and len(M.project_key(p)) <= 255, M.project_key(p)
        M.handle_event(event(p, "yk idea in a very long project path"))
        assert [r["text"] for r in state_rows(p)] == ["yk idea in a very long project path"]
        assert len(str(M.state_dir(p) / "inbox.jsonl")) < 260 or os.name != "nt"

    @case("fit_key: the text equals recall.py's, byte for byte (the six hooks' copy, now seven)")
    def _():
        def seg(path):
            text = open(path, encoding="utf-8").read()
            tree = ast.parse(text, feature_version=(3, 9))
            fns = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == "fit_key"]
            assert len(fns) == 1, "%s: %d module-level fit_key" % (os.path.basename(path), len(fns))
            return ast.get_source_segment(text, fns[0])
        a, b = seg(hook), seg(os.path.join(os.path.dirname(hook), "recall.py"))
        assert a == b, "fit_key differs from recall.py's"

    # ---- the Stop pass
    def pass_texts(res):
        return [(e["text"], e["prompt_id"]) for e in res["entries"]]

    @case("stop pass: a typed prompt and a mid-turn message are the only two entries; hook rows, peer rows, notices, sidechain, summary, command echo are not")
    def _():
        tp = build_main(os.path.join(work, "main.jsonl"))
        res = M.scan_transcript(tp, 0, "", time.monotonic() + 30)
        assert pass_texts(res) == [(IDEA, "p-yk-1"), (MID, "p-yk-1")], pass_texts(res)
        assert res["offset"] == os.path.getsize(tp)

    @case("stop pass: a message typed mid-turn is read from the queue records (an enqueue, a remove absorbed_mid_turn) even with no attachment, and with its remove alone")
    def _():
        t = T()
        t.user("yk start", "p1")
        t.queue("enqueue", "yk typed while the turn ran")
        t.result("p1")
        t.queue("remove", "yk typed while the turn ran", reason="absorbed_mid_turn", commandUuid=uid(), deliveryId=uid())
        t.queue("remove", "yk remove alone, its enqueue is before the cursor", reason="absorbed_mid_turn", commandUuid=uid(), deliveryId=uid())
        t.queue("enqueue", "yk still waiting, never absorbed")
        t.queue("enqueue", "yk cancelled")
        t.queue("remove", "yk cancelled", reason="cancelled", commandUuid=uid())
        res = M.scan_transcript(t.write(os.path.join(work, "q.jsonl")), 0, "", time.monotonic() + 30)
        assert pass_texts(res) == [("yk start", "p1"), ("yk typed while the turn ran", "p1"), ("yk remove alone, its enqueue is before the cursor", "p1")], pass_texts(res)

    @case("stop pass: a prompt typed at an idle prompt (enqueue, dequeue, user row) is one entry, not two; a picture adds [image] to the row")
    def _():
        t = T()
        t.prompt("yk one", "p1")
        t.prompt("yk two", "p2")
        t.user([{"type": "text", "text": "yk three with a picture"}, {"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": "AAAA"}}], "p3")
        res = M.scan_transcript(t.write(os.path.join(work, "idle.jsonl")), 0, "", time.monotonic() + 30)
        assert pass_texts(res) == [("yk one", "p1"), ("yk two", "p2"), ("yk three with a picture\n[image]", "p3")], pass_texts(res)

    @case("stop pass: rows with isMeta, rowSource hook / peer / task_notification, isSidechain, origin peer or task-notification, a compact summary are skipped one by one")
    def _():
        rows = [("isMeta", dict(isMeta=True)), ("hook", dict(rowSource="hook")), ("peer", dict(rowSource="peer")), ("task_notification", dict(rowSource="task_notification")),
                ("sidechain", dict(isSidechain=True)), ("origin peer", dict(origin={"kind": "peer"}, turnOrigin=None, promptSource=None)),
                ("origin task", dict(origin={"kind": "task-notification"}, turnOrigin=None, promptSource=None)), ("summary", dict(isCompactSummary=True)),
                ("system", dict(promptSource="system")), ("turnOrigin task", dict(turnOrigin="task_notification"))]
        for name, kw in rows:
            t = T()
            t.user("yk %s words" % name, "p1", **kw)
            res = M.scan_transcript(t.write(os.path.join(work, "skip.jsonl")), 0, "", time.monotonic() + 30)
            assert res["entries"] == [], "%s row was taken: %r" % (name, pass_texts(res))
        t = T()
        t.user("yk a plain human row", "p1")
        assert len(M.scan_transcript(t.write(os.path.join(work, "skip.jsonl")), 0, "", time.monotonic() + 30)["entries"]) == 1

    @case("stop pass: the entry carries the transcript's own time, and a mid-turn message the prompt id of the turn it came in")
    def _():
        t = T()
        t.user("yk first", "p-first")
        t.midturn("yk second", "p-first")
        t.user("yk third", "p-third")
        t.midturn("yk fourth", "p-third")
        res = M.scan_transcript(t.write(os.path.join(work, "pids.jsonl")), 0, "", time.monotonic() + 30)
        assert pass_texts(res) == [("yk first", "p-first"), ("yk second", "p-first"), ("yk third", "p-third"), ("yk fourth", "p-third")], pass_texts(res)
        assert all(re.match(r"2026-12-02T10:", e["at"]) for e in res["entries"]), [e["at"] for e in res["entries"]]

    @case("stop pass, through the hook: the first prompt came by the hook, the mid-turn one only by the pass; a second Stop adds nothing; the inbox holds each once")
    def _():
        p = mkproj("stop")
        tp = build_main(os.path.join(work, "stop.jsonl"))
        M.handle_event(event(p, IDEA, session="s-yk1", pid="p-yk-1"))
        assert quiet(M.handle_event, stopev(p, tp, session="s-yk1")) == ""
        got = [(r["text"], r["prompt_id"], r["state"]) for r in state_rows(p)]
        assert got == [(IDEA, "p-yk-1", "unfiled"), (MID, "p-yk-1", "unfiled")], got
        M.handle_event(stopev(p, tp, session="s-yk1"))
        assert len(state_rows(p)) == 2, "a second Stop added rows"
        assert [r["id"] for r in state_rows(p)] == ["M-0001", "M-0002"]

    @case("stop pass: with no hook row at all (the hook never fired) the inbox gets exactly the two human messages; a hook row and a picture row are one each")
    def _():
        p = mkproj("stop2")
        tp = build_main(os.path.join(work, "stop2.jsonl"))
        M.handle_event(stopev(p, tp, session="s-yk1"))
        assert [(r["text"], r["state"]) for r in state_rows(p)] == [(IDEA, "unfiled"), (MID, "unfiled")]
        p = mkproj("stop3")
        t = T()
        t.user("yk with a picture", "p1" , message={"role": "user", "content": [{"type": "text", "text": "yk with a picture"}, {"type": "image", "source": {}}]})
        tp = t.write(os.path.join(work, "stop3.jsonl"))
        M.handle_event(event(p, "yk with a picture", session="s-u", pid="p1"))
        M.handle_event(stopev(p, tp))
        assert len(state_rows(p)) == 1, [r["text"] for r in state_rows(p)]

    @case("stop pass: two identical mid-turn messages in one turn are two rows, and a rescan does not make a third")
    def _():
        p = mkproj("twice")
        t = T()
        t.user("yk start", "p1")
        t.midturn("g", "p1")
        t.midturn("g", "p1")
        tp = t.write(os.path.join(work, "twice.jsonl"))
        M.handle_event(stopev(p, tp))
        assert [(r["text"], r["state"]) for r in state_rows(p)] == [("yk start", "unfiled"), ("g", "ack"), ("g", "ack")]
        (M.state_dir(p) / "track-pass.json").unlink()
        M.handle_event(stopev(p, tp))
        assert len(state_rows(p)) == 3, len(state_rows(p))

    @case("stop pass: a Stop with no transcript, a missing one, a directory, garbage, and an agent_id event read nothing and write nothing")
    def _():
        p = mkproj("nostop")
        for tpath in ("", os.path.join(work, "nope.jsonl"), work):
            assert quiet(M.handle_event, stopev(p, tpath)) == ""
        g = os.path.join(work, "garbage.jsonl")
        with open(g, "wb") as fh:
            fh.write(b'not json\n{"type":"user"\n\xff\xfe\x00\n[1,2]\n{"type":"user","message":5}\n' + b"x" * 100)
        assert quiet(M.handle_event, stopev(p, g)) == ""
        tp = build_main(os.path.join(work, "sub.jsonl"))
        M.handle_event(stopev(p, tp, agent_id="a-1"))
        assert state_rows(p) == []
        assert not os.path.exists(os.path.join(home, ".claude", "smartuse", "projects", M.project_key(p))), "a state folder was made for nothing"

    @case("cursor: the pass resumes where it ended, reads a row added later once, leaves a half-written last line, and starts again when the transcript shrank")
    def _():
        p = mkproj("cursor")
        t = T()
        t.user("yk one", "p1")
        t.assistant()
        tp = t.write(os.path.join(work, "cursor.jsonl"))
        M.handle_event(stopev(p, tp))
        cur = json.loads((M.state_dir(p) / "track-pass.json").read_text(encoding="utf-8"))["passes"]["s-u"]
        assert cur["offset"] == os.path.getsize(tp), cur
        t.user("yk two", "p2")
        half = json.dumps(t.user("yk three", "p3"), separators=(",", ":"))
        t.rows.pop()
        t.write(tp, tail=half[: len(half) // 2])
        M.handle_event(stopev(p, tp))
        assert [r["text"] for r in state_rows(p)] == ["yk one", "yk two"], [r["text"] for r in state_rows(p)]
        with open(tp, "ab") as fh:
            fh.write(half[len(half) // 2:].encode("utf-8") + b"\n")
        M.handle_event(stopev(p, tp))
        assert [r["text"] for r in state_rows(p)] == ["yk one", "yk two", "yk three"], [r["text"] for r in state_rows(p)]
        T2 = T()
        T2.user("yk one", "p1")
        T2.write(tp)   # rewritten shorter (a compaction): scanned from the start, the inbox already holds it
        M.handle_event(stopev(p, tp))
        assert len(state_rows(p)) == 3
        for i in range(30):   # the bookkeeping keeps the last 20 sessions
            M.handle_event(stopev(p, tp, session="s-many-%d" % i))
        assert len(json.loads((M.state_dir(p) / "track-pass.json").read_text(encoding="utf-8"))["passes"]) <= 20

    @case("cursor: a first pass on a long transcript reads only its last 256 KB (an old session switched on late is not poured into the inbox)")
    def _():
        p = mkproj("tail")
        t = T()
        t.user("yk very old prompt", "p0")
        for i in range(2500):
            t.assistant("yk filler " + "x" * 120)
        t.user("yk recent prompt", "p9")
        tp = t.write(os.path.join(work, "tail.jsonl"))
        assert os.path.getsize(tp) > 300000
        M.handle_event(stopev(p, tp))
        assert [r["text"] for r in state_rows(p)] == ["yk recent prompt"], [r["text"] for r in state_rows(p)]

    @case("budget: a pass whose time is spent still reads 32 lines, stops with its offset, and the next pass goes on from there")
    def _():
        t = T()
        for i in range(700):
            t.user("yk row %d" % i, "p%d" % i)
        tp = t.write(os.path.join(work, "budget.jsonl"))
        a = M.scan_transcript(tp, 0, "", time.monotonic() - 1)
        assert len(a["entries"]) == 32 and a["offset"] < os.path.getsize(tp), "the clock is looked at every 32 lines: %d entries, offset %d" % (len(a["entries"]), a["offset"])
        seen = list(a["entries"])
        for _i in range(40):
            if a["offset"] >= os.path.getsize(tp):
                break
            a = M.scan_transcript(tp, a["offset"], a["pid"], time.monotonic() - 1)
            seen += a["entries"]
        assert [e["text"] for e in seen] == ["yk row %d" % i for i in range(700)]

    # ---- --list
    @case("--list: the unfiled rows word for word, id first, then the ack count; acked rows are not shown")
    def _():
        p = mkproj("list")
        for i, text in enumerate([IDEA, "g", "yk: what is open?", "ok", "/smartuse:track", "yk two\nlines\n  indented"]):
            M.handle_event(event(p, text, pid="p%d" % i))
        out = M.list_text(p)
        assert out.split("\n") == ["track: 3 unfiled", "M-0001 " + IDEA, "M-0003 yk: what is open?", "M-0006 yk two", "  lines", "    indented", "ack: 3"], out.split("\n")
        assert not out.endswith("\n")

    @case("--list: nothing yet, nothing unfiled, and a repo with track off each say so in one line")
    def _():
        p = mkproj("list0")
        assert M.list_text(p) == "track: 0 unfiled\nack: 0", M.list_text(p)
        M.handle_event(event(p, "g"))
        assert M.list_text(p) == "track: 0 unfiled\nack: 1", M.list_text(p)
        q = mkproj("listoff", None)
        t = M.list_text(q)
        assert t.startswith("track: off") and "\n" not in t and "track:" in t[10:], t
        q2 = mkproj("listbad", "track: ../x\n")
        assert M.list_text(q2).startswith("track: off"), M.list_text(q2)

    @case("--list: cut at 9,000 characters (a very long row, then many rows), the count of the rest said, the ack line kept last")
    def _():
        p = mkproj("listcut")
        M.handle_event(event(p, "yk long " + "w" * 20000, pid="p0"))
        M.handle_event(event(p, "g", pid="pg"))
        out = M.list_text(p)
        assert len(out) <= 9000 and out.split("\n")[-1] == "ack: 1" and out.startswith("track: 1 unfiled\nM-0001 yk long w"), (len(out), out[:60])
        p = mkproj("listmany")
        for i in range(300):
            M.handle_event(event(p, "yk row %d %s" % (i, "z" * 60), pid="p%d" % i))
        out = M.list_text(p)
        lines = out.split("\n")
        assert len(out) <= 9000 and lines[0] == "track: 300 unfiled" and lines[-1] == "ack: 0", (len(out), lines[0], lines[-1])
        assert "more unfiled" in lines[-2] and "9,000" in lines[-2], lines[-2]
        shown = [l for l in lines if l.startswith("M-")]
        assert shown[0].startswith("M-0001 ") and len(shown) < 300 and ("%d more" % (300 - len(shown))) in lines[-2], (len(shown), lines[-2])

    @case("--list through main(): prints the list for CLAUDE_PROJECT_DIR (else the working folder), reads no stdin, and an unknown option prints nothing")
    def _():
        p = mkproj("listmain")
        M.handle_event(event(p, "yk one"))
        old_argv, old_env, old_in = sys.argv, os.environ.get("CLAUDE_PROJECT_DIR"), sys.stdin
        try:
            os.environ["CLAUDE_PROJECT_DIR"] = str(p)
            sys.stdin = io.StringIO("")
            sys.argv = ["track.py", "--list"]
            out = quiet(M.main)
            assert out == "track: 1 unfiled\nM-0001 yk one\nack: 0\n", repr(out)
            sys.argv = ["track.py", "--bogus"]
            assert quiet(M.main) == ""
        finally:
            sys.argv, sys.stdin = old_argv, old_in
            if old_env is None:
                os.environ.pop("CLAUDE_PROJECT_DIR", None)
            else:
                os.environ["CLAUDE_PROJECT_DIR"] = old_env

    # ---- the file itself
    @case("track.py: stdlib only (fcntl and msvcrt inside the lock, hashlib and winreg inside fit_key), no subprocess, socket or network, the Python 3.9 grammar, no import of another hook")
    def _():
        text = open(hook, encoding="utf-8").read()
        tree = ast.parse(text, feature_version=(3, 9))
        mods = sorted({a.name.split(".")[0] for n in ast.walk(tree) if isinstance(n, ast.Import) for a in n.names} | {(n.module or "").split(".")[0] for n in ast.walk(tree) if isinstance(n, ast.ImportFrom)})
        allowed = {"collections", "datetime", "fcntl", "hashlib", "json", "msvcrt", "os", "pathlib", "posixpath", "re", "stat", "sys", "time", "winreg"}
        assert set(mods) <= allowed, "imports %s" % mods
        calls = sorted({n.attr for n in ast.walk(tree) if isinstance(n, ast.Attribute) and isinstance(n.value, ast.Name) and n.value.id == "os" and (n.attr in ("system", "popen", "fork", "startfile") or n.attr.startswith(("exec", "spawn")))})
        assert not calls, calls
        names = {n.id for n in ast.walk(tree) if isinstance(n, ast.Name)} | {n.attr for n in ast.walk(tree) if isinstance(n, ast.Attribute)}
        assert not (names & {"subprocess", "socket", "urllib", "ctypes", "Popen", "urlopen"}), sorted(names & {"subprocess", "socket", "urllib", "ctypes", "Popen", "urlopen"})

        def walk(node, anc):
            for ch in ast.iter_child_nodes(node):
                if isinstance(ch, (ast.Import, ast.ImportFrom)):
                    roots = {a.name.split(".")[0] for a in ch.names} if isinstance(ch, ast.Import) else {(ch.module or "").split(".")[0]}
                    inside = [a for a in anc if isinstance(a, (ast.FunctionDef, ast.AsyncFunctionDef))]
                    for w in ("hashlib", "winreg", "fcntl", "msvcrt"):
                        if w in roots and not inside:
                            raise AssertionError("%s imported at module level (line %d)" % (w, ch.lineno))
                    if "winreg" in roots and not any(a.name == "fit_key" for a in inside):
                        raise AssertionError("winreg outside fit_key (line %d)" % ch.lineno)
                walk(ch, anc + [ch])
        walk(tree, [tree])
        for other in ("recall.py", "heartbeat.py", "ledger.py", "wait-gate.py", "until-done.py", "bash-guard.py", "file-guard.py", "watch.py"):
            assert not re.search(r"^\s*(?:import|from)\s+" + re.escape(other[:-3].replace("-", "_")) + r"\b", text, re.M), "imports " + other

    @case("main(): any error, an empty or garbage stdin, a list, an unknown event and a missing cwd end with no output (nothing raised)")
    def _():
        old_in = sys.stdin
        try:
            for raw in (b"", b"not json {", b"[]", b'"x"', b"null", b'{"hook_event_name":"SessionStart"}', b'{"hook_event_name":"UserPromptSubmit"}', b'{"hook_event_name":"UserPromptSubmit","prompt":"yk","cwd":5}',
                        b'{"hook_event_name":"Stop","transcript_path":5,"cwd":7}', b'\xff\xfe{"a":1}'):
                class Fake(object):
                    buffer = io.BytesIO(raw)
                    def read(self):
                        return raw.decode("utf-8", "replace")
                sys.stdin = Fake()
                old_argv = sys.argv
                sys.argv = ["track.py"]
                try:
                    assert quiet(M.main) == "", "output for %r" % raw[:30]
                finally:
                    sys.argv = old_argv
        finally:
            sys.stdin = old_in

    # ---- run
    fails = 0
    for label, fn in registry:
        t_case = time.monotonic()
        try:
            if M is None:
                raise AssertionError("track.py cannot be loaded (%s)" % (loaderr or "missing"))
            fn()
            took = time.monotonic() - t_case
            print("PASS " + label + (" (%.1f s)" % took if took >= 3 else ""))
        except Skip as e:
            print("SKIP %s (%s)" % (label, e))
        except BaseException as e:
            fails += 1
            print("FAIL %s: %s %s" % (label, type(e).__name__, str(e)[:300].replace("\n", " ")))
    sys.exit(1 if fails else 0)


def main():
    a = sys.argv[1:]
    if len(a) == 4 and a[0] == "unit":
        mode_unit(a[1], a[2], a[3])
    elif len(a) == 2 and a[0] == "pins":
        mode_pins(a[1])
    elif len(a) == 2 and a[0] == "mk":
        mode_mk(a[1])
    elif len(a) == 2 and a[0] == "inbox":
        mode_inbox(a[1])
    elif len(a) == 2 and a[0] == "cursor":
        mode_cursor(a[1])
    else:
        print("usage: track-drive.py unit <track.py> <cases> <tmp> | mk <tmp> | inbox <dir> | cursor <dir>")
        sys.exit(2)


main()
