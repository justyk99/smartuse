# reply-state.py --show: the read-only "live context" of /smartuse:reply-style (a helper, not a hook: no event is registered).
# Before 1.0.1 these were three shell lines with pipes that the skill's grants did not cover; now it is one command the
# grant names exactly. It prints three lines and writes nothing.
import os
import re
import sys


def _read(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read(200000)
    except OSError:
        return ""


def _names(folder):
    try:
        return " ".join(sorted(os.listdir(folder))) or "none"
    except OSError:
        return "none"


def main():
    home = os.path.expanduser("~")
    active = '"outputStyle": "Default"'
    for p in (os.path.join(".claude", "settings.local.json"), os.path.join(".claude", "settings.json"),
              os.path.join(home, ".claude", "settings.json")):
        m = re.search(r'"outputStyle": *"[^"]*"', _read(p))
        if m:
            active = m.group(0)
            break
    hand = [p for p in (os.path.join(home, ".claude", "CLAUDE.md"), "CLAUDE.md")
            if re.search(r"REPLY CONTRACT|REPLY-STYLE|reply style", _read(p), re.I)]
    sys.stdout.write("- Active style: %s\n" % active)
    sys.stdout.write("- Installed custom styles (user): %s · (project): %s\n"
                     % (_names(os.path.join(home, ".claude", "output-styles")),
                        _names(os.path.join(".claude", "output-styles"))))
    sys.stdout.write("- CLAUDE.md already has a hand-written reply section: %s\n" % (" ".join(hand) or "no"))


if "--show" in sys.argv[1:]:
    main()
