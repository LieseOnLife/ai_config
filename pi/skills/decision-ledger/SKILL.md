---
name: decision-ledger
description: "A project's decision ledger: an Obsidian note recording every decision on the project in order, Saje's and other people's as well as the agents', each with who made it and when. Use when you make a flag or routine call (AGENTS.md Decisions), when Saje or someone else decides something (scope included), when Saje answers a flag, or when showing her what was decided."
---

# Decision ledger

A project's **decision ledger** is one Obsidian note that records every decision on the project, in the order it was made. Each line says who made the decision and when:
- **Agents:** their flag and routine calls (AGENTS.md **Decisions**).
- **Saje:** her calls, scope changes most of all.
- **Other people:** calls from a meeting, a Slack thread, or a review.

The PR description's **Decisions I made** is the reviewer's copy of an agent's calls. The ledger is the whole record.

Templates live in the vault: [[🌳 Decision Ledger]] (`Extras/Templates/🌳 Decision Ledger.md`), which `ledger.sh` fills for a new ledger, and [[🌳 Decision Log]] (`Extras/Templates/🌳 Decision Log.md`), a full write-up for a decision too big for one line. The write-up template follows the Cloud Accounts Confluence decision logs: status, reviewers, context, problem, options compared, decision, consequences.

## 1. Find the ledger
1. Find the project note the way `create-pr` Step 5.5 finds it (the Herdr space's `herdr_spaces:` entry, else a reference in context).
2. Run `~/.pi/agent/skills/decision-ledger/scripts/ledger.sh path "<project note>"`. It prints the ledger's path and creates the note from the template if it's missing. A Datadog project's ledger goes in `Datadog/Projects/Project Details/`, where the project note's Project Details table lists it without a link.
   With no project note, use `--name "<name>"` in place of the note everywhere (`path`, `add`). The name is your Herdr workstream, else the repo and branch. The ledger still goes in Obsidian, under `Datadog/Projects/Project Details/`, with an empty `project:` for Saje to link later. Say in your report that it has no project note yet.

Done when you have the ledger's path.

## 2. Record a decision
Record each decision when it's made, not when the task ends, so a crash or restart can't lose it:

```sh
L=~/.pi/agent/skills/decision-ledger/scripts/ledger.sh
"$L" add "<project note>" <kind> "<who>" "<call>"                            # made just now
"$L" add --at "2026-12-08 14:00" "<project note>" <kind> "<who>" "<call>"    # made earlier
```

The script stamps the date and time (US Eastern), and files a late or backfilled decision at its place in the timeline. Each line is an Obsidian checkbox whose status the vault's Tasks plugin marks NON_TASK, so task queries skip it.

**Kind**, with its box:

| Kind | Box | Use |
|---|---|---|
| `flag` | `[f]` | an agent's 🚩 flag, open until Saje answers |
| `routine` | `[i]` | an agent's routine call |
| `person` | `["]` | a person's decision that keeps the scope as it was |
| `scope-up` | `[u]` | a person adds scope: new work, a new requirement |
| `scope-down` | `[d]` | a person cuts scope, or drops or defers work |

**Who:**
- **An agent:** what `"$L" whoami --model <your model> --role <role>` prints, e.g. `🤖 lead (omp claude-opus-5-5 · cc8806133091 · laptop/t1q)`. It gives the harness, model, the session ID's last 12 characters (`fd cc8806133091 ~/.omp/agent/sessions` finds the session), machine and terminal. Take your model from your system prompt. The role is your slice (`pr5.1`), `lead`, or your workstream. Pass `--session` when your harness doesn't export one.
- **Saje:** `👤 Saje via <source>`.
- **Anyone else:** `👥 <name> via <source>`.
- **The source** is where the decision was made: `chat with 🤖 lead (omp … · cc8806133091)`, a meeting note `[[📣 2026-12-08 - Samra 1-1]]`, or a Slack or PR link.

**Call:**
- At most 250 characters, so the line fits in two.
- What was decided, then why, in a clause.
- An agent's flag starts with its class (📜 🔑 🛑 ⚠️ 🧱 ❓), says how to undo it, and a ❓ gives its options and a recommendation.
- End with a link: the PR, commit, note, or thread.
- A decision that needs more gets a note from the [[🌳 Decision Log]] template in `Datadog/Projects/Project Details/`, with `ledger:` and `decided_by:` filled in. The ledger line then reads `<one-line summary> ([[🌳 <title> (Decision Log)]])`.

```text
- [f] 2026-12-08 10:37 · 🤖 pr5.1 (omp claude-opus-5-5 · f383b31bfe41 · ws/t1m) · 🔑 no inline STS session policy on the hub-state role; key checks limit only what the code asks for. Undo: add one before pr5.5 wires it in ([#221670](https://github.com/ddoghq/dd-source/pull/221670))
- [d] 2026-12-08 12:16 · 👤 Saje via chat with 🤖 lead (omp claude-opus-5-5 · cc8806133091 · laptop/t1q) · no T-REX wrapper change: plan with ExecutePlan, then a normal ExecuteApply; pr1.1 is dropped
```

An agent's flag also goes under **Needs you** in its report, with a recommendation, and every agent call also goes in its PR's **Decisions I made**.

In a swarm, only the lead writes the ledger. Slices send flags to the lead as `decided:` status lines and keep routine calls in a decisions file the lead files at its done. Both carry the slice's own `whoami` and the time of the call (`swarm` skill).

On a Datadog Workspace, write to its notes-only vault copy at `~/Obsidian/Tech-2`, and `vault-ws-sync.sh` carries it to the laptop. If two machines edit the same ledger within one 5-minute sync pass, the newer copy wins and the other goes to the sync backups. That's why a swarm's ledger is written only from the laptop.

Done when every decision made in your turn, by you or told to you, has its line.

## 3. Resolve a flag
Saje can answer a flag in chat, through `whats-up`, or by changing `[f]` to `[w]` in the note herself.
1. Edit the flag's line in place: `[f]` becomes `[w]` when she keeps the call, or `[c]` when she changes it.
2. Record her answer as its own line, at the time and place she gave it: `person` when she keeps the call ("keeps the STS flag on #221670"), or `person`, `scope-up` or `scope-down` when she changes it, saying her call. Name the flag it answers. A `[w]` she set in the note herself, with no answer line naming it yet, gets one from the next agent that reads the ledger: `--at` the note's modified time, `👤 Saje via the ledger note`. Then act on her decision.

Only Saje answers a flag. An `ask` form that submitted its preselection on timeout leaves the flag `[f]`.

Done when the flag's box matches her answer and her answer has its own line.
