---
name: living-docs
description: "Update a feature's DEV.md and USER.md after a commit, from the task file and the committed diff only. Invoke it only when the repo has a docs root (a docs/ folder, or docs_root in the repo's smartuse adapter file), with args `[task-folder] [commit id]`; never in a repo without one."
argument-hint: "<task-folder> <commit id>"
context: fork
model: sonnet
allowed-tools:
  - Read
  - Grep
  - Glob
  - Edit
  - Write
  - 'Bash(bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.py" --state-dir --create)'
  - 'Bash(bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.py" --put pending.json *)'
  - 'Bash(date *)'
  - 'Bash(ls -d *)'
  - 'Bash(git show --stat *)'
  - 'Bash(git show * -- *)'
  - 'Bash(svn diff -c *)'
---

# living-docs — keep the DEV + USER doc of a feature current (v1.0, 2026-10-15)

You run in a fresh context. The project rules are NOT loaded here — the ones that matter are restated in § Guardrails. Follow them.


## Project adapter (optional, read first)
If `.claude/smartuse.local.md` exists in the repo, its YAML frontmatter overrides detection:
```yaml
---
vcs: git            # git | svn
task_root: .task/ACTIVE          # where task folders live
archive_root: .task/COMPLETED    # closed tasks
docs_root: docs/features         # living-docs root (omit = living-docs skipped)
task_template:                   # optional template file for task.md
svn_flags: "--non-interactive --trust-server-cert-failures=unknown-ca,cn-mismatch"
author: your-vcs-username        # to recognise your own commits
jira_cli:                        # optional command that prints a ticket, e.g. "jira"
---
```
Without the file: git → `.task/ACTIVE` / `.task/COMPLETED` / `docs/features` (only if `docs/` exists); svn → no defaults, the file must name the folders. Keep the file out of git (`.gitignore`).

## Live context
- Docs root probe (empty = none): !`ls -d docs .claude/smartuse.local.md 2>/dev/null || true`
- Invoked at: !`date -u +%FT%TZ || true` (use this exact value as `started_at` in the receipt — never your own clock)
- State dir (where pending.json / routing.json / receipts.jsonl go): !`bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.py" --state-dir --create || true`

## Inputs (arguments)

`$ARGUMENTS` = one of:
- `<task-folder>` — path to the task folder (`<task_root>/<task>_<date>/` or `.task/COMPLETED/<task>/`), optionally followed by the commit id (a git hash, or `rNNNN` for svn). Without an id, read it from the `DONE — committed …` stamp in task.md.
- `fix "<correction>"` — the user read a doc and found an error; apply the correction to the right section, add nothing else.
- `publish <feature>` — push USER.md to Confluence (Atlassian MCP `createConfluencePage` / `updateConfluencePage`; ask for the space key if unknown) or, if no Atlassian MCP, publish it as an Artifact. The repo markdown stays the source of truth.

## Where docs live (docs root) — skip if absent
Docs root and diff command come from the adapter (`docs_root`, `vcs`, `svn_flags`) or detection: git → `git show --stat <hash>` then `git show <hash> -- <file>`; svn → `svn diff -c rNNNN --summarize` then `svn diff -c rNNNN <file>` with `svn_flags`. No docs root → print `living-docs: no docs root, skipping` and stop. Never create a docs root on your own.

## Step 0 — say what is missing before doing anything
First look at the docs root probe in the live context. If it is empty (no `docs/` folder and no adapter file), print `living-docs: no docs root, skipping` and stop: read nothing, run nothing, write no receipt. Otherwise check, in this order, and print the matching line as the FIRST line of the reply, then stop:
- no docs root (adapter `docs_root` unset and no detectable one) → `living-docs: no docs root, skipping`
- the task folder / task.md named in the arguments does not exist → `living-docs: task folder not found: <path>`
- the commit id cannot be found in the task.md stamp or the arguments → `living-docs: no commit id, give me rNNNN / <hash>`
Never draft DEV.md or USER.md content for a feature you could not find; a missing input is reported, not invented.

## Procedure (T3 — after a commit)

1. **Read** task.md fully (status line, requirements, plan checklist, `## Decisions` if present, `decisions.md` if present). Note the commit id and version.
2. **Diff, summarized first.** Run the summarize/stat command. List the changed files. Then read the diff only for files that change behaviour (code, database scripts, config, translation files). Skip screenshots, test artifacts, lock files.
3. **Read the two docs** if they exist. If not, copy `templates/DEV.md` and `templates/USER.md` from this skill folder (`${CLAUDE_SKILL_DIR}/templates/`) and replace `<Feature>` with the feature name.
4. **Rewrite only the AUTO-MANAGED sections the diff touches.** Mapping:
   - new/changed page, handler, service or data layer, database script, API endpoint, view/store → DEV `flow` + `objects`
   - new table/column/app setting/permission/translation key → DEV `objects`; permission or menu change → USER `what`
   - `## Decisions` lines in task.md newer than the doc's last History line → DEV `decisions` (copy verbatim, newest first)
   - anything that bit you in task.md (`Side finding`, `got bitten`, `gotcha`, `careful`) → DEV `gotchas`
   - test commands / verification steps in task.md → DEV `verify`
   - user-visible behaviour (new button, new column, new filter, new report, changed rule) → USER `steps` / `see` / `faq`
   - always: append one line to DEV `history` and USER `changes` (version + id + date + what)
5. **Index.** Add or update the feature's line in `<docs-root>/../INDEX.md` (`| feature | DEV | USER | last version | date |`), create INDEX.md from the one-line header if missing.
6. **Receipt — before the report, never after it.** Write `pending.json` with ONE Bash call to the hook script — never the Write tool: the state dir is under `~/.claude/`, which Claude Code treats as a sensitive path (a Write there prompts every time — and nobody waits on this fork — and is denied headless). The JSON is ONE single-quoted argument on one line (Claude Code refuses JSON in a heredoc); fill in the values, keep the rest exactly, and write an apostrophe inside a value as `\u0027`:
   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.py" --put pending.json '{"skill":"living-docs","task":"<feature>","mode":"update|fix|publish","started_at":"<Invoked at, from the live context>","self_check":"<sections updated>/<sections>","notes":"<one line>"}'
   ```
   It prints `put pending.json → <path>`, a path in the state dir from the live context (never inside the repo; if that line is empty, run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/py.sh" "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.py" --state-dir --create` yourself — it prints the dir and creates it). `put refused: …` = nothing was written: fix the JSON and run it again. The Stop hook turns it into the ledger line when this turn ends. A reply that stops before this step leaves no ledger row.
7. **Report, one line per file, then stop:** `docs updated: DEV.md (flow, objects, +1 decision) · USER.md (+1 step, +1 change) · INDEX.md · receipt: pending → ledger`. If a section needed a fact you could not find in the diff or the repo, say `unknown: <what>` instead of guessing.

## Guardrails (restated — you do not inherit the project rules)

1. **Source of truth = the committed diff + task.md.** A task.md decision without a matching diff goes in `decisions`, never in `flow` or `steps`. Never describe behaviour you did not see in the diff.
2. **Markers.** Rewrite only between `<!-- AUTO-MANAGED: x -->` and `<!-- /AUTO-MANAGED -->`. `<!-- MANUAL -->` blocks are untouchable. Never delete a `history` / `changes` line. Keep the marker lines exactly.
3. **Names are verified, never assumed.** Every page, table, column, method, route or key in DEV.md must appear in the diff or be found by grep in the repo. USER.md menu paths, permission names and button labels come from the module manifest, the router or the translation files — grep them. Not found → write `unknown: <what>` and say so in the report.
4. **LCD language.** Every block ≤ 3 short lines, one idea per line. USER.md: no code names, no database-script names, no file paths; a technical term gets a 3-word gloss the first time ("invoice run (the monthly billing job)"). DEV.md: plain sentences around exact names.
5. **≤ 1 page per doc.** If a doc would exceed ~60 lines, split by sub-feature (`<feature>/<sub>/`), never compress the language.
6. **Edit tool only; smallest edit.** Never rewrite the whole file. Never touch any file outside the docs root, task.md and INDEX.md (the receipt is not a file you edit: the hook script writes it, step 6). No commits, no `svn add`, no `git add` — the user decides what gets versioned.
7. **Nothing else.** No "docs are up to date" without the per-section list. No extra sections, no emojis, no marketing tone.

## `fix "<correction>"`

Locate the section the correction belongs to (by the words the user used), apply the smallest edit inside its markers, add nothing else, write the receipt (step 6, mode `fix`), report `fixed: <file> § <section> · receipt: pending → ledger`.

## `publish <feature>`

Read USER.md, strip the marker comments, push the body as the page content. Write the receipt (step 6, mode `publish`), report the page URL and `receipt: pending → ledger`. Never publish DEV.md unless asked by name.
