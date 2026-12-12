# Getting started with smartuse

This guide is for your first hour with the plugin. For every table, switch and limit, see [REFERENCE.md](REFERENCE.md).

## 1. What it is

smartuse is a Claude Code plugin: nine skills (commands you type, such as `/smartuse:status`) and a set of hooks (small scripts Claude Code runs on events).
The hooks deny dangerous shell commands, keep a heartbeat of what Claude is doing, write a receipt for each run, and make Claude reopen its sources after a compaction.
The skills turn one line into a kickoff, run a plan, show costs, set a reply style and check the setup.

## 2. Requirements and install

You need:

- Claude Code 2.1.332 or newer.
- Python 3.9 or newer, as `python3`, `python` or `py -3` on the PATH.
- `bash`. Every hook starts through `bash`. On Windows that means Git for Windows (Git Bash).

Install, inside Claude Code:

```text
/plugin install smartuse --marketplace justyk99/smartuse
```

Or from your shell:

```text
claude plugin marketplace add justyk99/smartuse && claude plugin install smartuse@smartuse
```

Then restart Claude Code. The hooks load at start.

Update later, from your shell, then restart:

```text
claude plugin marketplace update smartuse && claude plugin update smartuse@smartuse
```

Uninstall is two commands you type in your own terminal (Claude is not allowed to run them). See [Uninstall](REFERENCE.md#uninstall) for what stays behind.

## 3. Quick start (5 minutes)

1. **Start a session** in a repo, after the restart.
2. **Run `/smartuse:doctor`.** It prints five checks: Python, Hooks registered, Heartbeat live, Bash-guard live, File-guard live. Each says PASS or FAIL with a fix. It ends with `All five PASS` or `N of 5 FAIL`. It also prints a `Level` line, a `tracking:` line and an `!-line guard:` line. Claude makes two harmless calls that a live guard denies; those denials are the PASS. `try next:` lines at the end are suggestions, not failures.
3. **Run `/smartuse:status`.** It prints one heartbeat line. Typed in the session, it always shows `working · thinking 0s · 0 calls this turn`, because it runs inside your own new turn. For a live view, run `/smartuse:status install` and paste the `statusLine` line it prints into `~/.claude/settings.json` yourself, then restart. The skill never edits your settings.
4. **Try a first kickoff, cheaply:** `/smartuse:make-prompt quick dry add a CSV export to the orders page`. `quick` asks no questions and marks every guess `assumed:`. `dry` writes only to a scratch folder, not into your repo. This is the costliest skill: `quick` took 0.9 to 1.8 minutes and 3.1k to 3.9k output tokens on three real asks ([Measured](REFERENCE.md#measured)). It refuses one-file fixes.

## 4. The skills

Cost here means model tokens. "0 model tokens to compute" means a script makes the output; showing it in the chat still costs a few tokens.

### doctor
Checks that Python runs, the hooks are registered, the heartbeat is live and both guards deny their canary.
Command: `/smartuse:doctor`
Example: run it right after install, or whenever nothing seems to happen.
Cost: 0 model tokens to compute. It makes two harmless denied calls, which show as denials in logs.

### status
Shows in one line whether Claude is working, waiting on an agent, waiting on you, stopped or stalled.
Command: `/smartuse:status`, and `/smartuse:status install` to print the status line snippet.
Example: `waiting on you · 4m12s` means the turn ended and nothing happens until you type. `stalled? no activity 6m10s` means no hook event for 5 minutes; you decide whether to interrupt.
Cost: 0 model tokens to compute.

### make-prompt
Turns a rough one-line ask into a kickoff: it checks the repo, asks at most 3 screens of multiple-choice questions, and saves an 8-section kickoff in your task folder, plus a 5-line summary and a 14-line self-check.
Command: `/smartuse:make-prompt [quick] [dry] <one-line ask>`
Example: `/smartuse:make-prompt add PWA install to the player site`
Cost: the costliest skill. Budget 1 to 8 minutes and real plan usage per kickoff.

### run-plan
Runs a saved kickoff as a plan. It prints a dry-run table that routes each unit to a model, then runs the units, one receipt each, with a fresh agent reviewing each delegated build. You must start it yourself; Claude never calls it.
Command: `/smartuse:run-plan <task folder or task.md> [--routing off|safe|aggressive] [--units N] [--yes] [--until-done]`
Example: `/smartuse:run-plan .task/ACTIVE/csv-export/task.md --routing safe`
Cost: it spends plan usage on agents. `--routing off` is the baseline if you want to compare.

### receipts
Shows one row per plan step of the latest run-plan run: tier, model, outcome, verify, calls and tokens.
Command: `/smartuse:receipts [task name | all]`
Example: `/smartuse:receipts csv-export` to see which model did step 3.
Cost: 0 model tokens to compute. Tokens come from a hook, never estimated.

### ledger
Shows every run of make-prompt, run-plan and living-docs with minutes, tokens and self-check, with medians.
Command: `/smartuse:ledger [N | task word | all]` (no word means the last 10 runs)
Example: `/smartuse:ledger all`
Cost: 0 model tokens to compute. A row appears only after a run finishes its hand-off; before that it says `ledger: empty …`.

### living-docs
Updates a feature's `DEV.md` and `USER.md` from a commit's diff and the task notes, only the sections the diff touched. Claude calls it after its own commits when the repo has a docs root (a `docs/` folder or `docs_root:` in the adapter). For your own commits, run it yourself.
Command: `/smartuse:living-docs <task-folder> <commit>`
Example: `/smartuse:living-docs .task/ACTIVE/csv-export a1b2c3d`
Cost: it runs forked on Sonnet, so even a skip costs a model run.

### reply-style
Lists 7 reply styles (lcd, bluf, engineer, teacher, minimal, plain, memo) and installs your pick as a Claude Code output style.
Command: `/smartuse:reply-style [show|off|try] [<style>] [--project] [--claude-md]`
Example: `/smartuse:reply-style try plain` follows the style for this conversation only, with no files written. `/smartuse:reply-style off` goes back to Default.
Cost: a normal model turn. A newly created style file needs one restart.

### track
Lists the messages the `track` hook kept that are not filed yet, and searches what was said and decided. Works only in a repo with a `track:` line in the adapter (see the track hook below).
Command: `/smartuse:track [find [--all] <2-4 words> | show <id> | backfill [days] | move <old path>]`
Example: `/smartuse:track find pdf export`
Cost: 0 model tokens to compute.

## 5. The hooks

These run on their own. You never type them.

| Hook | What it does | How you notice it |
|---|---|---|
| bash-guard | Denies dangerous shell commands in the Bash, PowerShell and Monitor tools, even in bypass mode: a download piped into a shell, `sudo`, recursive deletes, force-push, `git reset --hard` and similar. It also reads a skill's `!` lines. | The call is denied; the reason ends `[rule <name>]`. |
| file-guard | Keeps the adapter (`.claude/smartuse.local.md`), the hooks' own records and a few other files read-only for the model, and blocks Claude from changing this plugin's options in a settings file. | A Write or Edit is denied with a reason. |
| ledger / receipts | A Stop and SubagentStop hook writes run lines and per-step receipts from the session transcript. | Rows appear in `/smartuse:ledger` and `/smartuse:receipts`. |
| until-done | A Stop gate for `run-plan --until-done`: it refuses to end the turn while units or the repo check (`check:` in the adapter) are unfinished. | Claude keeps working instead of stopping; the status line shows `· loop block 1/6`. |
| wait gate | Off by default (on in Strict, or with the Wait gate option). Blocks, once, a hand-off with nothing armed to wake the session. | The status line shows `STOPPED · handed off …` or `waiting on <name> · watcher armed …`. |
| heartbeat | Writes a status file on every event. | `/smartuse:status` and the status line. |
| recall | After a compaction, Claude is told which files to reopen. With `sources:` and `publish:` or `publish_tools:` in the adapter, a send is denied until every source is read again. | `bash-guard: fresh-source — …`, and `· squeezed 2× (last 14:02)` in the status line. |
| track | Off until you add a `track:` line to the adapter. Then each message you send is kept word for word in the state folder, filed by the reply's `Filed:` lines, and summarized at session start. | `Filed: …` lines at the end of replies; `· 2 unfiled` in the status line. |
| paid guard | The `paid` check: denies a script that calls a per-call billed API until the owner gave a go. In the default light level it is on only in a repo whose adapter has a paid line. | A deny ending `[rule paid]` that names the safe alternative. |

To switch track on, type this in your own terminal in the repo (Git Bash or another bash shell; PowerShell 5.1 fails on `&&`):

```bash
mkdir -p .claude
echo 'track: docs/track' >> .claude/smartuse.local.md
echo '.claude/*.local.md' >> .gitignore
```

What the hooks read and write, file by file: [What it reads and writes](REFERENCE.md#what-it-reads-and-writes). The state folder is `~/.claude/smartuse/`.

## 6. Troubleshooting

**Python is missing.**
Session start prints `smartuse: Python 3 was not found (tried python3, python, py -3). Its guards, gates and status line are OFF.` and doctor's Python check fails.
Fix: install Python 3.9 or newer and restart Claude Code.

**Windows: `python3` is the Microsoft Store stub.**
On a stock Windows install `python3` is only the Store stub. The launcher (`hooks/py.sh`) tries `python3`, then `python`, then `py -3`, and remembers which one worked.
Fix: install a real Python 3.9+ so one of those names runs, then restart Claude Code.

**No bash.**
On Linux or macOS with no `bash` on the PATH, no hook runs and nothing says so. On Windows without Git for Windows, Bash, PowerShell, Write and Edit calls are refused with `blocking because Git Bash wasn't found`.
Fix: install bash (Git for Windows on Windows), restart, run `/smartuse:doctor`. No output at all from doctor means bash or Python is missing.

**Hooks are not live.**
Doctor shows `FAIL Heartbeat live — no event` or a guard FAIL, or the status line says `no activity recorded`.
Fix: restart Claude Code. If it persists, check that the plugin is enabled in `/plugin` and that Python runs.

**A guard denied a command you need.**
Fix, one of:
- Run it yourself in the chat: `! <command>`.
- Switch the rule off: `/plugin configure smartuse@smartuse` → Rules off → the name in `[rule <name>]`.
Some rules are always on; their deny ends `[rule <name>, always on]`. Claude cannot switch a guard off for itself. A command over 8,192 characters is denied as `[rule too-long]`: write it to a file and run the file.

**The status line does not show.**
Fix: run `/smartuse:status install`, paste the `statusLine` key into `~/.claude/settings.json` (replacing an old one), and restart. The snippet runs `~/.claude/smartuse/statusline.sh`; if that file is not there yet, restart Claude Code once first. If doctor prints a `statusline:` warning, your line names an old plugin folder; replace it with the line `/smartuse:status install` prints.

**Which rules are off, and which level am I on?**
Doctor's `Level` line shows the level, the rules switched off and any unknown name. Session start prints `smartuse: rules off: <names>`, and the status line adds `· N rules off`. A misspelt rule name changes nothing; doctor names it. The level and Rules off are set only by you, in `/plugin configure smartuse@smartuse`. Details: [Switches](REFERENCE.md#switches).

## 7. Windows native and WSL

What the repo docs state for Windows native ([Windows](REFERENCE.md#windows)):

- Git Bash is required: Claude Code runs hook commands through it on Windows.
- The PowerShell tool is on by default on Windows for claude.ai accounts; the guard covers it. `CLAUDE_CODE_USE_POWERSHELL_TOOL=0` turns it off, so every command runs through Bash.
- Each hook event costs one Python start, which can take seconds on Windows. The launcher remembers the working interpreter in `~/.claude/smartuse/interpreter` so the Store stub is not started each time.
- A `bash <script>` repo check for `--until-done` cannot be pinned on Windows; use one of the fixed check shapes (such as `npm test` or `pytest`).

The repo docs have no WSL-specific notes.
