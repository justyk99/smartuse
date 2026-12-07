"""1.0.6: the state-folder key is hashed when cleaning changed a character (audit hooks.md finding 3).
Usage: python keyed-full-probe.py <hooks folder> [hook file to run the cases on]. Reads keyed_full and fit_key with ast (no hook imported),
asserts keyed_full is one text in all seven hooks, then runs the cases on real temp folders. Prints "OK <n> cases" or one line that says what failed.
Synthetic paths only."""
import ast, hashlib, os, re, shutil, sys, tempfile

H = sys.argv[1]
ONLY = sys.argv[2] if len(sys.argv) > 2 else "heartbeat.py"
FILES = ["heartbeat.py", "ledger.py", "recall.py", "until-done.py", "wait-gate.py", "bash-guard.py", "track.py"]


def fail(msg):
    print("BAD " + msg)
    sys.exit(0)


def grab(f, name):
    text = open(os.path.join(H, f), encoding="utf-8").read()
    tree = ast.parse(text, feature_version=(3, 9))
    fns = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == name]
    if len(fns) != 1:
        fail("%s: %d module-level %s (wanted 1)" % (f, len(fns), name))
    return ast.get_source_segment(text, fns[0])


for name in ("keyed_full", "fit_key"):
    srcs = {f: grab(f, name) for f in FILES}
    if len(set(srcs.values())) != 1:
        fail("%s differs in: %s" % (name, [f for f in FILES if srcs[f] != srcs[FILES[0]]]))
kv = {f: grab(f, "key_variants") for f in ("heartbeat.py", "bash-guard.py")}   # the two hooks that read the whole family of folders (the paid check, doctor)
if kv["heartbeat.py"] != kv["bash-guard.py"]:
    fail("key_variants differs between heartbeat.py and bash-guard.py")
ns = {"os": os, "re": re}
exec(kv["bash-guard.py"], ns)
for real in ("/yk/my app", "/yk/proj", "C:\\yk\\a+b"):
    o, hk = ns["key_variants"](real)
    if o != re.sub(r"[^A-Za-z0-9._-]", "-", real).lstrip("-") or (hk != "") != (real != "/yk/proj"):
        fail("key_variants(%r) = %r, %r" % (real, o, hk))
exec(grab(ONLY, "fit_key"), ns)
exec(grab(ONLY, "keyed_full"), ns)
keyed_full, fit_key = ns["keyed_full"], ns["fit_key"]


def old_rule(real):
    return re.sub(r"[^A-Za-z0-9._-]", "-", real).lstrip("-") or "root"


def h8(real):
    return hashlib.sha256(real.encode("utf-8")).hexdigest()[:8]


base = tempfile.mkdtemp(prefix="smartuse-kf.")
n = 0
try:
    def folder(real, nt=False):
        return fit_key(keyed_full(real, base, nt), base, nt)

    # 1. colliding pairs: two folders, each ends in the 8 hex of its own path
    pairs = [("/yk/my app", "/yk/my-app"), ("/yk/a+b", "/yk/a b"), ("/yk/\u9879\u76ee", "/yk/\u5de5\u4f5c"), ("/yk/caf\u00e9", "/yk/caf-"),
             ("C:\\yk\\my app", "C:\\yk\\my-app"), ("/yk/a+b", "/yk/a?b")]
    for a, b in pairs:
        ka, kb = folder(a, a[1] == ":"), folder(b, b[1] == ":")
        if ka == kb:
            fail("colliding %r and %r share the folder %s" % (a, b, ka))
        n += 1
    for real in ("/yk/my app", "/yk/caf\u00e9", "C:\\yk\\a b"):
        want = old_rule(real) + "-" + h8(real)
        if folder(real, real[1] == ":") != want:
            fail("%r: key %r, wanted %r" % (real, folder(real, real[1] == ":"), want))
        n += 1

    # 2. a clean path keeps the old key, byte for byte (separators and the drive colon do not count)
    for real in ("/yk/proj", "/yk/proj.v2_x-1", "/", "C:\\yk\\proj", "C:/yk/proj", "/yk/a/b-c"):
        if keyed_full(real, base, False) != old_rule(real) or folder(real, real[1:2] == ":") != old_rule(real):
            fail("a clean path %r changed key: %r" % (real, keyed_full(real, base, False)))
        n += 1

    # 3. an existing old folder is kept; a new hashed one wins once it exists; the clean twin always keeps the old key
    real = "/yk/old app"
    os.makedirs(os.path.join(base, old_rule(real)))
    if folder(real) != old_rule(real):
        fail("an existing old folder was not kept: %s" % folder(real))
    os.makedirs(os.path.join(base, old_rule(real) + "-" + h8(real)))
    if folder(real) != old_rule(real) + "-" + h8(real):
        fail("the hashed folder does not win once it exists: %s" % folder(real))
    if folder("/yk/old-app") != "yk-old-app":
        fail("the clean twin lost the old key")
    n += 3
    for d in os.listdir(base):   # nothing is moved or merged: the folders are as made
        if d not in (old_rule(real), old_rule(real) + "-" + h8(real)):
            fail("a folder appeared: " + d)
    n += 1

    # 4. a long path keeps its hash through fit_key's cut, and two long colliders still differ
    for nt in (False, True):
        a, b = "/yk/" + "x" * 30 + " " + "d" * 280, "/yk/" + "x" * 30 + "-" + "d" * 280
        ka, kb = folder(a, nt), folder(b, nt)
        if len(ka) > 255 or h8(a) not in ka or ka == kb:
            fail("long path (nt=%s): %r vs %r" % (nt, ka, kb))
        n += 1
    # an error inside never raises: the old key comes back
    if keyed_full("/yk/a b", None, False) != old_rule("/yk/a b"):
        fail("an error did not give a key")
    n += 1
finally:
    shutil.rmtree(base, ignore_errors=True)
print("OK %d cases" % n)
