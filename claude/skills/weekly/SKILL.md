---
name: weekly
description: Build and maintain Saje's focused weekly Obsidian dashboard from Jira, projects, TODOs, Slack, DMs, and calendar capacity. Use for /weekly, weekly planning or review, refreshing weekly tasks, closing the week, or linking daily and Cloud Admin notes to the week.
---
# Weekly Planning
## Configuration
- Vault: `/Users/saje.liese/Obsidian/Tech-2/`
- Weekly folder: `Calendar/Weekly Notes/`
- Template: `Extras/Templates/Weekly Notes.md` — always read it fresh; never inline it here
- Jira task notes: `Datadog/Tasks/🎞️ {KEY} {summary}.md`
- Week tag: `#week/{ISO-YEAR}-W{ISO-WEEK}`
- Canonical filename for a new page: `{ISO-YEAR}-w{WW}-{MM-DD}.md`
## Modes
- `/weekly` and `/weekly refresh`: create the current week if absent; otherwise reconcile it.
- `/weekly close`: reconcile, then write the immutable close snapshot and carry work forward.
- `/morning` uses **Morning Integration** only; `/cloud-admin` uses **Cloud Admin Integration** only.
## 1. Resolve the Week
Compute ISO Monday and Sunday. Find a weekly file by frontmatter `type: weekly_notes` and `date_start: {Monday}`; filenames may be legacy. Refuse to create a second page for the same Monday. On every run, read the target and template fresh.
## 1.5 Agent Notes
Pick up the `#agent/weekly` notes due today (AGENTS.md **Agent Notes**), and report them.
## 2. Gather Read-only Evidence
Before changing task tags, sections, or Jira notes, gather:
1. Previous weekly close/carry-forward items.
2. Every unresolved Obsidian checkbox outside templates and agent notes (`#agent/…`), plus open standalone `[[🎞️ Task]]` notes. Do not limit discovery to this ISO week. Track each by vault-relative path and original line or note path.
3. All active Jira issues assigned to Saje across projects. Reconcile by normalized uppercase Jira key; inspect existing `Datadog/Tasks/🎞️ {KEY}*.md` before creating a new note.
4. Daily Slack Summaries from the later of Monday or the last successful refresh through today. Record missing dates; do not infer existence from daily-note embeds.
5. A Slack gap scan for missing-summary dates, DMs/direct asks, and unresolved threads involving Saje. Read full threads. Normalize permalinks by channel/message identity, ignoring host aliases and query fragments.
6. Monday–Sunday calendar load, PTO, duty weeks, and deadlines for capacity only. Do not create tasks from ordinary meetings.
Record unavailable sources. `last_planning_refresh` advances only when all required planning sources succeed; scan inclusively from the prior watermark and keep it unchanged on partial failure.
## 3. Write or Reconcile
The page tracks tasks, not outcomes: write no Outcomes section, Outcome Review, or goal proposals, and write directly without an approval step. Render a new page from the live template, or update the existing page while preserving manual prose and task state. Set source timestamps, capacity, and the successful watermark.
- New page: move the previous week's open weekly-owned checkboxes into the same sections here, and note the move in **Plan Changes** on both pages.
- New evidence goes under **New & Unplanned**: Jira issues assigned or updated since the prior watermark, Slack and DM asks, and project items that surfaced this week.
Task rules:
- One active checkbox per action. Move it between weekly sections; never copy it.
- Existing project/Obsidian checkbox: add or replace the concrete week tag on that canonical line in place. Do not create a weekly duplicate.
- Jira: create/update the standalone task note using the nearest existing Jira-note schema, then add one weekly checkbox linking to it. Reconcile status from Jira. Deduplicate by Jira key.
- Slack/DM with no existing task: create one checkbox on the weekly page linking to the canonical permalink. Deduplicate by normalized message identity.
- Include `➕ YYYY-MM-DD` on newly created checkboxes. `[?]` means waiting, `[!]` blocked/urgent, and `[-]` only cancelled. Deferred tasks remain open and lose the current week tag.
- Moving a checkbox that carries a `^block-id` to a new page: repoint every `[[<old page>#^<id>` link in the vault to the new page.

Jira and Projects format (both **Committed** and **New & Unplanned**): Saje scans these, so keep them terse.
- Checkbox line: a leading emoji, a short imperative action, its key links, then the Tasks fields (`⏳`, `📅`, priority, `➕`) and `^block-id` last, so the Tasks plugin still parses them.
- Status lives in tab-indented sub-bullets under the checkbox, each starting with an emoji: one fact per bullet, current state only. On refresh, rewrite the status bullet in place; dated history stays out of the page.
- Summaries are a bold label bullet (`- 🆕 **Since 12-14:**`) with one sub-bullet per issue or PR; lists of keys are `·`-separated links.

```markdown
- [ ] 🔥 Fix the `covm-aws-worker` staging deploy ➕ 2026-10-30 ^w50-covm-worker
	- 🔁 Still failing: 12-21 06:37 — [run](https://…)
	- 🤝 Env Accelerator owns COVM staging; close once they fix it
```
## 4. Reconcile Week Links
For every existing `Calendar/Daily Notes/YYYY-MM-DD.md` from Monday through Sunday, excluding Slack Summary files, add/repair `date: YYYY-MM-DD`, `week: "[[{weekly basename}]]"`, and one visible `**Week:** [[{weekly basename}|Weekly Plan]]` near Previous/Next navigation. Preserve unrelated frontmatter and prose.
For matching Cloud Admin notes in `Datadog/Ops/`, add/repair the same scalar `week` property and one managed `[p] [Weekly Plan](obsidian://open...)` or wikilink entry under `# Links`. Identify the Cloud Admin note by its filename/template and date range, not `type: cloud_admin` alone. Repeated runs must make no duplicate links or properties.
## 4.5 KB Refresh
`/weekly` and `/weekly refresh` only. `KB=${KB_DIR:-$HOME/Obsidian/KB}`; skip when it doesn't exist. Report `KB: not on main` and skip the rest when `git -C "$KB" branch --show-current` isn't `main`, or `KB: local changes` when `git -C "$KB" status --porcelain` isn't empty. `git -C "$KB" pull -q --ff-only` (on failure report `KB: pull failed` and skip the rest); when `git -C "$KB" rev-parse HEAD` then differs from `git -C "$KB" rev-parse origin/main`, report `KB: unpushed commits` and skip the rest. Then `python3 "$KB/scripts/kb-stale.py" --fetch`, which compares every code citation in Saje's KB with its repo's default branch and changes nothing. Its last line counts citations by kind.
- No such last line: report `KB: scan failed` with its output.
- Any `changed`, `file-changed`, `gone`, `broken` or `moved` count: fork a refresh and keep going, unless one is running: a `~/.local/state/split/kb-refresh-*.status.md` with neither a `done:` nor a `blocked:` line. Report any `blocked:` line you find; a blocked refresh doesn't stop a new one.
- None of those, and no `unchecked` count: report `KB: current`. Only `unchecked` beside ok: report `KB: incomplete scan`.
- Either way, report its `unchecked` lines.
  - Slug `kb-refresh-<YYYYMMDD>-<4 hex>`. Write `~/.local/state/split/<slug>.md` in the `split-agent` brief format with exactly these sections: title `# KB refresh: <YYYY-MM-DD>`; **Goal** "Follow `~/.pi/agent/skills/kb-refresh/SKILL.md`."; **Current state** `KB checkout:` (absolute `$KB`), `Ledger:` (absolute `~/Obsidian/Tech-2/Datadog/Projects/🧠 KB.md` when `$KB` is `~/Obsidian/KB`, else `none`), and the script's summary line; **Depends on** none; **Ownership** "You own: a clone of the KB, the commits kb-refresh pushes to the KB's `main`, and the ledger flags it adds. Don't touch: `$KB` itself beyond `git pull --ff-only`."; **Done contract** "kb-refresh's Done lines."; **Risks to check** none; **Finish** "kb-refresh step 4 pushes straight to the KB's `main`; no PR."; **Report** split-agent's status-file lines for `~/.local/state/split/<slug>.status.md`.
  - Open it with `~/.pi/agent/skills/split-agent/scripts/open-tab.sh --agent <your cli> --brief <brief> --name <slug> --folder "$KB"` and confirm it started (`split-agent` step 3). Exit 3 (no tab host): put the printed command in the report. Report the slug and its counts.
## Morning Integration
Determine whether invocation includes `scheduled-headless`.
- No weekly page, interactive: ask whether to run `/weekly`; run it only after explicit yes.
- No weekly page, scheduled: add exactly once to today's daily note: `- [!] Run /weekly to create this week's page ➕ YYYY-MM-DD`; continue morning; do not create a weekly page.
- Weekly exists: reconcile today's daily link/property; remove an open missing-week reminder; read today's generated Slack Summary and new DM/thread evidence since `last_morning_sync`; add only new actionable items under the two Slack sections. Advance `last_morning_sync` only after this pass succeeds.
## Cloud Admin Integration
Never create a weekly page. If one exists, reconcile the Cloud Admin note's managed `week` property and Weekly Plan link. This is the sole exception to Cloud Admin's append-only rule; never rewrite user tasks or prose.
## Close
Run a final reconciliation. Under **Friday Close Snapshot**, fill the counts line (Selected actions, Completed, Carried forward, Deferred, Cancelled; page and source-owned tasks both count), then write static non-checkbox linked bullets for every selected action and final state; this is historical authority after live queries change. For carry-forward, keep one active checkbox: move weekly-owned tasks to the next page when it exists, or retag source-owned tasks in place; never recreate them. Record wins, unexpected work, what slipped, and `last_weekly_close`.
## Report
Report capacity, Jira notes created/updated, tasks focused, KB refresh state, Slack/DM tasks added, links repaired, missing/unavailable sources, watermark state, and close/carry-forward results. A second unchanged run must produce no duplicate task, note, tag, property, or link.
