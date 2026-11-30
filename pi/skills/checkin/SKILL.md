---
name: checkin
description: "Workstream check-in: \"where are we?\" for the Herdr space this agent runs in. Pulls the registry note, PR stack, OpenSpec tasks, Jira, and sibling orchestrators into one status: what moved, what needs Saje, what's next."
argument-hint: "Optional workstream/space name; defaults to this agent's Herdr space"
---

# Check-in

Answer "where are we?" for one workstream from live sources, never from chat memory. The output is a status Saje reads in under a minute; she decides, you don't act.

A **workstream** is a Herdr space named `Project: workstream` (e.g. `Pooling: fallback`); loose work lives in spaces with any other name. An **orchestrator** is a top-level agent terminal in that space.

## 1. Find the workstream
- Argument given → that space name.
- Otherwise read this terminal's space: `hc get "$HC_TERMINAL_ID" --json | jq -r '.labels.where // empty'` gives `Space / Tab`; the space is the part before ` / `.
- Neither works (not in the Herdr app) → ask Saje which workstream, then stop.

## 2. Find its registry note
The registry is Obsidian frontmatter in `~/Obsidian/Tech-2/Datadog/{Projects,Tasks}/*.md`:
```yaml
project: "[[🎱 CAVM Account Pooling]]"   # Task notes: parent project
link: https://datadoghq.atlassian.net/browse/CLOUDA-6188   # Task notes: Jira
herdr:
  space: "Pooling: fallback"   # string or list; exact space name
  prefix: "Pooling"            # project-index notes only: claims every "Pooling: *" space
  openspec: dd-source/openspec/changes/<change>   # repo-relative; repos live under ~/dd/
  links: [ ... ]               # epics, docs, anything else
```
`rg -l '^herdr:' ~/Obsidian/Tech-2/Datadog/Projects ~/Obsidian/Tech-2/Datadog/Tasks`, then match `space:`. No exact match → the project note whose `prefix:` matches the space-name prefix. No note at all → say so in the output and offer the frontmatter to add; continue with PRs and agents.

## 3. Gather, in parallel
- **Note:** latest status callout, open `- [ ]` items, and Next Steps in the matched note (and its project note).
- **OpenSpec:** `~/dd/<herdr.openspec>/tasks.md`: unchecked tasks, and ticks that disagree with reality (task done but unticked, ticked but PR still open).
- **PR stack:** the space's terminals are `hc ls --json | jq -r '.terminals[] | select((.where // "") | startswith("<space> / ")) | .address'`; each one's live folder is `hc get <address> --json | jq -r '.foreground.cwd // .cwd'` (`hc ls` only has the launch folder). For each distinct worktree, get the branch and owner/repo, then run two queries (one big query 502s on dd-source): `gh pr list -R <owner/repo> --author @me --state open --limit 40 --json number,title,isDraft,headRefName,baseRefName,reviewDecision,statusCheckRollup,url` and `--state merged --limit 30 --json number,title,headRefName,baseRefName,url,mergedAt`. Walk the stack via `baseRefName`. gh's active account flips, so pin it per owner: `GH_TOKEN="$(gh auth token --user saje-liese_ddog)" gh …` for `ddoghq`/`DataDog`, `--user LieseOnLife` for `LieseOnLife`.
- **Jira:** `link:` and any Jira keys in `herdr.links` via `getJiraIssue` (status, assignee, last update).
- **Orchestrators:** the same `hc ls --json` terminals: name, `status`, and for blocked ones the question they're waiting on (`hc read <address>`, last lines).

## 4. Report
```
**<space>**: <one-sentence state of the workstream>

| PR | State | Blocker |
|---|---|---|
| #193331 pr7a | ✅ merged 11-19 | |
| #193332 pr7b | 👀 awaiting review | needs approver |

**Needs you:** <decisions, blocked orchestrators and their question, comments to answer>; or "nothing".
**Waiting on others:** <reviews, deploys, people>.
**Next:** <the single next step you'd take>.
**Drift:** <note/OpenSpec/Jira saying something PRs contradict>; omit when none.
```
Every claim traces to a source you read this run; mark anything inferred `[INFERENCE]`. Editing the note, ticking OpenSpec, or replying on PRs happens only when Saje asks after reading the check-in.
