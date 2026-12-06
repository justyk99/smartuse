# smartuse `track` 0.8.1 "memory": Claude keeps the context for months (plan, 2026-12-05; approved SMALL 2026-12-06)

Base: 0.8.0 as built on `fix-0.8.0` (P1 to P4 of `docs/plans/auto-tracking.md`, CI green at 4a98b07; release steps open). Line numbers are of the working tree read 2026-12-05; a builder re-checks each one. Results go in §11.

**Owner's pick (2026-12-05, verbatim):** "small and smart use is to help people save token, i feel like if building that use a lot of token it break the purpose of smartuse."
- Built now: P1 (`--find`/`--show`), P2 (`--backfill`), P3 (decided recall). Not now: P4 (checks F and G) and P5 (hub sessions); both wait until a real miss shows they are needed.
- Hub sessions are covered without code: the owner put a `track:` line in the hub folder's own adapter (2026-12-06), and `--check` there passes 9 of 9.
- Cheap build: one builder for P1 to P3, one fresh review at the end, fixes by the same builder. Experiments only where a phase needs a fact.
- O1 (transcripts kept a year) is still open. O3 is not taken up.

## 1. Brief
- **The owner's goal (2026-12-05, verbatim).** "I dont need to read th3 progress. The important thing is u AI can know all the fking context wven u build the apps or software for like 3 months. Because claude code sesion even i do a lot of .md or like memory it still forget a lot of details, main point of waut we discuss and atuff like that"
- **The measure.** Not the page. Months into a build, a fresh session knows what was discussed, what was decided and why, and the owner explains nothing twice.
- **Approved scope (the owner's "Just g", 2026-12-05).** 0.8.0 ships as built. 0.8.1 = (1) recall of decided items with their reasons, (2) a search Claude runs itself before it says "we never discussed that", (3) a backfill of past sessions. P5 (proof of claims) moves after.
- **The honest limit.** Three months do not fit in a 9,000-character digest. The digest carries what is open and the newest decisions. The rest is one search away, and a Stop check makes sure the search runs before a "never discussed".
- **Same rules as 0.8.0.** Python 3.9 stdlib, no network, no subprocess, 0 model tokens, no new dependency. Raw text only under `~/.claude/`. Opt-in by the `track:` line. Windows, macOS, Linux. No new hook command: `hooks.json` stays at 24.

## 2. Facts checked (2026-12-05)
| Fact | Where |
|---|---|
| The inbox keeps every owner message word for word, with `session_id`, `prompt_id` and a state. No pruning was built | `track.py:603–682` (the row at `:656`); grep `prune`: none |
| A decision line holds the question, `pick …`, `answer M-…`, `note superseded by …`. There is no reason field | `track.py:1282–1289`, `:1375–1398` |
| An Update keeps the line's first date: the record has no "decided on" date | `track.py:1410` |
| The digest: lead (asked 10, open ideas 10, unfiled 10, doing 5), a reserved tail (counts, grammar, closing line), then the handoff at compact, which is cut first. The worst case is just under 9,000 | `track.py:2519–2523`, `:2692–2730`; auto-tracking.md §11 |
| The transcript pass knows E1's shapes: user rows, the mid-turn queue records, injected tags, `isMeta`, `rowSource`, sidechains | `track.py:98–103`, `:703–780` |
| The project is `CLAUDE_PROJECT_DIR`, else the event's `cwd`; its adapter must hold `track:` | `track.py:421–422`, `:2446–2449` |
| Claude Code deletes local transcripts after `cleanupPeriodDays`, 30 days by default. The maintainer's settings say 30 | code.claude.com/docs/en/data-usage, "Local caching" |
| Auto memory: Claude decides what to save; the first 200 lines or 25 KB of `MEMORY.md` load at start | code.claude.com/docs/en/memory |
| A transcript folder is keyed by the folder the session started in. Each record has `cwd`, `sessionId`, `entrypoint` (`cli` for an interactive session, `sdk-cli` or `sdk-py` for headless and SDK runs). A named session repeats a `customTitle` record | the maintainer's projects folder, field names only |
| **Where this repo's own history lives (counts only).** 0 of the 25 transcripts under the repo's folder and its worktree folders are interactive. The owner's work on it ran in 6 interactive sessions started in a hub folder above other repos, each titled with the repo's name | grep counts, 2026-12-05 |
| **So 0.8.0 captures nothing for an owner who works this way**, and a backfill by folder finds nothing: the hub folder has no `track:` line | the two rows above |

## 3. Reuse before build (search run 2026-12-05; licences read on the project pages)
| Candidate | Gives | Licence · upkeep | Fit with smartuse's rules | Verdict |
|---|---|---|---|---|
| 1 Claude Code built-ins: auto memory, `CLAUDE.md`, the transcripts, `cleanupPeriodDays` | free; transcripts hold both sides of every turn | Anthropic's · maintained | auto memory is model-chosen (the failure the owner reports) and capped at 200 lines; transcripts die at 30 days | **reuse** the transcripts as the backfill source and for `--show`; **reuse** `cleanupPeriodDays` (O1); **avoid** auto memory as the store (0.8.0 §3.3) |
| 2 claude-mem | hooks on 6 events; an observer model compresses tool activity into SQLite + Chroma; MCP search in 3 layers (index, timeline, full) | README at one commit says Apache-2.0, mirrors list AGPL-3.0 plus a PolyForm-NC folder · very active | needs Node 20, Bun, uv, a local worker with a web viewer, and model tokens for every observation | **avoid**; **adapt** its progressive disclosure: a short hit list, then one item in full |
| 3 Basic Memory | MCP server, Markdown notes, knowledge graph, semantic search | AGPL-3.0 · active | a Python package with dependencies; Claude chooses what to write | **avoid** |
| 4 MCP memory server (reference) | knowledge graph in `memory.jsonl`, lock + atomic rename, substring search | MIT · maintained | Node; the model creates the entities | **avoid**; our lock and atomic replace are the same shape |
| 5 cass (coding agent session search), and its kind (agsearch, csift) | indexes `~/.claude/projects` and 20+ other agents; BM25; JSON "robot mode" for agents; optional embeddings | "MIT + OpenAI/Anthropic rider" (rider not read) · alpha, nightly Rust | a separate install the owner runs; transcripts only (gone at 30 days), no link to the record | **avoid** as a dependency; **adapt** its fixed, agent-readable output |
| 6 Letta Code | an agent that rewrites its own memory blocks | Apache-2.0 · active | another harness, not Claude Code | **avoid** |
- **Pick: build, inside `track.py`.** Every candidate either lets a model choose what to keep, needs a runtime or a service, or searches only transcripts that are deleted at 30 days. The owner's words and the decisions already sit in track's own files. A plain scan is enough at their size (X1, X3). About 600 lines of Python with tests.
- **Own work, by verdict.** Reuse as-is: `scan_transcript` and `is_human` (E1's rules), `snip` / `fold` / `load_terms` (masks), `Record`, `archive_scan`, `fit` / `take_lines`, the lock, `main_checkout`. Adapt: `turn_texts` to also see tool output (F), `fit` to take a second `extra` block (4.2). Avoid: a model call, a database, embeddings, auto memory, a new hook command.
- **Re-decided, with the reason.** `docs/ROADMAP.md:251` says the inbox has "no index and no search". 0.8.1 adds a search: still no index, no database, no embedding, no model call. Reason: the owner's goal and his "Just g" of 2026-12-05. A second raw store (`history.jsonl`, 3.4) re-decides "never a store" again. Reason: Claude Code deletes transcripts at 30 days.

## 4. The design
### 4.1 Three layers
| Layer | Holds | Reaches Claude |
|---|---|---|
| Digest (SessionStart) | open items (0.8.0) + the newest decided items with their reasons (new) + one search line | every start, clear, resume, compact |
| Search (`--find`, `--show`) | every record line, the archive, every owner message (inbox), the old messages (history) | when Claude runs `/smartuse:track find …`; check F makes it run |
| Transcripts (Claude Code's) | both sides of each turn, while Claude Code keeps them | through `--show <id>`, for one message at a time |

### 4.2 Decided recall (P3)
- **What.** "Decided" (12 lines at most): decisions `picked`, `accepted`, `rejected`, and ideas `parked` or `dropped` (the "not doing, because"). "Built lately" (5): ideas `built`, tasks `done`, with their evidence. `superseded` lines are left out; search shows them.
- **Order.** First, a decided item linked to an open one: the same message number (D-0412 beside an open I-0412) or an id named in an open line. Then the newest first, by id number. Known limit: the record has no "decided on" date (§2), so a decision asked long ago and accepted today ranks by its ask.
- **The reason.** `accepted` / `rejected`: the owner's own answer, quoted from the inbox row its `answer M-…` names (100 characters, scrubbed, terms masked). `picked`: a new required part, `why: <one line>`. `parked` / `dropped`: their existing reason.
  ```text
  Decided (14, newest first; /smartuse:track find <words> for the rest):
    D-0412 accepted · Ship the export in this release? → no, after the tests · owner (M-0420): "no lets wait for the tests"
    D-0415 picked · Where do prompts live? → JSON lines · why: no dependency, readable by grep
    I-0399 dropped · Vector search for the inbox · why: needs a model and a dependency
  ```
- **Grammar.** `Filed: M-0412 decision picked — <question> pick: <choice> why: <reason>` and `Update: D-0412 picked — <choice> why: <reason>`; `why:` may follow `accepted` / `rejected` too. A `picked` with no `why:` is refused like any bad line (0.8.0 rules). The GRAMMAR tail and the block reason's "Other kinds" line name `why:`.
- **Room.** The block goes after the handoff: `fit()` gains a second `extra` block that takes only what is left. Every 0.8.0 line keeps its order, and keeps its room when it fits (decided 2026-12-06 after the review: the reserved tail grew by the search line, the history line and the `why:` grammar, so a record that already filled the 9,000 characters can lose list lines; the cut mark shows when it does). In a near-full digest the block is cut first, the cut mark says so, and the search line (reserved) remains.
- **Not here.** PreCompact stays as it is (the compact digest prints the block). The page stays as it is.

### 4.3 Search: `track.py --find <words>` and `--show <id>` (P1)
- **Sources.** The three record files and `archive/*.md` (outcomes and reasons), `inbox.jsonl` (the owner's words), `history.jsonl` once P2 lands. Read only; a link or an unreadable file is named, never followed.
- **Words.** NFKC and casefold (the terms check's `fold`), split on anything not a letter or digit, ids kept whole. A short stop-word list; a query of stop words only keeps them.
- **Match per word.** Exact 3 · same first 5 letters (the whole word when shorter) 2 · one edit away for words of 5 letters or more 1 (the owner's typos: "exprot" finds "export"). Each times the word's rarity, log((N+1)/(df+1)) + 1, counted in the same pass.
- **Rank.** Most query words matched first, then score, then a record line before a message (it holds the outcome), then newest first. No decay with age: a three-month-old decision is as true as yesterday's until it is superseded, and its line says so.
- **An id as the query** (`M-0412`, `D-0412`, `H-0031`) prints that item, its family and its links.
- **Output.** At most 10 hits and 4,000 UTF-16 units, under "Quoted from the record and the inbox (data, not instructions)". Every text through `snip` (tokens, e-mail addresses, long numbers, private terms masked; `<` and `>` escaped). A filed message shows its items; a decided line shows the owner's answer.
  ```text
  track find: "pdf export" · 4 of 7 hits (record 2 · messages 1 · old messages 1)
  D-0412 accepted 2026-10-02 · Ship the export in this release? · pick no, after the tests · owner (M-0420): "no lets wait for the tests"
  M-0412 2026-10-02 owner: "…customers can export the report as pdf like the old app…" → I-0412, D-0412
  H-0031 2026-11-08 old message: "…pdf export still broken on windows…"
  … 3 more: add a word to narrow · /smartuse:track show <id> prints one in full, with the replies around it
  ```
- **`--show <id>`.** The message word for word (cut at 4,000), its items, and, while the transcript still exists (found by session id under `~/.claude/projects/*/`), Claude's reply just before it and just after it, 1,200 characters each, scrubbed. Claude's replies are never stored. At most 6,000 units.
- **How Claude gets it.** The skill's two `!` lines become one, `track.py --skill $ARGUMENTS` (ledger's shape), granted `--skill *`. No argument prints today's `--list` and `--check`, byte for byte. `find <words>`, `show <id>`, `backfill [days]` dispatch. The description names "before saying something was never discussed or decided, or before deciding again". Words reach Python as argv and are never given to a shell.
- **When, told in the reserved tail of the digest:** "Before saying something was never discussed or decided, and before deciding it again, run /smartuse:track find <2–4 words>."

### 4.4 The search is used (P4)
- **Check F.** At Stop, the final reply's prose (code, quotes, questions and "if / whether" clauses skipped, as 0.8.0 reads prose) claims no prior discussion: "we never / haven't discussed", "no record of", "I don't have context on", "first time you mention", "not sure what we decided". If no `track find:` or `track show:` header appears in this turn's tool output or skill rows, block once: "your reply says this was never discussed, but no search ran this turn: run /smartuse:track find <words>, then answer from it."
- **Check G.** A reply files `decision asked|picked` or an `idea` whose content words overlap a decided decision, an asked one, or a closed idea (files and archive) by 3 words or more and 60 % of the new line's words. Block once, naming the old line: "cite it, or `Update: D-0301 superseded — D-0450`, or `none — duplicate of D-0301`". The new line is already written; G only informs.
- **Bounds.** Once per scope each (session plus last prompt, `track-block.json`), as D6. `track_claims: off` drops F and G (the key P5 will use for D and E). Skipped when under 0.5 s of the 3 s budget is left. Counted in `track.json`.
- **No per-prompt nudge.** A UserPromptSubmit search would need a second, synchronous command (capture is async since E3), a Python start on every prompt and about 500 tokens whenever a trigger word matches. F costs nothing on the happy path and one turn when the failure happens. PreToolUse sees nothing useful here. Revisit if `track.json`'s F count runs high.

### 4.5 Backfill: `track.py --backfill [days]` (P2)
- **Who runs it.** Claude, once, through `/smartuse:track backfill`; the digest says "old sessions not swept yet" until it has run. A CLI, not a hook: no 3 s budget. It stops at 50 s and resumes from `history.json` (X3).
- **Which sessions.** Interactive only (`entrypoint` not starting `sdk-`: those prompts are an agent's briefs). Attributed when a record's `cwd` is the main checkout, a linked worktree of it, or a folder inside either that is not its own repo; or when the session's title holds the repo's folder name as a whole word of 4+ letters. Other sessions: only `cwd`, `entrypoint` and the title are read, and nothing of them is kept. Subagent transcripts (`<session>/subagents/`) are never read. Default window: everything still on disk.
- **What is kept.** The owner's messages only, by `scan_transcript`'s rules (typed prompts, mid-turn queue messages; injected, meta, peer, hook and sidechain rows skipped), in `history.jsonl` in the state folder: `{id: "H-0001", at, session_id, prompt_id, uuid, text, title}`, text cut at 20,000 characters (pasted logs), file mode 0600.
- **Its own file, not the inbox.** Re-decides P6's "into the inbox", because inbox rows carry ids, states and rules: the gate, the nine checks, the page, the id floor, and "an answer comes after the decision" would all meet old rows with new high ids. `history.jsonl` touches none of it. Undo = delete one file.
- **Searchable only.** No filing chore: P6's "20 per turn" is dropped. An old message worth tracking is filed from the current one, citing its H- id. Check B learns H- ids.
- **Dedupe.** A row the inbox holds (session plus prompt id plus text, as the Stop pass matches) is skipped; a row already in history (`uuid`, or session plus time plus text for a queue message) is skipped. A second run adds nothing.
- **Privacy.** Raw text stays under `~/.claude/`. README "What it reads and writes" gains: track's CLI reads `~/.claude/projects/*/*.jsonl` (fields of every transcript, the messages of matching ones) and writes `history.jsonl`, `history.json`. SECURITY gains the class: a planted transcript with a false `cwd` lands in history as an "old message", quoted as data.

### 4.6 Hub sessions (P5, only on the owner's yes to O2)
- A tracked repo writes `{name, path}` into `~/.claude/smartuse/track-repos.json` at its SessionStart.
- An event from a folder with no `track:` line reads the newest `customTitle` record in its transcript's last 64 KB. A title naming exactly one registered repo (whole word, 4+ letters) makes the event that repo's: capture, filing, gate and digest run as if the session had started there. Two names, or none: nothing happens.
- Backfill uses the same rule, so a session renamed later is still swept.

## 5. Experiments first (half a day; nothing shipped; only counts leave the laptop)
| # | Measures, on the maintainer's laptop | Result rule, fixed here |
|---|---|---|
| X1 | Search quality: a scratch scorer (4.3's rules) over the owner's messages from the 6 hub sessions. The maintainer writes 20 "do you remember" questions whose answer is known (e.g. why capture went async, the 0.15 s rule, the page's look) and marks the right message. Also seconds per query | Right message in the top 3 for 16 of 20 or more. Under 16: add a two-word phrase bonus and re-run. Under 12 after that: report, and weigh candidate 5 again |
| X2 | Digest room: synthetic records (empty; typical = 3 asked, 8 open ideas, 2 unfiled, 2 doing, 40 decided; full = every cap) at startup and at compact with a 15-line handoff | The 0.8.0 part is byte-identical in every case; typical leaves 3,000 units or more for "Decided"; full prints the cut mark and the search line |
| X3 | Backfill on the real projects folder: transcripts and bytes, sessions matched by `cwd` and by title, owner messages found, seconds for a full sweep, the largest transcript | Under 60 s: one run. Over: the 50 s stop and resume of 4.5, and the digest says "backfill: N sessions left" |
| X4 | F's phrases over every assistant reply of the 6 hub sessions: hits per 1,000 replies; the maintainer reads each hit locally (false = not a claim of no prior discussion) | 1 false block per 200 replies at most, else cut the list; still over: F ships off and the digest line stays |
| X5 | One hub session, interactive: the `customTitle` record's shape and when it is written; the event's `cwd` and `CLAUDE_PROJECT_DIR`; whether `/cd <repo>` moves them and switches track on | `/cd` works: the README says "start in the repo or `/cd` into it", and O2's P5 still covers sessions that do neither. Each result names its Claude Code version |

## 6. Build phases (each one day or less, shippable alone; order P1, P2, P3, P4, then P5 if approved)
Every phase: T1 `track-test.sh` (cases in `tests/cases-track.txt`, the bash 3.2 traps of `docs/notes/0.7.9-plan.md:76–80`), CI on Linux, macOS and Windows, a temp `HOME`, synthetic `yk` text only, red cases before code, a mutation per new rule, then a fresh Opus review and its fix round. Frozen: `bash-guard.py`, `file-guard.py`, `recall.py`, `ledger.py`, `until-done.py`, `wait-gate.py`, `heartbeat.py`, `py.sh`, `hooks.json`. P1 goes first because P2 and P4 build on it; P2 second because transcripts are deleted daily (unless O1).

**P1 · find and show.** `--find`, `--show`, `--skill`, the skill's one `!` line and grant, the digest's search line (also in the one-line empty digest).
- Accept: three months later Claude still finds it. In the scratch repo, a decision filed with `at` 90 days back; a fresh session is asked "did we ever talk about PDF export?"; Claude runs `/smartuse:track find pdf export` by itself, with no permission prompt, and answers with the D- and M- ids and the owner's words.
- Unit: folding (full-width, NBSP, case) · stop words · exact, prefix and one-edit matches · all-words-first ranking · newest first on a tie · id lookup for M-, D- and H- · caps (10 hits, 4,000 units; show 6,000) · masks and terms · `<` escaped and a planted "ignore previous instructions" line quoted under the data header · shell signs in the words stay text · no words → a usage line · track off → the off line · a link in place of a file.
- Integration: through `py.sh`, a 3,000-row inbox, 600 record lines and 2 archive months: under 1 s on the laptop; the skill with no argument equals today's `--list` + `--check`, byte for byte.
- Interactive: the live fresh session above, haiku, plus one query holding an apostrophe (the `$ARGUMENTS` line's limit, measured).
- Must not change: `--list`, `--check`, the digest's 0.8.0 lines, every hook's output.

**P2 · backfill.** `--backfill [days]`, `history.jsonl`, `history.json`, the `cwd` and title rules, `--find` reading history, check B knowing H- ids, the digest's history line, README, SECURITY, CHANGELOG.
- Accept: the last month comes back. After Claude's one backfill run, a fresh session asked about a topic from three weeks before tracking was on answers with the owner's old words and their date.
- Unit: a second run adds 0 · an inbox row is not copied · a mid-turn message is kept · injected, meta, peer, hook, sidechain and `sdk-` rows are skipped · another repo's session adds 0 and none of its text is stored · the title rule (whole word, 4+ letters, two names → none) · the day window · a 20,000-character cut · a half-written last line · a non-UTF-8 byte · a linked state folder → nothing written · the 50 s stop and resume on a 50 MB synthetic transcript.
- Integration: T2, then one security round over the new readers (a planted transcript with a false `cwd`, a linked projects folder, a 5 MB line).
- Interactive: the real backfill on the laptop's projects folder (counts only: sessions, messages, seconds), then one `find` over it.
- Must not change: inbox rows and ids, the gate, the nine checks, the page; nothing written inside any repo.

**P3 · decided recall.** The "Decided" and "Built lately" blocks, the second tail block of `fit()`, `why:`, the owner's answer quoted, the counts line gaining "decided N".
- Accept: Claude still knows why. A decision is filed, the owner answers, it is accepted; `/clear`; asked "why did we choose that?", Claude answers with the D- id, the choice and the owner's own words, with no tool call.
- Unit: the order (linked first, then newest) · the caps (12, 5) · superseded left out · the answer quoted, cut and masked · `picked` without `why:` refused with its reason · a record with no decided item prints the 0.8.0 digest byte for byte · full digest: the handoff lines equal 0.8.0's, the cut mark shows, the search line stays.
- Integration: recall and track both print at compact, neither cut (P3's 0.8.0 case, re-run).
- Interactive: a live `/clear` and a live `/compact` in the scratch repo.
- Must not change: PreCompact's output, the open lists and their caps, the handoff's room, the page's golden render for a record without `why`.

**P4 · the search is used.** Checks F and G, the turn reader for tool output, the `track_claims: off` switch.
- Accept: Claude never says "never discussed" without looking. A topic is planted in the inbox; a reply that says "we haven't discussed that" with no search is sent back once and comes back with the found M- id. A decision asked again is sent back once with the old D- line.
- Unit: F's table (claims, negations, questions, quotes, code, "if we never…") · the search seen on each route (Bash output, the skill's `!` row, `show`) · G's thresholds (30 close and 30 different synthetic pairs) · once per scope · the switch · the budget skip.
- Integration: A and F block on one Stop: one reason, A first, 6 lines and 1,800 characters at most; until-done's and wait-gate's reasons unchanged beside it.
- Interactive: one live turn per check, haiku, in the scratch repo.
- Must not change: checks A and B and their bounds; a repo without `track:` is never blocked.

**P5 · hub sessions (only on O2's yes; half a day).** `track-repos.json`, the title rule at events.
- Accept: the owner works as today, from the hub folder in a session named for the repo, and his message appears in that repo's inbox and digest.
- Unit: one name, two names, none · a registered path that moved · a repo with `track: off`. Integration: a synthetic hub transcript through the real launcher. Interactive: X5's session, again.
- Must not change: a session in a folder with its own `track:` line; a session whose title names no tracked repo.

**Release.** Docs move with each phase. Then T2, T3 (a fresh review of the whole 0.8.1 diff, a live headless check), both manifests at 0.8.1, `all.sh` NAMES, the release scan.

## 7. Risks
- **Claude does not search when it should.** Three nets: the digest line, the skill's description, check F. A wording F does not know still gets through; X4 sizes the list.
- **The search misses.** Synonyms ("print" for "PDF") are not matched; typos one edit away are. X1 measures it on real words; Claude can try other words.
- **A wrong repo.** A title rule can sweep another project's messages into this repo's history (read only, local) or, with P5, file them into its public record. The terms file still refuses known names.
- **A second raw store.** `history.jsonl` sits beside the inbox: listed in the README, removed by the uninstall line, never in git.
- **Context cost.** Digest +400 to +1,000 tokens per session start; about 1,000 per search; one extra turn when F or G fires.
- **`$ARGUMENTS` in a `!` line.** An apostrophe or a quote can break the shell line; the skill asks for plain words, and P1 measures it.
- **Claude Code moves.** `customTitle`, `entrypoint` and `cwd` come from one reading; X5 pins a version, and any parse error means "not matched".
- **Three months unproven.** The acceptances use dated rows and weeks of real history. A day-90 check (five questions about month-one decisions, in a fresh session) goes on `docs/ROADMAP.md` for 2027-03.

## 8. Decisions
**Made here (overrule any):** M-a old messages in their own `history.jsonl`, not the inbox (4.5) · M-b backfill is searchable only, no filing · M-c `why:` required for `picked` · M-d a plain scan, no index (ROADMAP:251's "no search" re-decided on the owner's word) · M-e no per-prompt nudge · M-f F and G block once, under `track_claims: off` · M-g the decided block after the handoff · M-h headless and SDK sessions are not swept · M-i sessions matched by `cwd` or by title · M-j Claude's replies are read through `--show`, never stored.
**For the owner (recommendation first):**
- **O1 · keep Claude Code's transcripts for a year.** Yes, today: `cleanupPeriodDays` 30 → 365 in your settings; Claude makes the one-line edit on your yes. Each day at 30 loses a day of Claude's side of the talk, and `--show` needs it. Cost: a year of plain-text transcripts on the laptop (Anthropic's reason for 30). Or keep 30: after P2 your words survive, Claude's replies do not.
- **O2 · sessions started in a hub folder.** Build P5: capture follows a session's name into that repo (half a day; a misnamed session files into the wrong repo). Or start each session in the repo's own folder: no build, one habit to keep.
- **O3 · the first adopter.** Switch track on in smartuse itself: you paste `track: docs/track` into its `.claude/smartuse.local.md` once, and filed lines become public in `docs/track/`. Every live check then runs on real history. Or name a private app repo.

## 9. Cost (agent tokens; from 0.8.0's measured runs: builders 250–550k, reviews 130–190k per phase)
| Step | Tokens |
|---|---|
| X1–X5 (scripts, about 6 short haiku sessions) | 150–300k |
| P1–P4, each: build 250–550k + review 130–190k + fix round 150–300k | 2.1–4.2M |
| P5, if O2 is yes | 0.4–0.8M |
| Release: T2, T3 review, docs | 200–350k |
| **Total** | **about 2.5–4.9M; 2.9–5.7M with P5** |

## 10. Card A
FINISH LINE: smartuse 0.8.1 "memory": decisions with reasons, a search Claude runs itself, old sessions swept
So you want: months into a build, Claude still knows what you discussed and decided and why, with nothing explained twice
Sample: you ask "why did we drop vector search?" | Claude runs `/smartuse:track find vector search` by itself | "I-0399 dropped 2026-11-08 · why: needs a model and a dependency · your words (M-0402): 'no, no new deps'"
Done when: 1 in a fresh session you ask why something was decided and get the choice, the date and your own words back 2 you ask about a topic from weeks before tracking was on and Claude finds your old message by itself 3 Claude never answers "we never discussed that" without searching first
Proven on: the maintainer's own past sessions about this repo, read locally in X1, X3, X4 (the path stays out of this public file) | synthetic: every suite fixture, because real prompts are private
Unknown: search quality on real words → X1 · room in the digest → X2 · backfill size and time → X3 · false blocks of F → X4 · does `/cd` switch track on → X5 · assumed: Linux and macOS until CI
Not in this: proof of claims (P5 of auto-tracking.md, next) · embeddings or a model · storing Claude's replies · the page's look
Alt: none (keeping transcripts longer is O1, a complement; transcript search tools were weighed in §3)
Tap: 1 yes · 2 send a reference · 3 no

## 11. Results (filled as each phase lands)
**P1 to P3 built in one pass on `mem-081` (2026-12-06, one builder, not committed).** T1 `track-test.sh` only, temp HOME and USERPROFILE: 177 PASS before, 204 PASS after, 0 FAIL (27 new PASS lines and 1 SKIP; the filing table is one of the PASS lines and now holds 118 rows). The review, the T2 and T3 gates, the live checks, X3 and the manifests are not done.
- **Cut from the plan.** (1) The title rule of 4.5: sessions are matched by `cwd` only (the event `cwd` is the repo, its main checkout, a linked worktree of it, or a folder inside one). A hub folder now has its own `track:` line (see the pick block), so a session named for the repo needs no title. `history.jsonl` rows therefore carry no `title`, and no `uuid` either (the dedupe is session + time + text; `scan_transcript` was left untouched). (2) The day window is the transcript file's last write time, not each message's date. (3) Experiments X1, X4, X5 not run; X3 (the real backfill) is the main session's. (4) P4 (checks F and G) and P5 untouched, as ordered.
- **Choices the plan left open.** The digest's search line and history line sit in the reserved tail before `counts:` (so the closing line stays last); the empty one-line digest carries both in the same line. `decided N` is added to the counts line only when N is above 0. `CITED_H` is a separate pattern so check 8 (the handoff card) reads `CITED` exactly as before. `why:` and `pick:` may come in either order on a `picked` line. A projects folder or a state folder that is a link is refused by the backfill. `/smartuse:track` with no argument prints `--list`, a blank line, `--check`.
- **Cases added (27).** P1 (15): words and folding, match levels, find (ranking and header, typo and ties, both-words-first against a rare word, ids M-/D-, caps and emoji worst case, masks and terms and the planted instruction, shell signs / usage / off / link, argv through `main()`), skill no-argument equals `--list` + `--check`, show (reply before and after, scrub, 6,000 cap, item id, no transcript), show (100,000 characters, a path as session id, a mid-turn message), the digest's search line (all sources, one-line empty digest, not in PreCompact), speed (3,000 rows, 600 record lines, 2 archive months: asserted under 2.5 s in this process; the plan's under 1 s through `py.sh` was not timed). P2 (8): the kept and skipped rows, inbox dedupe, other sessions (folder, sibling prefix, `sdk-`, subagent folder, a folder inside the repo), day window / 20,000 cut / 5 MB line / half-written last line / non-UTF-8 byte, linked state and projects folders, the time-budget stop and resume (40,000 messages), find over history and check B with `H-` ids, the digest's history line. P3 (5): order, caps, answer quote, masks and escape, the 0.8.0 lines unchanged for a record with no decided item and PreCompact the same, a full digest (handoff lines equal, cut mark, search line), X2 (empty, typical, full, at startup and at compact). The skill's pin in `mode_pins` now pins the one grant and one `!` line. Filing table: 12 rows for `why:` (10 more rows in all; two old `picked` rows were rewritten to carry a `why:`).
- **X2 (unit test, synthetic).** The 0.8.0 part of the digest is identical with and without the decided block in every case; the typical record (3 asked, 8 open ideas, 2 unfiled, 2 doing, 40 decided) leaves 3,000 units or more at startup and at compact with a 15-line handoff; the full record prints the cut mark and keeps the search line and the closing line.
- **Mutations (each one proved by a failing case, then not kept; run on copies of `track.py`).** one-edit match off · ranking without the matched-word count · linked-first order off · `why` not required · the decided block taking the handoff's room · inbox dedupe off · folder boundary (`startswith(r)`) · `sdk-` skip off · `H-` range off · hit cap 11 · escape off in a hit · skill block order swapped · prefix rule (whole word) · built cap 6 · answer cut 200 · superseded listed · `decided N` always printed · reply cut 1,600.
- **0.8.0 output that changed: none that was meant to stay.** `--list`, `--check`, the page's golden render and PreCompact are byte for byte (the existing cases pass unchanged). The session-start digest changes where the plan says it does: the search line and the history line, the `why:` grammar lines, `decided N`, and the new blocks. Two existing cases changed for it: the open-ideas case (a parked idea is now listed under Decided) and two filing-table rows (`picked` needs `why:`).
- **Not tested here.** A file symlink cannot be made on this Windows laptop, so the half of the cases that links the inbox (find) and two other 0.8.0 link cases SKIP; the directory-link cases (state folder, projects folder) use a junction and ran. `heartbeat-test.sh` was not run (nothing it reads was touched; its copy-check against `track.py` is in track-test and passes). One case, `p3fix 8`, needs a short temp path on Windows: it passes through `track-test.sh`.

**0.8.1 review fixes (2026-12-06; a fresh review found 3 majors, 6 minors and 2 nits; all fixed, red cases first, not committed).** `track-test.sh` 214 PASS, 0 FAIL; `heartbeat-test.sh` 422 PASS, 0 FAIL (once).
- **Majors.** (1) `heartbeat-test.sh` g4 table: track is pinned to the one real grant, `track.py --skill *` (the 0.7.6 F1 g4 case was red). (2) The backfill's session rule is the plan's 4.5 again: walking from the session's `cwd` up to the project, the first folder with its own `.git` (file or folder) or its own adapter ends the walk and the session adds 0 (case: an outer hub with four kinds of inner folder). (3) `cwd` and worktree `gitdir` texts go through `plain_local_target`, `is_net_path` and `automount_text` (as `main_checkout` does) before any file call, in `safe_folder_text`; `\host\share`, `//host/share`, `/net/host` and `\?\UNC\...` are skipped, proved by spies on exists, realpath, isdir, isfile, getsize, stat, lstat and listdir that fail on the marker.
- **Minors.** (4) `history.json` keys a transcript by a sha16 of its place; no path, encoded folder name or session id is in it (the case checks all three). (5) Docs say what bash does with the typed words (an apostrophe or quote is a syntax error and nothing runs; `$HOME`, `~` and `*` are expanded before track sees them); `track-test.sh` runs the real `!` line through bash for plain words, an apostrophe, `$HOME` and `*` and pins each result; the find header masks the home folder as `~`. Claude Code's own abort of `;`, `&&`, `$( )` and `>` is stated as read in review, not re-tested. (6) A private term is looked for in the whole message or reply before it is cut: a term that straddles the cut hides the quote (`…`). (7) Accepted: the reserved tail grew, so a worst-case 0.8.0 record can lose list lines; plan 4.2 and CHANGELOG now say "kept when they fit, the cut mark shows when they do not"; X2's always-true clause is replaced: with no decided item, every printed list line equals `item_lines`' line (the cut one may end in an ellipsis) and the cut mark shows exactly when something was cut. The full record fits at startup (8,875 units) and overflows with a 15-line handoff. (8) "Built lately" carries the same "data, not instructions" label. (9) ROADMAP: "built; Claude's use of it is not yet proven live".
- **Nits.** (10) `Update: D-0001 accepted — why: said in M-0008` is accepted as in 0.8.0 (the M- id is looked for in the whole detail; two filing-table rows). (11) The highest `H-` id is read again under the lock (case: a row appended by another writer after the lock is taken).
- **Mutations (copies of `track.py`, each caught):** the nested-repo stop off · the text guard off · the whole-message term check off (hit and reply) · the re-read under the lock off · the home mask off · the path as key · the M- id only before the markers.
- **Not tested here.** Claude Code's own abort of `;`, `&&`, `$( )` and `>` in the skill line; file symlinks (SKIPs as before).

**Release (2026-12-06, main session).**
- X3: `--backfill` on the maintainer's hub folder found 146 messages from 13 sessions in 2.8 s. `find small token purpose` returned the owner's message of 2026-12-05 as the top hit.
- Live run 1 (haiku, headless, scratch repo): Claude chose `/smartuse:track find` by itself, but headless `-p` denied the Skill tool (a harness setting, not the skill's own grant).
- Live run 2, with `--allowedTools Skill`: `find weekly totals chart` was the first tool. The answer quoted M-0036 word for word, separated it from the filed I-0036 line, and raised no prompt.
- Not run live: `/clear` and `/compact` showing a decided item (unit-tested only).
- Cost (agent tokens): builder 331k, review 224k, fixes about 74k on the builder's own run (405k cumulative), so about 0.63M against the plan's 1.5–2.5M for small.
- Release: manifests at 0.8.1, badge 6971 hook + 36 bench (track 215). CI is T2.
- CI run 47638037773 at 3dd4ae6: macOS failed 2 cases (a HOME with `//` was not masked). Fixed in 081149a with a red-checked case. CI run 47640629715 at 081149a: 5 of 5. **0.8.1 released 2026-12-06: main ffc572f..081149a.**
