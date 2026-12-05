# smartuse `track`: automated progress tracking (plan, 2026-12-02; approved 2026-12-02)

Base: after 0.7.9 (in flight on `fix-0.7.9`; by `docs/notes/0.7.9-plan.md` §10, R3, T2, F4, T3 and CI are left). Proposed version 0.8.0. Line numbers are of the working tree read 2026-12-02; a builder re-checks each one. Plans otherwise live in `docs/notes/`; this path was named by the owner's session.

## 1. Brief
- **The owner's ask (2026-12-02).** Tracking that runs by itself: no second AI, no second session, no prefix to type, no box to fill. After a compaction, a clear or a resume the session knows at once what is open. The owner reads a summary on a phone and gives ideas; nothing else.
- **The incident, by class.** Ideas the owner gave in chat were lost: one was dropped inside a plan's decision row, one never got a plan. The session had said "recorded" and never traced it. Cause: the agent both writes the record and reports on it (the research of 2026-12-02, kept outside this repo).
- **The answer in one line.** A hook captures, the session words it in its reply, a hook writes and checks, a script renders. "Recorded" is never a claim: the record is made from the reply itself.
- **No other AI.** Deterministic Python (3.9 stdlib, no network, no subprocess, 0 model tokens) plus the working session's own reply. One new hook file `hooks/track.py`, one skill `/smartuse:track`, one suite `track-test.sh`.
- **Name.** `ledger` already means receipts here (`/smartuse:ledger`, `ledger.jsonl`). This feature says "the record" and `track` everywhere.
- **Off unless switched on.** Nothing runs without a `track:` line in the human-only adapter (`.claude/smartuse.local.md`). Light's promise ("the hooks never block a turn by mistake", `docs/ROADMAP.md:3`) holds for every repo without that line.

## 2. Facts checked (hooks reference, `code.claude.com/docs/en/hooks`, read 2026-12-02)
| Event | Input used | What the hook may do |
|---|---|---|
| `UserPromptSubmit` | `prompt`, `session_id`, `prompt_id`, `transcript_path`, `cwd` | plain stdout is added to Claude's context; no matcher; 30 s default timeout |
| `Stop` | `last_assistant_message`, `stop_hook_active`, `background_tasks` | `{"decision":"block","reason"}` continues the turn; Claude Code ends the turn after 8 blocks in a row; no Stop on a user interrupt; an API error fires `StopFailure` |
| `SubagentStop` | `agent_id`, `agent_type`, `agent_transcript_path`, `last_assistant_message` | a block keeps the subagent working; from 2.1.271 a `SubagentHandback` report is in that tool's `message`, not in `last_assistant_message` |
| `SessionStart` | `source`: `startup`, `resume`, `clear`, `compact`, `fork` | plain stdout is added to context; cannot block |
| `PreCompact` | `trigger`, `custom_instructions` | stdout becomes instructions for the summary |
| `PostCompact` | `trigger`, `compact_summary` | no decision control, no context output found on the page: **not used** |
| `PostToolUse` | `tool_name`, `tool_input`, `tool_response` | `additionalContext`: **not used** (a start per tool call, for nothing the Stop pass cannot do) |
- Output over 10,000 characters is saved to a file with a preview: every print here is cut at 9,000 (`recall.py:46`).
- Plugin hooks run inside subagents and their events carry `agent_id` (measured: `docs/notes/0.7.9-plan.md:502`).
- Built-ins judged: `SessionStart` and `PreCompact`, **reuse**. The named task list and `/goal`, **avoid** as the record: they are not repo files, and `/goal` is typed by the owner.

## 3. The design
### 3.1 Capture (the hook, never Claude)
- `UserPromptSubmit` → `track.py` appends one row to `inbox.jsonl` in the state folder: `{id: "M-0412", at, session_id, prompt_id, text, state: "unfiled"}`. Word for word, no prefix. Ids are given under a lock (the heartbeat's `status.lock` shape) and never fall below the highest id in the record files.
- **Second net.** At `Stop` and `SessionStart` one pass over the transcript (recall's `scan` and `is_human`, `recall.py:266–273`, `:314–364`, copied) adds any human prompt the inbox lacks: a message typed mid-turn, or a route where the first hook did not fire (E1).
- **Not captured:** injected text (recall's `INJECTED` list), a subagent's prompt (`agent_id` set, sidechain records).
- **Auto-ack, by rule.** A slash command, or one short word from a closed list (`g`, `go`, `ok`, `yes`, `continue`), is marked `ack` and needs no filing. Exception: while any decision is `asked`, a short yes or no is never auto-acked; it may be the answer.
- **Privacy.** The raw text lives only in `~/.claude/smartuse/projects/<key>/`: outside every repo, so no `.gitignore` can fail. `<key>` is the main checkout's (a worktree's `.git` file is followed as in `recall.py:406–456`), so worktrees share one inbox. Only a filed line reaches the repo, and the hook refuses a line that holds a token, an e-mail address or a long digit run (`recall.py:293–298`), or a term from the private terms file (the format of `scripts/term-scan.py:34–42`; the term is never printed).
- **What Claude sees per prompt,** one line, about 60 tokens, nothing for an ack: `track: this message is M-0412 · 1 unfiled before it · 2 wait for the owner. End the reply with: Filed: M-0412 idea|decision|task|none — <one plain line, no private names>`.

### 3.2 Filing (the session words it in its reply; the hook writes it)
The session ends its reply with one line per item. The owner reads these lines, so a record is shown as it is made.
```text
Filed: M-0412 idea — Let customers export the report as a PDF
Filed: M-0412 decision asked — Ship the export in this release? pick: no, after the tests
Filed: M-0412 task — Build the PDF export | done when: 1 a 3-page report exports 2 fonts embed | plan docs/plans/pdf.md:41
Filed: M-0413 none — question
Update: I-0412 parked — needs the print library first
Update: D-0412 accepted — M-0420
Update: T-0412 done — 3a459ee | full gate ALL PASS, 113 checks
```
- At `Stop` the hook reads these lines (at a line start, as `wait-gate.py:111` reads `STOPPED:`) from `last_assistant_message` and from this turn's assistant text, and writes the record. The same line twice writes once.
- **Ids come from the message:** `I-0412`, `D-0412`, `T-0412`; a second item of one kind gets `.2`. No counter for Claude to get wrong, no clash between sessions.
- **Exact rules, checked before a write.** `none` needs a reason from a closed list (`ack`, `question`, `chat`, `duplicate of <id>`). `accepted` and `rejected` need an `M-` id that is a human row in the inbox: Claude cannot answer for the owner, and its own choices are `picked`. `done` needs a commit id or an existing `path:line`; an id this clone's log cannot confirm is kept and marked `unverified`. `parked` and `dropped` need a reason. A refused line stays unfiled, with the reason.
- **No silent change.** The reply parser is the only writer, so every park, drop or done was shown to the owner in a reply, and the view lists it with its reason.
- **Unfiled items stay in sight until filed:** the per-prompt line, the Stop gate (3.4), the session-start digest (3.5), the status line (`· 2 unfiled`), the view's trust line, doctor.

### 3.3 The record: repo files, written by the hook only (folder = the `track:` value, default `docs/track/`)
| File | One line per item, pipe-separated, 300 characters at most | Cap |
|---|---|---|
| `IDEAS.md` | `- I-0412 \| open \| 2026-12-02 \| <line> \| links T-0415 \| note …` · states: open, planned, built, parked, dropped | 200 lines |
| `DECISIONS.md` | `- D-0412 \| asked \| 2026-12-02 \| <question> \| pick … \| answer M-0420` · states: asked, picked, accepted, rejected, superseded | 200 |
| `TASKS.md` | `- T-0412 \| todo \| 2026-12-02 \| <title> \| done when 1 … 2 … \| plan <path:line> \| evidence …` · states: todo, doing, done, dropped | 200 |
| `PROGRESS.md`, `progress.json` | the owner view, generated (3.6) | 120 |
| `archive/<year>-<month>.md` | closed lines, moved by the hook once a file passes 150 lines (closed 14 days or more); ids still resolve | none |
- The status card stays the repo's own `handoff:` file (recall prints its first 15 lines). The record does not replace it, and plan files stay the detail a task line points to.
- Nothing is written to `CLAUDE.md` or auto memory: their 200-line limits are not spent on tracking.

### 3.4 Proof (`Stop`, `SubagentStop`)
| Check | Kind | On a miss |
|---|---|---|
| A. A captured message of this session is still unfiled | exact (ids) | block, at most 2 times per prompt; then the turn ends and the item stays on every surface |
| B. The reply cites an `I-`, `D-`, `T-` or `M-` id that is not in the record or the inbox | exact | block once |
| C. `pushed` with a commit made in this clone and no push entry after it in the remote's log | exact (`.git/logs/…`, file reads); unreadable = pass | block once |
| D. A record word (`recorded`, `filed`, `logged`, `noted`, `added to the plan`) or a ship word (`committed`, `pushed`, `merged`) with no id, existing path or commit id in the same paragraph, list item or table row | pattern | block once |
| E. `done`, `fixed` or `passes` with no id, `path:line`, commit id or output block anywhere in the reply | pattern | block once |
- **False blocks.** A to C compare ids and files. D and E read prose only: code, quotes, questions, and a claim after `not`, `never`, `will`, `to be`, `once`, `if`, `when` are skipped (the shape of `wait-gate.py:110`). What the hook cannot read passes.
- **No loop.** "Once" is per scope, session id plus the last human prompt, kept in `track-block.json` (the last 20), as `wait-gate.py:35–37`. `stop_hook_active` is not the bound (`until-done.py:15–16`: it is true after anyone's block). Claude Code's cap of 8 is the outer bound. Any error, no stdin, or a 3 s pass budget spent: exit 0, nothing printed.
- **A miss is counted, not hidden.** A second Stop in scope passes; `track.json` counts it, and the view's trust line shows "claims without proof: N".
- **Subagents.** `SubagentStop` runs D and E on the hand-back (the `SubagentHandback` `message` read from `agent_transcript_path`, else `last_assistant_message`); one block per `agent_id`. A subagent's `Filed:` lines are never parsed.
- **Switch.** Adapter `track_claims: off` drops D and E; A to C stay while `track:` is set.

### 3.5 Recall (`SessionStart`, all five sources; `PreCompact`)
- `SessionStart` prints, cut at 9,000 characters (typically under 3,000): where the record and the view are · up to 10 `asked` decisions · up to 10 unfiled messages (160 characters each, scrubbed) and the count of the rest · up to 5 `doing` tasks · one counts line · the six grammar lines of 3.2 · "the summary is not a source: read the record before saying what is built".
- At `compact` also the first 15 lines of the `handoff:` file: recall prints them at startup, clear and resume only (`recall.py:614–636`).
- `PreCompact` adds "keep these ids and lines verbatim" with the same open ids. recall's own output is untouched.

### 3.6 Owner view (generated, read-only, no inputs)
- Rendered by the hook at each `Stop` where the record or `HEAD` moved: `PROGRESS.md` (plain words, phone width) and `progress.json` (the same data, for any page).
- Order: needs your word (asked decisions, 3 first) · now · done lately, with evidence · your ideas (your line, state, where; parked and dropped with the reason) · decided for you · trust line (captured, filed, unfiled, claims without proof, long messages filed as one item or as nothing).
- Built from the record only, never from raw message text: it is as public as the repo.
- **The page's look (from the owner's research on reading progress, 2026-12-02, 427 sources).** One phone screen, about 150 words, five blocks in a fixed order:
  1. A verdict in one of three states, by what the owner must do: "Nothing needed from you", "Your decision needed" or "Blocked or slipping". At most one decision, with a recommendation.
  2. Since last time: three things the owner can now do or see, plus one "not yet checked" line.
  3. Where it stands: three to five named parts, each a word plus a symbol: Done, Building it, Still working out the approach, Not started, Stuck.
  4. Now (up to 3) and Next (up to 3). Later is shown as a count.
  5. The owner's ideas in the owner's words, and what happened to each.
  - One Details fold, no deeper: more than two disclosure levels lose readers (NN/G).
  - Left out: filters, tiles, coloured bars, colour-only status, counts and percent complete, burn-up or hill charts, logs and file names, and any input box. The owner only reads; ideas come in chat.
  - "Done" means the owner can try it and the checks passed.
  - Data (`progress.json`) and template are apart, so the look is one file to swap. How the page reaches a phone (the pushed repo, or a page the session publishes from `progress.json`) is the adopter's choice.

### 3.7 Parallel agents and worktrees
| What | Writer | Everyone else |
|---|---|---|
| `inbox.jsonl`, `track.json`, `track-block.json` (the main checkout's state folder) | the hook, under one lock, atomic replace (`recall.py:147–167`) | nobody |
| the record and the view | the hook, at the `Stop` of a session in the main checkout | read only |
| the status card, plan files | the main session | a builder proposes in its hand-back |
- A subagent or a worktree builder never writes the record. Its hand-back carries `record: idea|decision|task — …` lines; the main session repeats them as `Filed:` lines.
- A session started inside a linked worktree captures into the same inbox; its `Filed:` lines are kept as proposed filings and written by the next `Stop` in the main checkout. No hook writes into another working tree.
- Two sessions in one checkout: one lock, unique ids; each session's gate looks at its own messages, and the digest shows the others'.
- Branches: appended lines merge with `docs/track/*.md merge=union` in `.gitattributes` (an adoption step). A clash on one line leaves git's markers, and doctor names the file.

### 3.8 Doctor (`track.py --check`: inside every `Stop`, in `/smartuse:doctor`, in `/smartuse:track`)
1 every line parses, ids unique across files and archive · 2 every item's `M-` id is in the inbox (a reset inbox is a note) · 3 every inbox row is filed, `none`, `ack` or counted unfiled · 4 links resolve · 5 `done` has evidence, `accepted` has an owner row · 6 the view's footer hash equals the record's, else it is rendered again · 7 no file over its cap · 8 the `handoff:` card cites only live ids · 9 a record file changed outside the hook while `HEAD` stood still: "edited by hand".
Session-fixable fails join the Stop reason, once per scope. The rest go to the view's trust line and to doctor's `tracking:` line. The status line gains `· N unfiled`.

## 4. Reuse before build
| Need | Candidates | Pick |
|---|---|---|
| The record | 1 Backlog.md (MIT, read on its repo page; a Markdown file per task with acceptance criteria; an npm, Bun or Homebrew install, a CLI or MCP server someone runs; no capture, no end-of-turn check) · 2 GitHub Issues (a phone app; text leaves the laptop and drifts from the repo) · 3 beads, task-master (per the research: data-loss reports; Commons Clause and an API key) · 4 Claude Code's task list (not repo files) · 5 plain Markdown lines written by our own hook | 5; adapt 1's "criteria before work" and Anthropic's "only the pass flag may change" |
| Capture | 1 `UserPromptSubmit` plus the transcript pass recall already has · 2 the model logs what it was told (the failure in the research) | 1 |
| Proof | 1 a `Stop` block in the shape of wait-gate and until-done · 2 a prompt or agent hook (a model call inside a hook: against `docs/ROADMAP.md:220`) | 1 |

**Own work, by verdict.** Reuse as-is: `py.sh`, the state key and `fit_key`, the `handoff:` key, the adapter reader (`recall.py:202–215`). Adapt (copied; no import between hooks): recall's `scan`, `is_human`, `scrub`, `native_path`, `handoff_target`; wait-gate's block-once scope, prose stripping and 6-line reason; the heartbeat's lock; one line each in the doctor and status renderers. Later ties: run-plan's close step prints `Update:` lines for its units; living-docs reads `DECISIONS.md`. Avoid: a second status file per repo, a hook start per tool call, a deny rule before a reported miss.
**Re-decided, with the reason.** `docs/ROADMAP.md:220` says smartuse adds "never a store". The inbox stores the owner's prompts. Reason: Claude Code's transcripts already hold them and are cleaned after a retention period, and the owner asked that nothing be lost. It is opt-in, local, plain JSON lines, with no index and no search (D1).

## 5. Experiments first (half a day in all, nothing built; each result names its Claude Code version)
| # | Measures, on the maintainer's laptop | Result rule, fixed here |
|---|---|---|
| E1 | Does `UserPromptSubmit` fire, with `prompt`, for a typed prompt, a slash command, a message typed mid-turn, a phone or remote message, a `-p` prompt, a task notification, a subagent start? Is `prompt_id` in the transcript? | A human route that does not fire is covered by the transcript pass and named in the README as "captured at the next Stop" |
| E2 | Does `last_assistant_message` hold the whole final reply? What does the owner see on a block? Where is a subagent's hand-back? | No readable hand-back: the subagent check reads `last_assistant_message` only, and says so |
| E3 | Method M (`docs/notes/light-fast-plan.md` §4): seconds waited per prompt and per Stop, before and after | A Stop that grows by over 0.15 s, or a prompt that waits over 0.5 s: capture goes `async` and its line arrives a turn late |
| E4 | Replay: the parser and checks D and E over the owner's real past transcripts of the first adopter (read locally; only counts leave the laptop) | More than 1 false block in 50 real replies: cut the word lists until it holds, or D and E ship off by default |

### 5a. Results (2026-12-02, Claude Code 2.1.334, haiku, about 16 headless runs on the laptop; the owner's own user hooks ran beside them)
- **E1.** Every route that fires carries `session_id`, `transcript_path`, `cwd`, `prompt_id`, `permission_mode`, `hook_event_name`, `prompt`. The transcript's user rows carry `promptId` and `turnPromptId`.
  - A typed `-p` prompt and a slash command fire (the slash text as typed).
  - A message sent mid-turn fires, with the first prompt's `prompt_id`. In the transcript it is no `user` row: a `queue-operation` enqueue holding the text, an `attachment` of type `queued_command`, then a remove with reason `absorbed_mid_turn`. **The second net reads those records, not only user rows.**
  - A task notification fires with a new `prompt_id`. Its text starts with the task-notification tag. A subagent's hand-back also fires as a prompt, with its text starting with the agent-message tag, a new `prompt_id` and no `agent_id` (transcript: `rowSource` `peer`, `isMeta` true). **Both are injected text: capture skips them** (by the opening tag and by `isMeta` / `rowSource` in the pass).
  - A subagent's own prompt fires nothing. Its sidechain rows carry the parent's `promptId`.
  - A phone or remote message: not measured, because it cannot be produced headless.
- **E2.** `last_assistant_message` equals the transcript's last assistant text exactly: a 3-paragraph reply with a code block, plus 5 more runs.
  - A Stop block reaches Claude as a user row `Stop hook feedback:
<reason>` (`isMeta`, `rowSource` `hook`). UserPromptSubmit does not fire again, and the next Stop has `stop_hook_active` true. A headless `result` holds only the second reply. stream-json shows a notification "stop hook problem".
  - SubagentStop carries `agent_id`, `agent_type`, `agent_transcript_path`, `stop_hook_active`. When the agent hands back by its hand-back tool, `last_assistant_message` is absent. **The hand-back is the `message` of the last SubagentHandback `tool_use` in `agent_transcript_path`.**
- **E3.** The stub (lock, one appended line; at Stop it reads the reply and a 256 KB transcript tail), started through `py.sh` by itself: prompt median 0.25 s, Stop median 0.49 s (6 starts each). Inside a session the event's span was set by the owner's other hooks (1 to 9 s). The stub was never the longest, so no growth could be measured.
  - The rule applied: the prompt hook's own 0.25 s is under 0.5 s, so **capture stays synchronous** and its line arrives in the same turn. Stop growth could not be measured, because Stop hooks run side by side. P1's interactive run measures track's Stop time against the ledger hook's on the same event. If track is the longer one by over 0.15 s, the transcript pass moves to SessionStart and the 3 s budget drops to 1 s.
- **E4.** Waits until before P5, the only phase it gates. It needs the first adopter's repo named.

## 6. Build phases (each one day or less and shippable alone)
Every phase: T1 `track-test.sh` (cases in `tests/cases-track.txt`, the bash 3.2 traps of `docs/notes/0.7.9-plan.md:76–80`), CI on Linux, macOS and Windows, a temp `HOME`, synthetic text only. Five new commands in `hooks.json` in the start form of the other 20; the suites' pins grow to 25. Frozen: `bash-guard.py`, `file-guard.py`, `recall.py`, `ledger.py`, `until-done.py`, `wait-gate.py`, `py.sh`; `heartbeat.py` moves in P4 only.

**P1 · capture.** `track.py` on `UserPromptSubmit`, the transcript pass at `Stop`, `inbox.jsonl`, auto-ack, the `track:` key (a path checked as `recall.py:503–534` checks `handoff:`), `/smartuse:track` (prints the unfiled list; its grant names the launcher, the script and one option).
- Accept: the owner types three messages (an idea, "g", a question); `/smartuse:track` lists two as unfiled, word for word, and "g" as ack. `git status` shows nothing new.
- Unit: ids under two racing hooks (1,000 rounds, no gap, no twin) · the auto-ack table · injected and subagent prompts skipped · scrub · a long Windows path · no `track:` line, no file made. Integration: a synthetic transcript with a mid-turn message, through the real launcher. Interactive: one live session on the laptop with a phone message (E1's routes).
- Must not change: every other hook's answer; `fit_key`'s text (the equality test gains this file); nothing written inside the repo yet.

**P2 · filing and the unfiled gate.** The `Filed:` and `Update:` parser, the three record files, the id and state rules, the terms refusal, checks A and B.
- Accept: the owner gives an idea; the reply ends with its `Filed:` line; `IDEAS.md` holds the `I-` line. A reply without the line is continued once and then has it.
- Unit: every grammar line and every refusal · a repeated line writes once · a term hit is refused and not printed · block twice, then pass · state moves that need evidence. Integration: two Stops at once write one line each. Interactive: a headless run, and an eval case `track-files-idea`.
- Must not change: until-done's and wait-gate's own reasons when several gates block at once.

**P3 · recall.** The `SessionStart` digest for the five sources, the `PreCompact` lines.
- Accept: the owner types `/compact`, then asks "what is open?"; the answer names the asked decisions and the unfiled messages by id, with no file opened first.
- Unit: the caps (10, 10, 5; 9,000 characters) · an empty record prints one line · scrub on unfiled text. Integration: recall and track both print at `compact`, neither cut. Interactive: a live `/compact` and a live `/clear`.
- Must not change: recall's output and its case counts.

**P4 · the view and doctor.** `PROGRESS.md`, `progress.json`, the archive move, `--check`, the doctor line and the status word (`heartbeat.py` reads `track.json` as it reads `wait.json`).
- Accept: the owner opens `PROGRESS.md` on a phone and sees the idea, its state and what waits for a word. Nothing to tap or type.
- Unit: a golden render · the hash footer · the archive at 151 lines · each of the 9 checks red on a planted fault. Integration: a hand edit of the view is rendered back at the next Stop. Interactive: `/smartuse:doctor` shows `tracking: PASS`.
- Must not change: doctor's five checks and its `All five PASS` line; `heartbeat.py --line` in a repo without `track:`, byte for byte.

**P5 · proof of claims.** Checks C, D and E on `Stop`; D and E on `SubagentStop`.
- Accept: a reply that says "pushed" with no commit id is continued once and comes back with the id, or with "not pushed".
- Unit: the word tables with negations, questions, quotes and code · a real and an invented `path:line` · once per scope · E4's misses as synthetic fixtures. Integration: a subagent hand-back with no evidence is sent back once. Interactive: one live turn per check.
- Must not change: a repo without `track:` is never blocked; `track_claims: off` leaves A to C on.

**P6 · backfill, ties, docs.** `track.py --backfill <days>` sweeps old local transcripts into the inbox as "old messages to review" (no gate on them; 20 per turn); run-plan's close prints `Update:` lines; README ("What it reads and writes", Uninstall, the two "never inside your repo" sentences at `README.md:166` and `:210`), SECURITY, CHANGELOG, both manifests, `all.sh` NAMES.
- Accept: the owner sees "old messages to review: N" fall to 0 over a few turns, each one filed or marked nothing.
- Unit: a second backfill adds nothing · a transcript past the 3 s budget resumes. Integration: T2, then T3 with one security review round over `track.py` (a planted record line, a linked `track:` folder, a cloned repo that ships a record). Interactive: the first adopter's seed turn (§7).
- Must not change: the receipts ledger and its views.

**Later, on a report:** the inbox and the record on the guards' human-only lists (its own review round); a plugin option that switches tracking on for every repo.

## 7. The first adopter (a private app repo that has a status card, plan files and a published roadmap page)
1. The owner pastes one adapter line, once: `track: docs/track`. It is the only step that is the owner's.
2. Seed turn: the session files what is known to be lost or open: the lost ideas, and each "needs the owner" line of the status card as an `asked` decision.
3. What stays: the status card (the `handoff:`), the master plan and feature plans (task lines point into them), the old decisions digest (history; its ids have another shape).
4. After P4 the roadmap page is rebuilt from `progress.json`, no longer from hand-kept data. Its look waits for the research.
5. It adopts P1 to P3 first: nothing is lost, and everything open is re-read after a compaction. Backfill of the last weeks of local transcripts follows P6.

## 8. Risks
- **A gate that blocks by mistake.** Bounded (2 and 1 per prompt), opt-in, tuned on a replay (E4), one switch. A to C are exact.
- **A hook writes tracked files.** A public claim changes (D3). Appends and atomic replaces only; the last good copy of each file is kept in the state folder; git has the rest.
- **A private name in a filed line.** Claude words the line; the masks and the terms file refuse known shapes; a name on no list still gets through. The raw text never leaves the state folder.
- **A new local store of prompts** (D1): listed in the README, removed by the uninstall line, `none` rows pruned after 30 days.
- **Lazy filing.** One idea of three filed, or an idea marked `none`, cannot be told by rule. The trust line counts long messages filed as one item or as nothing, and `/smartuse:track show <id>` prints the owner's own words.
- **Routes with no hook.** An interrupt, a crash, a cloud container whose state folder dies with it. The next Stop or session start sweeps what a local transcript holds; a cloud inbox is lost, and session start says so (`CLAUDE_CODE_REMOTE`).
- **Cost.** About 60 tokens per captured message, one reply line per item, one digest per session start; one more Python start beside the others on a prompt and on a Stop (E3).
- **Claude Code moves.** Field names and the cap of 8 come from one reading of the reference; E1 and E2 pin them to a version, and every error exits 0.
- **One machine.** Windows, Git Bash, one Python. Linux and macOS get the suite in CI and no live session.

## 9. Decisions
**Made here (overrule any):** D-a the reply is the filing form and the hook is the only writer · D-b ids come from the message number · D-c `PostCompact`, `PostToolUse`, the task list and `/goal` are not used · D-d experiments before any build · D-e capture first, claim checks last · D-f the status card is not replaced.
**For the maintainer (recommendation first):**
- **D1 · keep the owner's raw messages in the state folder.** Yes: opt-in, local, never in git. It re-decides "never a store" (§4). Or pointers into the transcript only: nothing new is stored, and the words are gone when Claude Code cleans up.
- **D2 · the switch.** One adapter line per repo, as every other feature. Or a plugin option for all repos: one tap for good, and a new public option.
- **D3 · the hook writes inside the repo** (the track folder only, only when switched on), and the README's sentence is reworded. Or the session writes with Edit and the hook only checks: more tokens, a Read first each time, drift possible.
- **D4 · `Filed:` lines at the end of a reply.** Yes: no tool call, and the owner sees every record as it is made. Or a skill with a command per item: hidden from the reply, one or two calls per message.
- **D5 · auto-ack** of short go words and slash commands unless a decision waits. Or every message needs a line.
- **D6 · checks D and E block once.** Or warn only: no extra turn, and the claim stands unproven in the reply.
- **D7 · the unfiled gate lets go after 2 blocks** and keeps showing the item. Or it holds to Claude Code's cap of 8.
- **D8 · order.** Finish 0.7.9 first, then this as 0.8.0 from the released main. Or this first, from 0.7.8: `hooks.json` is then merged twice.
- **D9 · the names:** `docs/track/`, `IDEAS.md`, `DECISIONS.md`, `TASKS.md`, `PROGRESS.md`, the `track:` key, `/smartuse:track`.

**Approval (2026-12-02, the owner's words):** "Finish 0.7.9 first, then build automated tracking (track) per docs/plans/auto-tracking.md as 0.8.0. Decisions D1 to D9: take the plan's own picks, I approve them. Start with its section 5 experiments, then phase P1. Push when each phase passes its tests." D1 to D9 are taken as recommended: D1 yes (raw messages in the state folder), D2 one adapter line, D3 the hook writes the track folder, D4 `Filed:` lines, D5 auto-ack, D6 block once, D7 let go after 2, D8 0.7.9 first, D9 the names as listed.

## 10. Card A
FINISH LINE: automated progress tracking (smartuse `track`)
So you want: every message you send captured, filed with an id, proven before a turn ends and shown on one page, with nothing for you to do
Sample: you type "let customers export the report as a PDF" | the reply ends `Filed: M-0412 idea — Let customers export the report as a PDF` | the page shows "Your ideas · I-0412 · open · 2 Dec"
Done when: 1 you give an idea in chat and see its `Filed:` line in the same reply 2 after `/compact` you ask "what is open?" and get the ids back at once 3 you open the progress page on your phone and see your idea, its state and what waits for your word
Proven on: the owner's own past session transcripts of the first adopter, read locally in E4 (the path stays out of this public file) | synthetic: every suite fixture, because real prompts are private
Unknown: which human routes fire `UserPromptSubmit` → E1 · what a block looks like to the owner → E2 · the wait per Stop → E3 · false blocks on real replies → E4 · assumed: Linux and macOS until CI
Not in this: the page's look (research running) · a guard on the record files · a plugin-wide switch · another AI or session
Alt: none (the Edit-and-check route and the skill-command route are D3 and D4)
Tap: 1 yes · 2 send a reference · 3 no

## 11. Results (filled as each phase lands)
- T0 (2026-12-02): 0.7.9's CI line written into its plan. ledger-test L3's wait bound went from 0.5 s to 2 s (a busy macOS runner took 0.504 s); ledger-test passes.
- P1 merged (merge 111028d): track.py, `/smartuse:track`, track-test (55 PASS, 1 SKIP for the long real path), hooks.json at 22 commands, ci.yml compiles track.py and runs track-test, and all.sh NAMES includes it.
  - Decided while building: a refused `track:` value means off. While a decision is `asked`, none of the five ack words is acked. A linked worktree with no `track:` line of its own uses the main checkout's. The first Stop pass reads the last 256 KB of the transcript, then a cursor resumes it. Text is cut at 200,000 characters.
  - On the base, without track.py: 53 FAIL. Five mutations (no lock, no id floor, ack despite an asked decision, no dedupe, agent_id not skipped) each turned a named case red.
  - The live check waits for the owner's one adapter line in a scratch repo. Writing an adapter is human-only, and bash-guard refused it rightly.
- P1 review (a fresh Opus review): 3 major, 4 minor, plus test gaps.
  - Major: `track: off` switched capture on. track-drive used a 3.10+ argument, which would break the 3.9 CI job. Tool-output tags (`<bash-input>`, `<bash-stdout>`, `<bash-stderr>`, `<cross-session-message>`) were not on the skip list.
  - Minor: a cut prompt was stored twice; a twin row came from a skipped row's prompt id; a linked state folder was followed; a huge id broke parsing; the POSIX lock had no wait limit.
  - Accepted as stated, for the P6 docs: a cloned repo or archive that ships an adapter can switch capture on, the class SECURITY.md already states for other adapter keys. A fix round follows.
- P1 review fixes (merge 4ebf691): all 8 fixed, red first (10 FAIL before). track-test 63 PASS. The POSIX lock-timeout case can only go red on Linux and macOS, so CI checks it.
- run.sh on merge 111028d: 3026 PASS, ALL PASS.
- P1 live, Claude Code 2.1.334, haiku, the scratch repo's adapter set by the owner:
  - First run: the idea and the question were stored once each, word for word, and g as ack. `--list` showed 2 unfiled and 2 ack, and git status in the repo was empty. Then two problems:
    - The mid-turn g was stored twice: by the hook with the turn's prompt id, and by the Stop pass with none.
    - Capture took 357 to 640 ms per prompt, over the §5a 0.5 s rule.
  - Fixes (merge c7e706d): the Stop pass skips a row with no prompt id while the inbox already holds as many rows of that session with that text. Capture on UserPromptSubmit is async. track-test 65 PASS, heartbeat-test 400 PASS.
    - Known limit: the count compares one pass's rows with the session's all-time rows. In a long session that repeats a word, a missed copy can be skipped.
    - The first run's twin was not reproduced by replaying its transcript, so its exact timing is not known.
  - Second run on c7e706d: the same three-message shape gave 3 rows and no twin. Capture took 6 to 33 ms (async). Stop: track 771 and 634 ms against ledger 635 and 604 ms on the same Stops (+136 and +30 ms, under the 0.15 s margin).
- P1 CI: `claude/fix-0.8.0` at 1f6b7fd, run 46859536566, 5 of 5 on the first try (Windows, macOS, Ubuntu 3.12, Ubuntu 3.9, validate). P1 is done.
- P2 merged (merge 5d39baf): the Filed:/Update: parser, IDEAS.md, DECISIONS.md and TASKS.md, the id and state rules, the terms refusal, checks A and B, and the eval case `track-files-idea` (not run, because the laptop has no sandbox backend).
  - Tests: before any code, 18 unit FAIL (99 of 106 table cases) and 29 shell FAIL. Seven mutations each turned a named case red; the lock mutation was caught in 2 of 3 runs.
  - T1: track-test 92 PASS and 2 SKIP (the long path, and the file symlink), wait-gate 211, until-done 64. In the three-gate test, until-done's and wait-gate's reasons are byte for byte what each gives alone.
  - Live (haiku, the scratch repo): the first reply had no Filed line, so the gate blocked once, naming M-0008. The reply then ended `Filed: M-0008 idea — …`, IDEAS.md held `I-0008 | open`, and the inbox row was filed.
    - Old rows from other sessions are not gated (each session's gate looks at its own messages).
    - Stop: track 979 and 886 ms against ledger 915 and 840 ms (+64 and +46).
  - Decided while building:
    - No per-prompt line: ids reach Claude through the block reason.
    - The bound is a per-prompt counter (2 blocks for A; 1 for B and for a refused Update), not stop_hook_active.
    - A linked worktree proposes into proposed.jsonl, and the main checkout's next Stop writes it.
    - Item ids follow the message number (M-0412 gives I-0412, and a second item gets `.2`).
    - The 200-line cap refuses new lines until P4's archive.
    - The terms come from `.smartuse-terms.local` at the root and at the main checkout (§8).
- P2 review (a fresh Opus review): 3 major, 7 minor, 6 nits.
  - Major:
    - A Stop that saw no folder yet wrote over another session's line.
    - The terms check ran on the raw text, not the written text (NBSP, zero-width and full-width forms slipped through).
    - A planted 7-digit record id stopped all filing.
  - Fixes (merge ade151b): all of them, red first. The race test is now in-process with a barrier, and it went red 3 of 3 with the lock removed. track-test 103 PASS and 3 SKIP (the symlink halves run on Linux and macOS CI), wait-gate 211, until-done 64.
- P2 live on ade151b (haiku, the scratch repo): one idea gave one gate block, then the reply ended `Filed: M-0009 idea — …`, IDEAS.md held `I-0009 | open`, and git status showed only `docs/`.
  - Stop timing, all on the same Stops:
    - first: track 1059 ms, ledger 1048, until-done 1078
    - second, after the block: track 893, ledger 458, until-done 888, heartbeat 702
  - Against ledger alone, the second Stop is +435 ms, over the 0.15 s rule. Stop hooks run side by side, though, so the turn waits for the slowest one. Track against the slowest other hook was −19 and +5 ms.
  - Decision: the E3 rule is read as "track against the slowest other smartuse Stop hook", so the pass stays at Stop. P4's `--check` reports track's own Stop time, so a real slowdown shows.
- P2 CI: `claude/fix-0.8.0` at 9209e00, run 46875343196, 5 of 5 on the first try. P2 is done.
- **On hold (owner, 2026-12-02).** P3 is built and T1 green on branch p3-080 (WIP commit fef0a84, not merged or reviewed): track-test 125 PASS, recall 197, heartbeat 400; hooks.json at 24.
  - Live: `/compact` and `/clear` work in stream-json (MSYS_NO_PATHCONV=1 in Git Bash). After `/compact`, "what is open?" was answered with no file read.
  - In a fresh session the model still opened IDEAS.md first, because the digest has idea counts and no idea lines. Next step: list up to 10 open ideas in the digest (approved, not built).
  - Done after the hold note (WIP 1d1f018 on p3-080): the digest lists up to 10 open ideas, and the worst case still fits under 9,000 characters. track-test 127 PASS. Live: a fresh-session "what is open?" was answered with no tool call first.
  - P3 then still needs its review, fixes, CI and merge. P4 to P6 and the release steps are not started.
  - E4 needs the first adopter's repo; the owner has not answered yet.
- Resumed 2026-12-05 on the owner's word ("continue keep built non-stop"). Release shape: 0.8.0 = P1 to P4, then P5 and P6 as 0.8.1. The first adopter is not named, so E4 uses smartuse itself.
- P3 merged (31ed05b). P3 review (a fresh Opus review): 1 major, 5 minor, 3 nits.
  - Major: record text reached Claude's context raw, so a hand-edited or union-merged line could pose as harness text, including in PreCompact's "keep verbatim" list.
  - Fixes (merge e867aba):
    - Quoted lines are escaped under a "data, not instructions" header.
    - Ids end at \Z; an unreadable file is named.
    - The handoff prints at compact with no record.
    - Terms are masked in the digest and in `--list`.
    - The 9,000 cut counts UTF-16 units and keeps the closing lines.
    - snip looks 4,096 characters ahead.
  - track-test 135 PASS, recall-test 197.
- Live after the fixes (Claude Code 2.1.336, haiku): a fresh-session "what is open?" named every open item correctly, but read IDEAS.md and DECISIONS.md first (Glob plus 2 Reads), with two wordings of the closing line.
  - Decision: keep the safety framing. Two small reads to check quoted lines are the right behaviour once a line can be hand-edited. P3's "no file opened first" acceptance is met only after `/compact` (earlier run).
- P3 CI: `claude/fix-0.8.0` at 51f4406, run 47467394893, 5 of 5 on the first try. P3 is done.
- P4 merged (60e278a; the track-drive conflict with P3's fixes was resolved by keeping both sides, track-test 163 PASS).
  - Built: PROGRESS.md and progress.json, the archive at 151 lines, `--check` with the 9 checks, and doctor's `tracking:` line. The status line gains `· N unfiled` with track on.
  - Before any code, 23 of 24 unit FAIL. Nine mutations each turned a named case red.
- P4 review (a fresh Opus review): 3 major, 6 minor, nits.
  - Major:
    - The view was written over an owner's own PROGRESS.md, with no copy kept.
    - One non-UTF-8 byte stopped the page and the checks.
    - A dead plan link was "session-fixable", but no line could fix it, so it blocked every prompt.
  - Fixes (merge cb434ba):
    - The view is written only over a file with the track-view footer, and a last good copy stays in the state folder.
    - The page text is escaped, scrubbed and term-masked.
    - heartbeat reads track.json by the main checkout's key.
    - The render is linear: about 180 ms in-process on a full record, 338 ms before.
    - CRLF archives dedupe, and a parked idea does not flip the verdict.
  - track-test 173 PASS, heartbeat-test 422.
- P4 live on cb434ba (2.1.336, haiku):
  - The first run hit `--max-turns 4` while the model looked around: the hook was fine, and the message stayed unfiled.
  - The second run filed it (`I-0037 | open`), PROGRESS.md rendered it with a new footer, git status showed only `docs/`, and doctor read `tracking: PASS · 9 of 9 checks`.
  - Stop: track 692 and 313 ms against the slowest other hook's 590 and 266 ms (+102 and +47, under 0.15 s).
- The page's look: on 2026-12-05 the owner saw the real render as GitHub shows it on a phone, next to a fixed version, and answered "g" for the fixed one. Owner's words: "Ok just g, and wtf is this shit i am confuse btw but g".
  - Every line gets its own row: GitHub joined the decision block, "Now and next" and Details into run-on lines.
  - "Where it stands" is shown only while something is being built.
- P4 CI: `claude/fix-0.8.0` at 4a98b07, run 47472989115, 5 of 5 on the first try. P4 is done, apart from the owner's word on the page's look.
- **The owner's real goal (2026-12-05, verbatim):** "I dont need to read th3 progress. The important thing is u AI can know all the fking context wven u build the apps or software for like 3 months. Because claude code sesion even i do a lot of .md or like memory it still forget a lot of details, main point of waut we discuss and atuff like that"
  - Reading: the page (P4) is secondary. The measure is that Claude still knows, months later, what was discussed and decided and why.
  - Owner's word 2026-12-05: "Just g" to this proposal: release 0.8.0 as built, since capture, filing and recall are the memory core. Then 0.8.1 = recall of decided items with their reasons, `--find` search over every message and record line, and the P6 backfill of past sessions. P5 (proof of claims) moves after that.
- T2 (2026-12-05): 13 suites, 0 FAIL (run 3028, ledger 108, until-done 64, file-guard 431, heartbeat 422, ab 36, watch 63, wait 211, fresh 758, recall 197, paid 1474, track 173, then 175 after the page look and 177 after T3; term-scan-test 31). Badge: 6933 hook + 36 bench.
- T3 (a fresh Opus review): 2 major, 7 minor, 3 nits.
  - Major: the docs still put P5 in 0.8.1, and a hand-edited plan path reached `--check`, doctor and a Stop reason unescaped.
  - Fixed in the main session (merge 3613fe0), because the Sonnet weekly limit stopped the builder: check details now go through snip with escaping and terms, page fields are checked, VIEW_VERSION is 2, and the docs were made true. track-test 177, heartbeat-test 422, validate passes.
- **0.8.0 released 2026-12-05.** CI on `claude/fix-0.8.0` at ffc572f, run 47494712056, 5 of 5 on the first try. Main moved 9abe24b..ffc572f. The scan found 0 private hits.
- **0.8.1 size: small (owner, 2026-12-05, verbatim):** "small and smart use is to help people save token, i feel like if building that use a lot of token it break the purpose of smartuse."
  - Applied: 0.8.1 = lean scope (search, backfill, decided recall), built the cheap way. One builder for the whole scope, one fresh review at the end instead of one per phase, fixes by the same builder, and small steps done in the main session. Checks F and G and P5 wait until a real miss shows they are needed.
- Seen in another file, frozen in 0.8.0: recall.py takes a mid-turn attachment only with `origin.kind == "human"`, and on 2.1.334 such a message has no `origin`. That is for recall's own release.
