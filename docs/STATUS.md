STATUS: smartuse · updated 2026-12-05
FINISH LINE: smartuse 1.0, driven by the plan in docs/ROADMAP.md
Done when (assumed from the old Next list): 1 0.6.1 released (done 2026-11-11) 2 0.7.0 paid-call guard released (done 2026-11-23) 3 0.7.1 hardening released (done 2026-11-24) 4 0.7.2 the scan reads every line released (done 2026-11-25) 5 0.7.3 the ledger line is kept released (done 2026-11-26) 6 0.7.4 the paid count is found at any path length released (done 2026-11-27) 7 0.7.5 Python starts isolated released (done 2026-11-27) 8 0.7.6 the skills ask for less released (done 2026-11-27) 9 0.7.7 one view of a run released (done 2026-11-27) 10 0.7.8 the guard batch released (done 2026-11-29) 11 0.7.9 the hooks file released (done 2026-12-02) 12 0.8.0 track released (done 2026-12-05) 13 0.8.1 track: memory (decided recall, `--find`, backfill; not started), then P5 proof of claims 14 the 1.0 items on docs/ROADMAP.md closed
Now: 1.0.0 was released 2026-12-07 (tag v1.0.0; release notes in CHANGELOG.md). Next (owner, 2026-12-06): the 30-day receipts post, a re-recorded demo gif, the marketplace listing; P5 proof of claims waits for a real miss.
Next: 1 0.8.1 memory (docs/plans/track-memory-0.8.1.md): experiments first, then search, the backfill and decided recall, each with a review round · 2 P5 proof of claims after it · 3 the open carry items on docs/ROADMAP.md ("Next release") and recall.py's mid-turn `origin` note (recall's own release).
NEEDS YOU (2): 1 a tag only if you want one · 2 leftovers you delete (the permission system refused Claude): old worktrees under `.claude/worktrees/` (all merged), `f2-074/scratch/`, `tmp.*` folders in the system temp folder from builders' suite runs, and scratch folders in this session's temp area
## Last 3 cards
- 2026-12-07 1.0.0 released: release notes in CHANGELOG.md, tag v1.0.0
- 2026-12-07 0.9.0 released: the README rewrite for a first-time reader, reference material in docs/REFERENCE.md
- 2026-12-06 0.8.2 released: 1.0 prep (make-prompt process slot, ledger --report skips bad lines, suites use a temp HOME)
- 2026-12-06 0.8.1 released: memory (find/show, backfill, decided recall), track 215 PASS, one review fixed before release
- 2026-12-05 0.8.0 released: track (P1 to P4), T2 13 suites 0 FAIL, T3 fixed before release, CHANGELOG dated, bare scan 0 private hits
- 2026-12-02 0.7.9 released: main at 9abe24b, CHANGELOG dated, CI's five jobs green (one timing re-run)
- 2026-11-29 0.7.8 released: CI green on the work branch, CHANGELOG dated, stale-wording grep clean, bare scan 0 private hits, main fast-forwarded and pushed
## Unknowns
- accepted (SECURITY.md): the owner's own delete of the state folder resets the paid count (since 0.7.8 a delete, copy over, link or permission change by a command Claude runs that names the folder is denied by `owner-folder`)
- assumed, not measured (0.7.8 E1): a `!` command the owner types, or one in their own terminal, reaches no hook (the `sudo` rule's reason has relied on it) → the maintainer types one `! cp -r …` into a state folder once (F1 acceptance step 4)
- assumed, not measured (0.7.8): Linux and macOS, any Claude Code other than 2.1.332, and PowerShell forms beyond the cases' list match the new rules as the Windows laptop does; `HOMEDRIVE`, `HOMEPATH`, `CLAUDE_CODE_GIT_BASH_PATH` and the loader names on the `env` list come from outside the repo, not re-measured → CI's five jobs on the pushed branch, then a report
- low (0.7.8 T0, still open after 0.7.9 T0b): `recall-test.sh` and `fresh-gate-test.sh` never make a junction on the laptop (path conversion), so recall's six link cases print SKIP here; the scratch run that would fix it was refused by the harness and not worked around → CI's Linux and macOS jobs run the cases; the junction call stays on docs/ROADMAP.md
- assumed, not measured (0.7.9 E1): on Linux and macOS the first shell is `sh -c` (bash on macOS and some Linux, so it reads bash's own start-up names like Git Bash does), and `bash -p` closes the launcher's bash there as on Windows; bash 3.2's `-p` → CI's five jobs on the pushed branch, then a report
- assumed, not measured (0.7.9 E1): a launch from the desktop app or an editor extension, a Windows machine with no Git Bash or with another `bash` ahead on `PATH`, the cost when PowerShell launches Claude Code, and that the installer's default `PATH` is the minimal one E1 tried → a report
- assumed, not measured (0.7.9 R1): macOS's own bash 3.2 exports functions under the `__BASH_FUNC` prefix (reported, added to `file-guard`'s list with red cases, not seen on a Mac) → a report from a Mac
- assumed, not measured (0.7.9 E2): Linux and macOS, a permission mode other than `default`, a plugin installed from the marketplace and PowerShell as the shell that launches Claude Code behave on the `!` route as the laptop does; a saved Strict option's effect on this route was not seen (the temporary profile had no login; the option did arrive as `CLAUDE_PLUGIN_OPTION_STRICT`) → a live run on a signed-in profile, then a report
- assumed, not measured (0.7.9 E2f): Claude Code 2.1.301 to 2.1.330 ignore the entry as 2.1.300 and 2.1.331 do; a command that auto mode holds back and runs later as a tool call meets the ordinary tool route → a report
- assumed, not measured (0.7.9 F3, R3): bash 3.2 skips a `PYTHON*` name that is not a valid identifier without stopping the clearing, and a real Store Python takes the second try as the stand-ins do → CI's five jobs, then a report
- accepted (SECURITY.md, 0.7.9): on the second try a planted `PYTHONHOME`, the user site folder and the interpreter's site folders stay open; a Python that needs `PYTHONPATH` for its own library fails that try; the first shell on Windows still reads `BASH_ENV`, exported functions and `SHELLOPTS`
- closed in 0.7.4 (F1, F2): a paid counter left in a full-key folder of any length after `LongPathsEnabled` is switched off is refused and named by doctor; a machine where it was already missed is refused until one folder is deleted (SECURITY.md)
- closed in 0.7.4 (F3): "path too long" is picked by the error the system gave; the counter-side tails no longer name the adapter
- low, flaky under load: watch-test's "push without the file" case now gives the watcher 30 s (0.7.4 F4, 63 PASS three times at low priority); run.sh's F7 timing case (1 s limit) took 2.16 s once beside a game, 0.13 to 0.16 s in 5 runs alone → widen only if it repeats in a quiet run
- assumed, not measured (0.7.5 E1): a real Store Python behaves as Python's documentation says with `-I -S -X utf8` (only the Store alias stub is on the laptop; the stub takes the flags, ignores them and exits 9009 as before) → a report
- assumed, not measured (0.7.5 E1): the Python install manager's aliases (a `WindowsApps` hit is still never trusted, so such a machine keeps two starts per event, both isolated) → a report
- assumed, not measured (0.7.5 E1): Linux, macOS and bash 3.2 start every hook isolated and the launcher runs on bash 3.2 (no machine here) → CI's five jobs on the pushed work branch before main moves
- assumed, not measured (0.7.5 E1): any Python other than 3.13 and any older than 3.9, another Windows build or Git Bash version, `py` with its own settings file, the cost of the first event (the cold probe), and a quiet laptop (E1e ran with the laptop in use) → a report, or the next quiet run
- assumed, not measured (0.7.6 E1): any Claude Code other than 2.1.332 substitutes `${CLAUDE_PLUGIN_ROOT}` in an `allowed-tools` rule and matches the quoted command as 2.1.332 does (two reports say so) → a report; an older one stops a skill at load with Claude Code's own line (CHANGELOG 0.7.6)
- assumed, not measured (0.7.6 E1): Linux and macOS match the rules and load every skill as the Windows laptop does (no machine here; CI starts no Claude session) → a report
- assumed, not measured (0.7.6 E1): a permission mode other than `default` (accept-edits, don't-ask, auto, bypass) → a report
- assumed, not measured (0.7.6 E1): a plugin installed from the marketplace behaves as the one loaded with `--plugin-dir` (the copy was loaded from a folder) → the maintainer's own install, once
- assumed, not measured (0.7.6 E1): a plugin root with a non-ASCII character or a `$` is substituted and matched → a report
- assumed, not measured (0.7.6 E1): a model types `--unit`, `--run`, `--get`, `--receipts`, `--state-dir --create` and the watcher command in the form the rule names (only `--put pending.json` was typed by a model, 19 of 19 ran) → the first real run-plan and make-prompt run; the denial would show as a prompt
- assumed, not measured (0.7.6 E1): sonnet on the forked and the model-invoked routes (`haiku` only there) → a report
- assumed, not measured (0.7.6 E1): more than one run per cell of the argument-tail table, and a compound command a model types in a skill's turn (the five tails were typed as the skill's argument after `/smartuse:ledger`, one run each) → a later round
- assumed, not measured (0.7.6 E1): reply-style, which cannot be loaded headless (its `!` lines read outside the project) → its proof is the static check and a grep; a typed `/smartuse:reply-style` by the maintainer
- assumed, not measured (0.7.7 V1, V2): `ledger.py --view` prints the golden text and skips a bad line on Linux and macOS as on the Windows laptop (`ledger-test.sh` ran only here; no machine here), and the skill's `--view *` rule behaves as 0.7.6's `--report` rule did on any Claude Code other than 2.1.332 and any mode other than `default` → CI's jobs on the pushed work branch before main moves, then a report
- assumed, not measured (0.8.0): Linux and macOS capture, file and render as the Windows laptop does (CI's five jobs ran track-test on each phase; no Claude session there) → a report
- assumed, not measured (0.8.0 E1): a phone or remote message fires `UserPromptSubmit` or is added by the Stop pass (it cannot be produced headless) → the owner's first phone message, then a report
- assumed, not measured (0.8.0): any Claude Code other than 2.1.334 and 2.1.336 sends the same fields (a mid-turn message has no user row on 2.1.334) → a report
- known limit (0.8.0 P1): the Stop pass's twin check compares one pass's rows with the session's all-time rows, so in a long session that repeats a word a missed copy can be skipped; the first live run's twin was not reproduced by replaying its transcript
- accepted (SECURITY.md, 0.8.0): a cloned repo or archive that ships an adapter with a `track:` line switches capture on (the class stated for other adapter keys); a private name on no list gets through a filed line; one idea of three filed cannot be told by rule
- not built: the backfill (0.8.1) and proof of claims (checks C to E, after 0.8.1); the page says "Claims without proof: not checked yet"; E4 (false blocks on real replies) is not run
- method M's Stop wait is two-valued (about 0.33 or 0.57 s): not gated → look before 1.0
- open, documented: some ways of handing a command to another shell are not recognised; an adversarial PowerShell tokenisation hunt not done → on a reported miss
- later, asked of the maintainer: .smartuse-terms.local on this machine · day-45 check Thu 26 Nov · plugin icon before the 1.0 listing · release page + tag v0.4.0 · README's new lead line · Typefully for LinkedIn
- old worktrees: f1, f23, f3, lf-a…lf-e, sec-a…sec-j, sec-docs, pg7-a, pg7-b, pg7-ref (all merged) → remove with the maintainer's ok
- locked rules and traps (one Python start per hook, history rewrite 2026-11-06, run suites one at a time, Claude Code stops background suites on low memory: restart only on the maintainer's word) → see the history file
## Job sheets (repo-relative: this repo is public)
- docs/notes/0.7.9-plan.md (0.7.9: plan, results, review rounds) · docs/plans/auto-tracking.md (the 0.8.0 track: plan, approved 2026-12-02)
- docs/notes/0.7.6-plan.md · docs/notes/0.7.6-brief.md (0.7.6 and 0.7.7: plan, results, fix rounds)
- docs/notes/0.7.5-plan.md · docs/notes/0.7.5-brief.md (0.7.5: plan, results, R1)
- docs/notes/0.7.4-plan.md · docs/notes/0.7.4-brief.md (0.7.4: plan, results, fix rounds)
- docs/notes/0.7.3-brief.md (the release steps) · docs/notes/0.7.3-plan.md (the 0.7.3 plan, results, fix round)
- docs/notes/0.7.2-plan.md (0.7.2)
- docs/notes/next-release-plan.md (0.7.1) · docs/notes/paid-guard-next-brief.md (the SECURITY.md classes) · docs/notes/paid-guard-plan.md (§8: 0.7.0)
- docs/STATUS-history-2026-11.md (the old STATUS) · docs/ROADMAP.md
