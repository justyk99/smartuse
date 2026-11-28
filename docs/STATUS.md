STATUS: smartuse · updated 2026-11-27
FINISH LINE: smartuse 1.0, driven by the plan in docs/ROADMAP.md
Done when (assumed from the old Next list): 1 0.6.1 released (done 2026-11-11) 2 0.7.0 paid-call guard released (done 2026-11-23) 3 0.7.1 hardening released (done 2026-11-24) 4 0.7.2 the scan reads every line released (done 2026-11-25) 5 0.7.3 the ledger line is kept released (done 2026-11-26) 6 0.7.4 the paid count is found at any path length released (done 2026-11-27) 7 0.7.5 Python starts isolated released (done 2026-11-27) 8 0.7.6 the skills ask for less released (done 2026-11-27) 9 0.7.7 one view of a run released (done 2026-11-27) 10 the 1.0 items on docs/ROADMAP.md closed
Now: 0.7.8, the guard batch, in progress (0.7.7 released 2026-11-27). Merged on `fix-0.7.8`: T0 stdin, E1, F4 `--put` keeps the hooks' fields, F1 `owner-folder`, F2 `settings-staged`, F3 the `env` names, the four review rounds with one fix round each; F5 docs written, with the T2 counts and the T3 line left as placeholders. Left: T2 (running), T3, the bare publish scan, CI's five jobs on `claude/fix-0.7.8`, then main. Plan docs/notes/0.7.8-plan.md.
Next: 0.7.9, "the hooks file" ("To 1.0" item 3b in docs/ROADMAP.md): the launcher's shell start line and a `PreSkillShellCommand` hook, each after its experiment; Python's own start-up names in the fallback start; F1b (refuse the delete of a state folder) if the decision waited.
NEEDS YOU (2): 1 a tag only if you want one · 2 leftovers you delete (the permission system refused Claude): old worktrees under `.claude/worktrees/` (all merged), `f2-074/scratch/`, `tmp.*` folders in the system temp folder from builders' suite runs, and scratch folders in this session's temp area
## Last 3 cards
- 2026-11-27 0.7.7 released: CI green on the work branch, CHANGELOG dated, stale-wording grep clean, bare scan 0 private hits, main fast-forwarded and pushed
- 2026-11-27 0.7.6 released: CI green on the work branch, CHANGELOG dated, stale-wording grep clean, bare scan 0 private hits, main fast-forwarded and pushed
- 2026-11-27 0.7.5 released: CI green on the work branch, CHANGELOG dated, stale-wording grep clean, bare scan 0 private hits, main fast-forwarded and pushed
## Unknowns
- accepted (SECURITY.md): a delete of the state folder, by a command that names it, resets the paid count: deliberate tampering with the owner's own state (a copy over the live counter and a permission change are denied by `owner-folder` since 0.7.8)
- open, the maintainer's (0.7.8 D-YK55): may Claude still delete a state folder. Yes → F1b, 15 minutes (0.7.8 if early, else 0.7.9). No answer → deletes keep running as shipped
- assumed, not measured (0.7.8 E1): a `!` command the owner types, or one in their own terminal, reaches no hook (the `sudo` rule's reason has relied on it) → the maintainer types one `! cp -r …` into a state folder once (F1 acceptance step 4)
- assumed, not measured (0.7.8): Linux and macOS, any Claude Code other than 2.1.332, and PowerShell forms beyond the cases' list match the new rules as the Windows laptop does; `HOMEDRIVE`, `HOMEPATH`, `CLAUDE_CODE_GIT_BASH_PATH` and the loader names on the `env` list come from outside the repo, not re-measured → CI's five jobs on the pushed branch, then a report
- low (0.7.8 T0): `recall-test.sh` and `fresh-gate-test.sh` never make a junction on the laptop (path conversion), so recall's six link cases print SKIP → 0.7.9
- closed in 0.7.4 (F1, F2): a paid counter left in a full-key folder of any length after `LongPathsEnabled` is switched off is refused and named by doctor; a machine where it was already missed is refused until one folder is deleted (SECURITY.md)
- closed in 0.7.4 (F3): "path too long" is picked by the error the system gave; the counter-side tails no longer name the adapter
- low, flaky under load: watch-test's "push without the file" case now gives the watcher 30 s (0.7.4 F4, 63 PASS three times at low priority); run.sh's F7 timing case (1 s limit) took 2.16 s once beside a game, 0.13 to 0.16 s in 5 runs alone → widen only if it repeats in a quiet run
- assumed, not measured (0.7.5 E1): a real Store Python behaves as Python's documentation says with `-I -S -X utf8` (only the Store alias stub is on the laptop; the stub takes the flags, ignores them and exits 9009 as before) → a report
- assumed, not measured (0.7.5 E1): the Python install manager's aliases (a `WindowsApps` hit is still never trusted, so such a machine keeps two starts per event, both isolated) → a report
- assumed, not measured (0.7.5 E1): Linux, macOS and bash 3.2 start every hook isolated and the launcher runs on bash 3.2 (no machine here) → CI's five jobs on the pushed work branch before main moves
- assumed, not measured (0.7.5 E1): any Python other than 3.13 and any older than 3.9, another Windows build or Git Bash version, `py` with its own settings file, the cost of the first event (the cold probe), and a quiet laptop (E1e ran with the laptop in use) → a report, or the next quiet run
- assumed, not measured (0.7.6 E1): any Claude Code other than 2.1.332, the README's floor 2.1.300 included, substitutes `${CLAUDE_PLUGIN_ROOT}` in an `allowed-tools` rule and matches the quoted command as 2.1.332 does (two reports say so) → a report; an older one stops a skill at load with Claude Code's own line (CHANGELOG 0.7.6)
- assumed, not measured (0.7.6 E1): Linux and macOS match the rules and load every skill as the Windows laptop does (no machine here; CI starts no Claude session) → a report
- assumed, not measured (0.7.6 E1): a permission mode other than `default` (accept-edits, don't-ask, auto, bypass) → a report
- assumed, not measured (0.7.6 E1): a plugin installed from the marketplace behaves as the one loaded with `--plugin-dir` (the copy was loaded from a folder) → the maintainer's own install, once
- assumed, not measured (0.7.6 E1): a plugin root with a non-ASCII character or a `$` is substituted and matched → a report
- assumed, not measured (0.7.6 E1): a model types `--unit`, `--run`, `--get`, `--receipts`, `--state-dir --create` and the watcher command in the form the rule names (only `--put pending.json` was typed by a model, 19 of 19 ran) → the first real run-plan and make-prompt run; the denial would show as a prompt
- assumed, not measured (0.7.6 E1): sonnet on the forked and the model-invoked routes (`haiku` only there) → a report
- assumed, not measured (0.7.6 E1): more than one run per cell of the argument-tail table, and a compound command a model types in a skill's turn (the five tails were typed as the skill's argument after `/smartuse:ledger`, one run each) → a later round
- assumed, not measured (0.7.6 E1): reply-style, which cannot be loaded headless (its `!` lines read outside the project) → its proof is the static check and a grep; a typed `/smartuse:reply-style` by the maintainer
- assumed, not measured (0.7.7 V1, V2): `ledger.py --view` prints the golden text and skips a bad line on Linux and macOS as on the Windows laptop (`ledger-test.sh` ran only here; no machine here), and the skill's `--view *` rule behaves as 0.7.6's `--report` rule did on any Claude Code other than 2.1.332 and any mode other than `default` → CI's jobs on the pushed work branch before main moves, then a report
- method M's Stop wait is two-valued (about 0.33 or 0.57 s): not gated → look before 1.0
- open, documented: some ways of handing a command to another shell are not recognised; an adversarial PowerShell tokenisation hunt not done → on a reported miss
- later, asked of the maintainer: .smartuse-terms.local on this machine · day-45 check Thu 26 Nov · plugin icon before the 1.0 listing · release page + tag v0.4.0 · README's new lead line · Typefully for LinkedIn
- old worktrees: f1, f23, f3, lf-a…lf-e, sec-a…sec-j, sec-docs, pg7-a, pg7-b, pg7-ref (all merged) → remove with the maintainer's ok
- locked rules and traps (one Python start per hook, history rewrite 2026-11-06, run suites one at a time, Claude Code stops background suites on low memory: restart only on the maintainer's word) → see the history file
## Job sheets (repo-relative: this repo is public)
- docs/notes/0.7.6-plan.md · docs/notes/0.7.6-brief.md (0.7.6 and 0.7.7: plan, results, fix rounds)
- docs/notes/0.7.5-plan.md · docs/notes/0.7.5-brief.md (0.7.5: plan, results, R1)
- docs/notes/0.7.4-plan.md · docs/notes/0.7.4-brief.md (0.7.4: plan, results, fix rounds)
- docs/notes/0.7.3-brief.md (the release steps) · docs/notes/0.7.3-plan.md (the 0.7.3 plan, results, fix round)
- docs/notes/0.7.2-plan.md (0.7.2)
- docs/notes/next-release-plan.md (0.7.1) · docs/notes/paid-guard-next-brief.md (the SECURITY.md classes) · docs/notes/paid-guard-plan.md (§8: 0.7.0)
- docs/STATUS-history-2026-11.md (the old STATUS) · docs/ROADMAP.md
