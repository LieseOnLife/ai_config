---
name: whats-up
description: "Check in on a swarm's lead: \"what's up\", \"what does the swarm need from me\". Shows the decisions, merges and reviews waiting on Saje, then relays her answers to the lead."
argument-hint: "Optional: the swarm's feature slug (a board in ~/.local/state/swarms/). Defaults to this workstream's swarm"
---

# What's up: check in on a swarm

Saje is checking in on a swarm (`swarm` skill): show her everything waiting on her decision on one screen, then carry her answers to the lead. The **lead** is the swarm's orchestrator agent; the **board** `~/.local/state/swarms/<feature>.md` is its plan and log, written only by the lead. Every item comes from a source read this run, never from chat memory. Boards live on the laptop, so this runs there; anywhere else, tell her to ask from a laptop Herdr tab.

## 1. Find the swarm and its lead
- **Board:** the argument's `~/.local/state/swarms/<arg>.md`. Otherwise the one whose `Lead:` line names this terminal's workstream, or the workstream this one nests under (a `…: 🐝Swarm: <PR>` space belongs to the swarm of the workstream it starts with). The space is the part of `hc get "$HC_TERMINAL_ID" --json | jq -r '.labels.where'` before ` / `. A single board: that one. No match or several: list each board (feature, lead, running/held/done counts) and ask which.
- **Ledger:** the path on the board's `Ledger:` line (`decision-ledger` skill). A board without one: `~/.pi/agent/skills/decision-ledger/scripts/ledger.sh path "<project note>"` for the note whose `herdr_spaces:` lists the swarm's workstream (`create-pr` Step 5.5); with no such note, there's no ledger and the board's `## Log` is the record.
- **Lead:** the terminal address on the `Lead:` line. A board that names only a workstream there: among the agents whose `.where` starts with `<workstream> / ` (`hc ls --json`), the one whose `hc get <address> --json | jq -r .title` names the feature, other than yourself. Still ambiguous: name the candidates and go on without the lead's screen.
- **You are the lead** when `$HC_TERMINAL_ID` is that address or you wrote this board: answer from your own board, and apply her answers yourself in step 4.

## 2. Gather, in parallel
- **Ledger:** first copy it to `~/.local/state/swarms/<feature>.reading.md` and read only that copy, so a line the lead adds meanwhile waits for the next check-in instead of being skipped. Read its `## 🧭 Decisions` summary; a line's time and full who are in its `## 🔎 Details` entry, the line ending `^<id>` its `›` link names. Every open flag (a line starting `- [f]`) is an item; a ❓ flag is a question, any other flag a call to keep or change. Flags she already answered in the note that the lead hasn't acted on, `~/.pi/agent/skills/decision-ledger/scripts/ledger.sh answers <ledger>`, go under **Answered, not picked up yet**. Lines that aren't in the last check-in's copy, `~/.local/state/swarms/<feature>.seen.md` (`grep -Fxv -f <feature>.seen.md <feature>.reading.md`; every line on a first check-in), and aren't open flags or her own answers (`[w]`, `[c]`) are "decided since your last check-in": the agents' calls, and people's decisions an agent recorded. A late-filed decision lands at its time in the middle of the ledger, which is why this compares lines and not positions.
- **Board:** the `## Needs you` lines (logins, signing, capacity), and Status cells waiting on Saje (`Saje:`, `on hold`, `held` for her). With no ledger, also the `## Log`: questions raised to Saje that no later entry answers, and the lead's calls ("Decided:", "chose", "I approved") past the entry count in `~/.local/state/swarms/<feature>.seen` (all of them on a first check-in). A later entry that answers a question overrides a Status cell that still says it waits.
- **Calls left only in PR descriptions:** `~/.pi/agent/skills/decision-ledger/scripts/pr-decisions.sh --as saje-liese_ddog <repo> <N>...` over every PR the board's Status cells name, per repo as below. A bullet that is a flag by AGENTS.md **Decisions** (it departs from the spec, widens access, overrides a review finding, accepts a risk, is hard to undo, or asks Saje or the plan owner something) and has no ledger line is an item, marked "only in #N".
- **Questions the lead hasn't picked up:** each line of `~/.local/state/swarms/<feature>.watch` is `<target> <status file> <handled> [<condition>]`; read the status-file lines past `<handled>`. Read them as `watch.sh` does: `cat` on the laptop, `hc exec --on <machine> --timeout 30 sh -c 'cat "$1"' _ <file>` for a `<machine>/tN` target. A new `blocked:` line is an item, and so is a new `decided:` line: a slice's flag the lead hasn't filed yet.
- **Live state:** `hc get <address> --json` for the lead and every watch-file target: `.status.state` and `.labels["workstreams.glance"]` (a working agent often has no glance). For a `blocked` state or a 🅿️ or ❓ glance, the last 15 lines of `hc read <address>`; the dialog or question there is an item.
- **PRs waiting on her:** each open PR the board's Status cells name. `#N` is in the repo the row works in: `ddoghq/dd-source` unless the row names another (a cloud-inventory row's `#N` is `ddoghq/cloud-inventory`). Look each up with `~/.pi/agent/skills/wtf/scripts/gh-as.sh saje-liese_ddog pr view <N> -R <repo> --json state,reviewDecision,mergeStateStatus,url`. Approved: hers to merge. Unapproved and the row's Lane isn't `auto`: hers to review. Unresolved review threads whose last comment isn't hers (the query in `wtf` step 3): hers to answer. Skip merged ones.
- **Logins:** `~/.pi/agent/scripts/away-check.sh` when a terminal is unreachable or the Log says the lead parked on a login; its ✗ lines are items.

Done when every source is read, or named in the report as unreadable with the reason.

## 3. Report
One entry per decision, even when several sources show it, ordered by how many slices it holds. Say what a board label is the first time you use it ("pr4.2, the move activities").

```
**<feature>** · lead <address>: <glance, or its state> · <n> running · <n> held · <n> done

**Decide**
1. <the question in one plain line>. Holds <slices>. (a) … (b) …. Lead recommends (a): <why>.
2. …

**Merge or review:** <PR link, slice, what landing it unlocks>
**Decided since your last check-in** (reply to override): <one line each: the call, who, when>
**Answered, not picked up yet:** <one line each: the flag and her answer; the lead's ledger watcher acts on it within a few minutes of her last edit>
**Stuck:** <dialogs, unreachable terminals, broken logins, each with its fix>
```

Leave out a section with nothing in it; with nothing to decide, the header line ends with "nothing needs you". Mark inferred claims `[INFERENCE]`. Link the ledger note under the header line. Then move the `.reading.md` copy you read to `~/.local/state/swarms/<feature>.seen.md`, or with no ledger, write the board's Log entry count to `~/.local/state/swarms/<feature>.seen`.

## 4. Carry her answers
She answers by number ("1a, 2 wait, 3 b but keep the tftest").
- **You are the lead:** apply each answer as `swarm` step 1 describes for the ledger.
- **Otherwise:** send every answer to the lead in one message, `hc send <lead> "Saje decided (via whats-up): 1 <question>: <answer>; 2 …"`, quoting each question so the lead can match it. The board and the slices stay the lead's. It arrived when `hc send` exits 0 and `hc read <lead> | tail -n 30` shows it.
- **The lead can't take it** (no lead found, gone, or `blocked` on a dialog, where `hc send` refuses): leave the board and slices alone, and give Saje the message to paste into the lead once she's cleared it, or ask which terminal leads the swarm.
- Merging and anything that reaches a person stays hers: give her the PR link or the draft, never the action.
