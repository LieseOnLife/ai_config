---
name: whats-up
description: "Check in on a swarm's lead: \"what's up\", \"what does the swarm need from me\". Lists the decisions waiting on Saje with options and the lead's pick, PRs to merge or review, and the calls the lead made since the last check-in, then relays her answers to the lead."
argument-hint: "Optional: the swarm's feature slug (a board in ~/.local/state/swarms/). Defaults to this workstream's swarm"
---

# What's up: check in on a swarm

Saje is checking in on a swarm (`swarm` skill): show her everything waiting on her decision on one screen, then carry her answers to the lead. The **lead** is the swarm's orchestrator agent; the **board** `~/.local/state/swarms/<feature>.md` is its plan and log, written only by the lead. Every item comes from a source read this run, never from chat memory. Boards live on the laptop, so this runs there; anywhere else, tell her to ask from a laptop Herdr tab.

## 1. Find the swarm and its lead
- **Board:** the argument's `~/.local/state/swarms/<arg>.md`. Otherwise the one whose `Lead:` line names this terminal's workstream, or the workstream this one nests under (a `…: 🐝Swarm: <PR>` space belongs to the swarm of the workstream it starts with). The space is the part of `hc get "$HC_TERMINAL_ID" --json | jq -r '.labels.where'` before ` / `. A single board: that one. No match or several: list each board (feature, lead, running/held/done counts) and ask which.
- **Lead:** the terminal address on the `Lead:` line. A board that names only a workstream there: among the agents whose `.where` starts with `<workstream> / ` (`hc ls --json`), the one whose `hc get <address> --json | jq -r .title` names the feature, other than yourself. Still ambiguous: name the candidates and go on without the lead's screen.
- **You are the lead** when `$HC_TERMINAL_ID` is that address or you wrote this board: answer from your own board, and apply her answers yourself in step 4.

## 2. Gather, in parallel
- **Board:** the `## Needs you` lines; Status cells waiting on Saje (`Saje:`, `on hold`, `held` for her); and the `## Log` entries past the count in `~/.local/state/swarms/<feature>.seen` (every entry on a first check-in). From those entries keep the calls the lead made (`Decided:`, "chose") and questions raised to Saje that no later entry answers. Older boards lack `## Needs you`; for them the Status cells and the Log are the whole list.
- **Questions the lead hasn't picked up:** for each `<target> <status file> <handled>` line of `~/.local/state/swarms/<feature>.watch`, the status-file lines past `<handled>`. Read them as `watch.sh` does: `cat` on the laptop, `hc exec --on <machine> --timeout 30 sh -c 'cat "$1"' _ <file>` for a `<machine>/tN` target. A new `blocked:` line is an item.
- **Live state:** `hc get <address> --json` for the lead and every watch-file target: `.status` and `.labels["workstreams.glance"]`. For a `blocked` status or a 🅿️ or ❓ glance, the last 15 lines of `hc read <address>`; the dialog or question there is an item.
- **PRs waiting on her:** each open PR the board's Status cells name: a bare `#N` is `ddoghq/dd-source`, `cloud-inventory#N` is `ddoghq/cloud-inventory`. Look each up with `~/.pi/agent/skills/wtf/scripts/gh-as.sh saje-liese_ddog pr view <N> -R <repo> --json state,reviewDecision,mergeStateStatus,url`. Approved: hers to merge. Human lane and unapproved: hers to review. Unresolved review threads whose last comment isn't hers (the query in `wtf` step 3): hers to answer. Skip merged ones.
- **Logins:** `~/.pi/agent/scripts/away-check.sh` when a terminal is unreachable or the Log says the lead parked on a login; its ✗ lines are items.

Done when every source is read, or named in the report as unreadable with the reason.

## 3. Report
One entry per decision, even when several sources show it, ordered by how many slices it holds. Say what a board label is the first time you use it ("pr4.2, the move activities").

```
**<feature>** · lead <address>: <glance> · <n> running · <n> held · <n> done

**Decide**
1. <the question in one plain line>. Holds <slices>. (a) … (b) …. Lead recommends (a): <why>.
2. …

**Merge or review:** <PR link, slice, what landing it unlocks>
**The lead decided since your last check-in** (reply to override): <one line each>
**Stuck:** <dialogs, unreachable terminals, broken logins, each with its fix>
```

Leave out a section with nothing in it; with nothing to decide, the header line ends with "nothing needs you". Mark inferred claims `[INFERENCE]`. Then write the board's current Log entry count to `~/.local/state/swarms/<feature>.seen`.

## 4. Carry her answers
She answers by number ("1a, 2 wait, 3 b but keep the tftest").
- **You are the lead:** remove the answered `## Needs you` lines, log each as `Saje decided: …`, and tell the slices it affects with `hc send`.
- **Otherwise:** send every answer to the lead in one message, `hc send <lead> "Saje decided (via whats-up): 1 <question>: <answer>; 2 …"`, quoting each question so the lead can match it. The board and the slices stay the lead's. Check `hc read <lead> | tail` shows the message arrived.
- Merging and anything that reaches a person stays hers: give her the PR link or the draft, never the action.
