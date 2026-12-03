---
name: wtf
description: "Status of Saje's open work: \"where are we?\", \"wtf is going on\", \"what's open\", \"what needs me\". By default, this agent's workstream (its Herdr space): note, PR stack, OpenSpec, Jira, agents. Asked across agents (\"all\", \"everything\"): every agent on every machine, sorted into stalled, needs Saje, working, safe to close."
argument-hint: "Optional: a workstream/space name, or \"all\" for every agent. Defaults to this agent's Herdr space"
---

# wtf: status check

Answer "where are we?" from live sources, never from chat memory. The output is a status Saje reads in under a minute; she decides, you don't act.

A **workstream** is a Herdr space named `Project: workstream` (e.g. `Pooling: fallback`); loose work lives in spaces with any other name. An **orchestrator** is a top-level agent terminal in that space.

**This workstream or everything?** By default, the workstream of the agent she's talking to, even for "wtf is going on" or "what's open": steps 1–4. Only "all", "everything", "across agents", or "every agent" → **Everything** (the section below).

## 1. Find the workstream
- Argument given → that space name.
- Otherwise read this terminal's space: `hc get "$HC_TERMINAL_ID" --json | jq -r '.labels.where // empty'` gives `Space / Tab`; the space is the part before ` / `.
- Neither works (not in the Herdr app) → run **Everything** instead.

## 2. Find its registry note
The registry is flat, typed Obsidian properties on any note in the `~/Obsidian/Tech-2` vault: project and task notes, Topics, FAFO notes, anything (Obsidian properties are text or lists, never maps). Many workstreams have no note at all; for those, the space name's `Project:` prefix is the only grouping.
```yaml
project: "[[🎱 CAVM Account Pooling]]"   # Task notes: parent project
link: https://datadoghq.atlassian.net/browse/CLOUDA-6188   # Task notes: Jira (project notes may use a list)
herdr_spaces:                # List: exact Herdr space names this note owns
  - "Pooling: fallback"
herdr_prefix: Pooling        # Text, project-index notes only: claims every "Pooling: *" space
herdr_openspec: dd-source/domains/compute/libs/go/cavm/openspec/changes/<change>   # Text, relative to ~/dd/
herdr_links:                 # List: epics, docs, anything else
  - https://…
```
`rg -l --glob '!.obsidian' --glob '!.trash' '^herdr_(spaces|prefix):' ~/Obsidian/Tech-2`, then match the space against `herdr_spaces`. No exact match → the project note whose `herdr_prefix` matches the space-name prefix. No note at all → say so in one line and carry on with PRs and agents; offer the properties only if a fitting note obviously exists.

## 3. Gather, in parallel
- **Note:** latest status callout, open `- [ ]` items, and Next Steps in the matched note (and its project note).
- **OpenSpec:** `~/dd/<herdr_openspec>/tasks.md`: unchecked tasks, and ticks that disagree with reality (task done but unticked, ticked but PR still open).
- **PR stack:** the space's terminals are `hc ls --json | jq -r '.terminals[] | select((.where // "") | startswith("<space> / ")) | .address'`; each one's live folder is `hc get <address> --json | jq -r '.foreground.cwd // .cwd'` (`hc ls` only has the launch folder). For each distinct worktree, get the branch and owner/repo, then run two queries (one big query 502s on dd-source): `gh pr list -R <owner/repo> --author @me --state open --limit 40 --json number,title,isDraft,headRefName,baseRefName,reviewDecision,statusCheckRollup,url` and `--state merged --limit 30 --json number,title,headRefName,baseRefName,url,mergedAt`. Walk the stack via `baseRefName`. gh's active account flips, so pin it per owner with this skill's `scripts/gh-as.sh <user> <gh args…>`: `saje-liese_ddog` for `ddoghq`/`DataDog`, `LieseOnLife` for `LieseOnLife`. Never write `GH_TOKEN="$(gh auth token …)"` in a command: the harness prints it expanded.
- **Review threads:** for each open PR in the stack, `gh api graphql -f query='query($o:String!,$r:String!,$n:Int!){repository(owner:$o,name:$r){pullRequest(number:$n){reviewThreads(first:100){nodes{isResolved path comments(last:1){nodes{author{login} body url}}}}}}}' -f o=<owner> -f r=<repo> -F n=<number>` (through `gh-as.sh`, same account). An unresolved thread whose last comment isn't Saje's is a comment to answer: it goes under **Needs you** with its URL, even when the PR otherwise reads "awaiting review".
- **Jira:** `link:` and any Jira keys in `herdr_links` via `getJiraIssue` (status, assignee, last update).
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
Every claim traces to a source you read this run; mark anything inferred `[INFERENCE]`. Editing the note, ticking OpenSpec, or replying on PRs happens only when Saje asks after reading the status.

## Everything
Every agent Saje has open, on every machine, in one table. Skip steps 1–4.

1. **List terminals.** `hc ls --json` on the laptop lists every machine; remote ones appear as `ws/tN`. Keep `state == "live"`.
2. **Read each one.** `hc get <address> --json` gives `.labels.where` (`Space / Tab`), `.labels["workstreams.glance"]` (the agent's status line), `.foreground.name` (what's running), and `.status.state`.
3. **Name what blocks it.** For `blocked`, or a `❓` status line too short to act on, read the screen: `hc read <address>` (last ~15 lines). An open dialog, a permission prompt, or a question is the blocker; quote it.
4. **Logins.** Run `~/.pi/agent/scripts/away-check.sh` and keep its `✗` lines (broken logins, lost turns, stale background jobs).
5. **Sort** each terminal into one bucket:
   - **Stalled:** waiting on a dialog or prompt nobody will answer (e.g. a guard extension's menu), or `blocked` for over an hour.
   - **Needs you:** a `❓` question, `🅿️` parked, or `✅ done` with `needs you: n > 0`.
   - **Waiting on others:** reviews, CI, or deploys the status line names.
   - **Working:** `working`, including this session.
   - **Safe to close:** `✅ done` with nothing needing her, `idle` agents whose work another agent took over, and bare shells (`zsh`) with nothing running.

Report:
```
<N> terminals, <M> agents: <one sentence on what needs her most>.

**Stalled:** <terminal, space, what it's stuck on, the fix>; omit when none.

**Needs you**
| Where | Terminal | What it's waiting on |
|---|---|---|

**Waiting on others:** <…> · **Working:** <…> · **Safe to close:** <…>
**Broken:** <away-check ✗ lines>; omit when none.
```
End by asking which to take first. Closing terminals, answering agents, or fixing stalls happens only when she says so.
