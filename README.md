<p align="center"><strong>smartuse</strong></p>
<p align="center">A plugin for Claude Code: a safety floor for shell commands, one line that says what Claude is doing, memory that survives a compaction, a kickoff from one line, and a receipt for every run.</p>
<p align="center">
<a href="LICENSE"><img alt="MIT" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
<img alt="Claude Code 2.1.332+" src="https://img.shields.io/badge/Claude%20Code-2.1.332%2B-black">
<img alt="plugin evals 10/10 (0.5.0)" src="https://img.shields.io/badge/plugin%20evals-10%2F10%20%280.5.0%29-brightgreen">
<img alt="tests 8929 hook + 36 bench cases" src="https://img.shields.io/badge/tests-8929%20hook%20%2B%2036%20bench-brightgreen">
<a href=".github/workflows/ci.yml"><img alt="CI" src="https://github.com/justyk99/smartuse/actions/workflows/ci.yml/badge.svg"></a>
</p>

## What you get

- **A kickoff from one line.** It reads your repo, asks a few multiple-choice questions and writes a spec a fresh session can run (`make-prompt`).
- **A safety floor.** Dangerous shell commands are denied, even in bypass mode (`bash-guard`, `file-guard`).
- **A receipt for every step.** Minutes, tokens and the model that ran each plan step (`run-plan`, `ledger`, `receipts`).
- **A heartbeat.** One line says whether Claude is working, waiting on an agent, waiting on you, or stalled (`status`).
- **Nothing lost to a compaction.** After a long chat is shrunk to a summary, the job's files are reopened before anything is sent (`recall`). If you switch it on, every idea you give is kept and filed (`track`).

## Which one do I use?

| You want… | Type this |
| --- | --- |
| A big job turned into a ready kickoff from one rough line | `/smartuse:make-prompt <one line about the work>` |
| A written plan run, with a model chosen for each step | `/smartuse:run-plan <task.md> --routing safe` |
| To know if Claude is still working, waiting or stuck | `/smartuse:status` (and `/smartuse:status install` for the status line) |
| To check that smartuse is working | `/smartuse:doctor` |
| Replies that are shorter, simpler or more technical | `/smartuse:reply-style` |
| What a run cost, and each plan step's model and tokens | `/smartuse:ledger`, then `/smartuse:receipts` |
| Every idea you give kept and filed | In your own terminal in the repo, Git Bash or another bash shell (PowerShell 5.1 fails on `&&`): `mkdir -p .claude && echo 'track: docs/track' >> .claude/smartuse.local.md && echo '.claude/*.local.md' >> .gitignore` (see [Memory that survives](#memory-that-survives-track-opt-in)) |
| Feature docs updated after your own commit | `/smartuse:living-docs <task-folder> <commit>` |
| A command a guard blocked, and you want it to run | `! <command>` in the chat, or `/plugin configure smartuse@smartuse` and add the rule to Rules off (a few rules are always on) |

Nothing to type for the rest: the guards, `recall` and the heartbeat run on their own.

![demo: one line in, kickoff out, the receipts table](docs/media/demo.gif)
<p align="center"><sub>Replay of the real 2026-10-21 bench run (<code>bench/results-example/2026-10-21-csv-export/</code>); rendered from the captured output by <code>scripts/render-demo.py</code>, nothing mocked.</sub></p>

## Quick start (4 steps)

1. Install, in Claude Code: `/plugin install smartuse --marketplace justyk99/smartuse`. From your shell instead: `claude plugin marketplace add justyk99/smartuse && claude plugin install smartuse@smartuse`.
2. Restart Claude Code (the hooks load at start). Every hook starts through `bash` and Python 3: on Linux without `bash` on the PATH (or Windows without Git for Windows) no hook runs and nothing says so ([No bash](docs/REFERENCE.md#windows)).
3. `/smartuse:doctor` proves the hooks are live: every check line should say PASS. A `try next:` line at the end is a suggestion, not a failure.
4. `/smartuse:status install` prints the one line to paste into your settings for the heartbeat status line; it survives plugin updates.

Then try `/smartuse:make-prompt <one line about the work>`. It is the costliest skill: `quick` mode took 0.9 to 1.8 minutes and 3.1k to 3.9k output tokens on three real asks (see [Measured](docs/REFERENCE.md#measured)).

Update later: `claude plugin marketplace update smartuse && claude plugin update smartuse@smartuse`, then restart.

It needs Claude Code 2.1.332 or newer and Python 3.9 or newer. Without Python the hooks cannot run, the session starts anyway, and the session start says so. On Windows it also needs Git Bash (see [Windows](docs/REFERENCE.md#windows)).

## What it does

smartuse is nine skills (commands you type, such as `/smartuse:status`) and eight hooks (small scripts Claude Code runs on events, such as a tool call). The blocks below follow the order you meet them. Every table and switch is in [docs/REFERENCE.md](docs/REFERENCE.md).

### The safety floor: `bash-guard` and `file-guard`
**Problem.** A model can run a command you cannot undo.
**What you see.** The call is denied, and the reason ends `[rule <name>]`. Denied: a download piped into a shell (`curl … | sh`), `sudo`, recursive deletes of a tree, world-writable chmod, credential-file reads, destructive SQL through shell tools, force-push, svn revert, its git twin `git-discard` (`git reset --hard`, `git clean -fd`, `git checkout .`, `git stash drop`; since 1.0.7), and writes to the human-only files and to the hooks' own records. Since 0.7.0 it also denies a script that calls a per-call billed API until the owner gave a go (the paid check), and names the safe alternative. It reads the Bash, PowerShell and Monitor tools, and fires even in bypass mode.
`file-guard` keeps the adapter (`.claude/smartuse.local.md`, the file that holds your per-repo settings), the pin file, the launcher's remembered interpreter, the paid-run counter and the session transcripts read-only for the model.
**Switch.** On at the light level by default. `/plugin configure smartuse@smartuse` sets Strict guards, Rules off and Wait gate; Claude cannot change them for itself. See [Switches](docs/REFERENCE.md#switches).

**A guard blocked something you wanted?** Three ways out:
- Run the command yourself in the chat with `! <command>`, as the denial's own text says.
- Switch the rule off: `/plugin configure smartuse@smartuse` → Rules off → the name in `[rule <name>]`. A few rules are always on and say so in the denial.
- Claude cannot switch a guard off for itself.

### The heartbeat: `status`
**Problem.** A long run goes quiet, and you cannot tell if Claude is working, waiting or stuck.
**What you see.** `/smartuse:status` prints one line, for example `working · waiting on agent: general-purpose 4m12s · step 3/6 build·opus "tests"`, `waiting on you · 3m`, `NEEDS YOU: which rounding rule?`, `STOPPED · handed off 20:41 (builder) — nothing will wake this session` or `stalled? no activity 6m`. 0 model tokens to compute; showing it in a chat costs a few tokens.
**Switch.** Always on. `/smartuse:status install` puts it in the terminal status line. The wait gate (off by default; on in Strict, or with the Wait gate option) blocks, once, a hand-off with nothing armed to wake the session.

### Recall after a compaction: `recall`
**Problem.** A compaction is when Claude Code shrinks a long chat into a summary. After it, Claude may send work from the summary alone, and the summary is not a source.
**What you see.** A send command (`publish: python send.py`) or an upload tool is denied until every source file has been read again: `bash-guard: fresh-source — 2 of 3 sources not opened since the last compaction (14:02): photos/a.jpg, photos/b.jpg. Open each with Read, then retry. Nothing was sent.` At the squeeze the summarizer is told to keep the source paths and your last prompts verbatim. Right after it, Claude is told which files to reopen, and the status line counts squeezes (`· squeezed 2× (last 14:02)`). At session start Claude gets the first lines of your `handoff:` note, and a stale line when it is older than the last commit.
**Switch.** Always on. The gate needs `sources:` plus `publish:` or `publish_tools:` in `.claude/smartuse.local.md`; the session-start note needs `handoff:`. See [Configure per repo](docs/REFERENCE.md#configure-per-repo-optional). 0 model tokens to compute.

### Memory that survives: `track` (opt-in)
**Problem.** An idea you give in chat is lost when the session is compacted, cleared or resumed. A session can also say "recorded" and not have recorded it.
**What you see.**
- *Capture.* Each message you send is stored word for word in `~/.claude/smartuse/projects/<key>/inbox-YYYY-MM.jsonl` (one file a month since 1.0.3), outside your repo and never in git.
- *Filing.* The reply ends with lines such as `Filed: idea — yk wants the report exported as a PDF` (the message id is optional: without it the line files this turn's message; the id is needed to file a message of an earlier turn and a second item of one message, and the hook keeps a linked worktree's line as a proposal with the id it bound to). The hook writes them into `IDEAS.md`, `DECISIONS.md` and `TASKS.md` in your track folder. A turn that leaves a message unfiled is sent back, at most twice. Since 1.0.9 a one-line reminder to end the reply with that line is added to the context when your message arrives.
- *Digest.* At session start Claude is told the asked decisions (with their age from 7 days on, since 1.0.9), open ideas, unfiled messages and tasks being done, plus a short list of decisions (0.8.1; a `picked` one carries its reason).
- *Left open (1.0.9).* A reply can end with `Open: <what was paused or left half-done> — undo: <how to put it back>`. The list is kept in the state folder (not in git) and shown first at every session start, so a paused job is put back before work goes on; `Update: O-0003 closed — <evidence>` closes it. A background task that ends failed or killed is added by itself (a deliberate stop is not), and a task line closes by itself after 3 days. At most 50 lines are open at once; a line from another session is marked, with its age, because it may still be running.
- *Find.* `/smartuse:track find <words>` searches the record and the messages you typed in the newest 3 months (`find --all` reads every month; at most 10 hits). `/smartuse:track show <id>` prints one message word for word and, since 1.0.2, the gist of Claude's reply to it.
- *Both sides.* Since 1.0.2 the hook also keeps the first 600 characters of Claude's reply to each turn, next to your message in the state folder, masked like your text. Months later, `find` and `show` bring back what was said and decided, not only what you typed.
- *Backfill.* `/smartuse:track backfill [days]` keeps your old messages from the transcripts Claude Code still holds for this repo, searchable only. Claude Code deletes transcripts after `cleanupPeriodDays` (30 by default), so run it before they go.
- *Caps (1.0.3).* A record file holds 200 lines. Once it passes 150, closed lines (built, parked, dropped, decided, done) 14 days old move to `archive/`, and a file at 200 gives its oldest closed lines to `archive/` whatever their age (1.0.9) so a new decision is never refused while closed lines are in it; the digest warns from 180 lines; a full file's refusal names the oldest open items and the `Update:` line that frees room. `find` searches the newest 3 months of messages and says so; `find --all` searches every month. After a rename or on a new laptop, `/smartuse:track move <old path>` prints the one command you run yourself to bring the inbox along.
- *Progress page.* `docs/track/PROGRESS.md` is one phone-sized page: what finished, now and next, and your ideas with their state.

**Switch.** Off until you add one line, `track: docs/track`, to the adapter `.claude/smartuse.local.md` (only you can write that file; Claude cannot). `track: off` or no line means off. No second AI and no second session; 0 model tokens to compute.
**Cost.** At each session start the digest adds up to 9,000 characters to the context (the Filed grammar, 883 characters since 1.0.9, is printed at startup and clear only; resume and compact print a one-line pointer of 78). Since 1.0.2 a message costs one more model turn only when Claude did not file it in its reply: a reply with one `Filed:` line for each message of the turn passes with no extra turn (the usual turn has one message). A second item of one message, or a message of an earlier turn, needs its id in the line, so a reply that cannot name it yet can still be sent back once; the reminder adds one line of about 100 characters to each message that will be filed; a reply that leaves a message unfiled is sent back (a gate block, at most twice per turn). The reply gist adds at most 600 characters per turn to the inbox file on disk, and nothing to the context.
To switch it on, type this in your own terminal in the repo (no restart: capture starts with your next message, the digest at the next session start):
```bash
mkdir -p .claude
echo 'track: docs/track' >> .claude/smartuse.local.md
echo '.claude/*.local.md' >> .gitignore
```
`/smartuse:track` lists the unfiled messages and runs nine checks. Full detail: [Track in full](docs/REFERENCE.md#track-in-full).

### One line in, a kickoff out: `make-prompt`
**Problem.** A planner needs paths, owners, absolute dates, non-goals, gated deliverables and open questions with owners. Nobody types that by hand every time. Half of it is in your repo; the other half is in your head.
**What you see.** `/smartuse:make-prompt add PWA install to the player site`. It first checks your repo (reference code, owners from git log, lockfiles, missing tools, past tasks, incidents in memory). Then come at most 3 screens of multiple-choice questions: option 1 is Claude's evidence-backed guess, and "I don't know" is always allowed. You get an 8-section kickoff saved in your task folder, a 5-line summary for your team and a 14-line self-check.
**Switch.** You type it. `quick` asks no questions and marks every guess `assumed:`. It reads a lot (budget 1–8 minutes and real plan usage per kickoff) and refuses one-file fixes.

### Run the plan: `run-plan` and `--until-done`
**Problem.** A written plan has to be run, and you want to know which model did which step.
**What you see.** `/smartuse:run-plan <task.md> --routing safe`. A pre-flight checks that each unit's tools and input files are on this machine (else `needs-machine`). A dry-run table routes each unit (judgment / build / mechanical / command / verify) to a model, with the reason. Then foreground agents run with a model per tier, with one escalation, and a fresh agent reviews every delegated build. One progress line is printed per unit. A `command` unit is one shell command in the background, with no model.
**Switch.** `--routing off` is the baseline for your own A/B. `--until-done` keeps going without "go": a Stop gate refuses to end the turn while units or the repo check (`check:` in the adapter) are unfinished. It stops only for a real human question, a double failure, a rule gate or the cap.

### Receipts and ledger: `receipts`, `ledger`
**Problem.** You cannot tell what a run, or a single plan step, cost.
**What you see.** `/smartuse:receipts [task]` prints one row per plan step: `# · step · tier · model · override · outcome · esc · verify · calls · in · out · check`, plus each model's share of agent output. Tokens come from a hook, never estimated. `/smartuse:ledger [N | task word | all]` shows every run's minutes, fresh and cached input, output tokens and self-check, with medians, and under it the steps of each run-plan run.
**Switch.** Always on; a Stop hook writes the lines from the session transcript. 0 model tokens to compute; showing the table in a chat costs tokens.

### Docs that follow the code: `living-docs`
**Problem.** Feature docs go stale after a commit.
**What you see.** After a commit it makes, in a repo that has a docs root (a `docs/` folder or a `docs_root:` in the adapter), Claude calls `living-docs`; elsewhere it does not. For your own commits run `/smartuse:living-docs <task-folder> <commit>`, or add that line to your commit procedure. It writes `DEV.md` (developers) and `USER.md` (operators) per feature, only the sections the diff touched, from the diff and the task notes. It runs forked on Sonnet, so even a skip costs a model run: that is why Claude is told not to call it without a docs root.
**Switch.** Claude calls it after its own commits when there is a docs root; you run it for yours.

### Reply styles: `reply-style`
**Problem.** Claude's replies are too long, too technical or too thin for you.
**What you see.** `/smartuse:reply-style` lists 7 voices (lcd · bluf · engineer · teacher · minimal · plain · memo) with who each is for and its pros and cons, then installs your pick as a Claude Code output style.
**Switch.** `/smartuse:reply-style <name>` to change; `/smartuse:reply-style off` or `/output-style Default` to go back.

### Proof it is on: `doctor`
**Problem.** "Is smartuse working?"
**What you see.** `/smartuse:doctor` checks Python, the registered hooks, the heartbeat, `bash-guard` and `file-guard`, each PASS or FAIL with the fix, plus the guard level and any rules switched off. Claude tries one harmless canary per guard; a live guard denies it. Since 0.7.9 a last line `!-line guard:` says whether a skill's `!` lines reach the guard (`live`, `not live` or `unclear`). Since 0.8.0 a `tracking:` line says `off`, `on`, `PASS` or `FAIL`. Since 1.0.8 it ends with up to three `try next:` lines, one for each thing not set up yet (the status line, `track`, a first `make-prompt`), each with its command. 0 model tokens to compute; it makes two harmless denied calls, which show as denials in logs.
**Switch.** Run it whenever nothing seems to happen.

## Honest limits
The short list. Every limit, with its reasons, is in [Honest limits in full](docs/REFERENCE.md#honest-limits-in-full) and `SECURITY.md`.
- Skills and styles are instructions. The hook is the only enforcement.
- A skill pre-approves only its own launcher commands and a few single programs (`ls`, `date`); any other `bash …` command asks, and no skill pre-approves `python3` (since 0.7.6). A skill's `!` lines run before any `PreToolUse` hook. Since 0.7.9, on Claude Code 2.1.332 and later, `bash-guard` reads them too. An older Claude Code ignores that entry with a debug-log warning. A hook that times out lets the line run, and a `!` command you type yourself reaches no hook. `/smartuse:doctor` says whether the guard is live.
- `track` keeps what you typed and what the reply says it filed; it cannot judge the filing. One idea of three filed, or an idea marked `none`, is not caught by rule. The unfiled gate sends a turn back at most twice, then lets go and keeps listing the message. Whether "pushed", "recorded" or "done" comes with proof is not checked yet. A message that fires no hook (a phone or remote message) is added at the next Stop. A cloned repo that ships an adapter with a `track:` line switches capture on.
- Subagents cannot ask you questions. Unknowns come back as `unknown: … → who`.
- The wait gate is off by default (since 0.6.1). Its reply trigger is a pattern match and any live background task counts as the watcher, so it catches the plain case, not every case. A scheduled check-in can fail to arrive (seen on 2026-10-22); a background watcher in the same session, such as `hooks/watch.py`, is the surer wake-up. `wait_gate: off` in the adapter turns it off.
- `recall` counts a Read; it cannot tell whether the file was understood, and the summary's quality is the model's. It gates the named send commands through Bash, PowerShell and Monitor and upload tools whose name holds upload, send, publish, post, share or submit. It does not gate a click on a page's own Send button, or a send hidden inside another program (`python -c`, a script that calls the send). A failed Read does not count as opening a source. A `**` or `*` source pattern that meets a link is refused; name the job's folder instead.
- A command the gate cannot read counts as a send while the sources are unopened: over 32 KB, heredocs past the scan cap, several command substitutions, a string handed to another shell (`-c`, `eval`, `iex`, `cmd /c`, `-Command`), and some PowerShell shapes (typographic quotes or dashes, escaped quotes, a block comment, `Start-Process`). Accepted over-denies cost one turn each, for example `npm start` in PowerShell right after a compaction (only when `publish:` is listed). A backtick escape inside the word `Start-Process` is not caught yet.
- The gate does not see a command built at run time (variables, brace or glob expansion, `$'…'` quoting), and some other ways of handing a command to another shell are not yet recognised. The older rules reach PowerShell only as far as `ps-download-exec`, `ps-rm-root` and `owner-file`; a `-File` script's body is not read. They are slow on a very long, dense command, so such a command can outlast the hook's timeout, and a hook that times out lets the call through. A Python start slower than about 6 s has the same effect.
- The paid check stops honest mistakes, not a forged approval. It reads text, so runs are counted and money is not. The vendor's own spend cap or rate limit is the backstop. It does not see a command handed to another shell in a way it does not parse, helper modules, a script past 256 KB, a script's own child processes, some folder changes, or the owner's own delete of the state folder (which resets the count). It also over-denies: a paid run beside a PowerShell loop counts as a repeat, and `sed`, `awk` or `python` on the adapter are refused.
- With Claude Code's sandbox on, Bash cannot write under `~/.claude`, so the skills' state writes are refused inside it. The hooks run outside the sandbox and still write the per-agent receipts and the heartbeat.
- Routing is measured on **four** bench asks so far: median cost −24 % on both routed dials, agent output not lower, one aggressive run left failing tests. It is one fixture repo, a direction and not a claim; real-repo runs decide whether it holds. The cost column is the session's own `total_cost_usd`, not an estimate. All numbers, with dates and conditions: [Measured](docs/REFERENCE.md#measured).

## Privacy and uninstall
**What it reads.** Every hook reads the event Claude Code sends it (tool name and input, session id, project folder, transcript path). Beyond that, each hook reads the files listed for it in [What it reads and writes](docs/REFERENCE.md#what-it-reads-and-writes) (its own state, the adapter, the session transcript and the like). The heartbeat keeps a tool's name, ids, agent type and times, never its arguments, file contents or prompts.
**What it writes.** The hooks are small Python files that import no network library. They write under `~/.claude/smartuse/` (the state folder: heartbeat, receipts, ledger, counters). Inside your repo they write nothing, with one exception that only you can switch on: with a `track:` line in your adapter, `track` writes its record and its progress page into that folder (default `docs/track/`). Your raw messages are stored only in the state folder, never in the repo. Two side effects: Python's compiled bytecode of the hooks in the plugin's folder, and, when a session runs `watch.py`, what `git fetch` writes in your clone.
**Network.** The eight hooks make no network call and start no process of their own, except `until-done`, which runs the `check:` line of your adapter (a fixed shape such as `npm test`, or a script you pinned by hash). `watch.py` is not a hook: a session starts it after a hand-off, and with `--git` it runs `git ls-remote` against the remote you name.
**Uninstall.** Type these two commands in your own terminal. Claude cannot run them: the guard refuses the plugin command's uninstall and marketplace-remove verbs for smartuse, so the switch stays yours.
```text
claude plugin uninstall smartuse@smartuse
claude plugin marketplace remove smartuse
```
They take out the plugin: its hooks, skills and styles. Restart Claude Code afterwards. What stays, because Claude Code does not know about it: the state folder `~/.claude/smartuse/` (delete it yourself; Claude is refused a delete of it since 0.7.8), a reply style you installed, the `statusLine` key if you ran `/smartuse:status install`, each repo's track folder and adapter, and the trust file if you pinned a `bash <script>` check. The kickoffs, `DEV.md` and `USER.md` the skills wrote into your repo are your documents. The file-by-file lists and the exact delete commands are in [Uninstall](docs/REFERENCE.md#uninstall) and [What it reads and writes](docs/REFERENCE.md#what-it-reads-and-writes).

## More
- [docs/REFERENCE.md](docs/REFERENCE.md): the full skill and hook tables, Switches, Track in full, Measured, Windows, Configure per repo, Uninstall, What it reads and writes, the repository map, the release history.
- [CHANGELOG.md](CHANGELOG.md): what changed in each version.
- [SECURITY.md](SECURITY.md): what the guards see and do not see; security reports go here.
- [docs/ROADMAP.md](docs/ROADMAP.md): what shipped on the way to 1.0, and what comes next.
- [CONTRIBUTING.md](CONTRIBUTING.md): issues and PRs are welcome. Every change to a hook needs its test (`plugins/smartuse/hooks/tests/`); `bash plugins/smartuse/hooks/tests/all.sh` runs every suite.

## Credits and prior art
Built on Claude Code's official mechanisms only (skills, hooks, output styles, plugin evals). Ideas acknowledged: Anthropic's "let Claude interview you" pattern, the Living Docs template (Diew), superpowers `brainstorming` (obra), NawkaRouter / claude-router / gearbox for the routing-ladder shape, gstack for proving that a story and a 30-second install matter, Shape Up for appetite · rabbit holes · no-gos. Details and sources in `docs/research/`.

## Author
JustYK — a full-stack developer who grew this inside a legacy ASP.NET back office and a Vue 3 / .NET 8 rebuild, one incident at a time. MIT.
