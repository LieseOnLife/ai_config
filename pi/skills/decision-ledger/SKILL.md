---
name: decision-ledger
description: "A project's decision ledger: an Obsidian note recording every decision on the project in order, Saje's and other people's as well as the agents', each with who made it and when. Use when you make a flag or routine call (AGENTS.md Decisions), when Saje or someone else decides something (scope included), while your flags wait on her answer, or when showing her what was decided."
---

# Decision ledger

A project's **decision ledger** is one Obsidian note that records every decision on the project, in the order it was made:
- **Agents:** their flag and routine calls (AGENTS.md **Decisions**).
- **Saje:** her calls, scope changes most of all.
- **Other people:** calls from a meeting, a Slack thread, or a review.

The PR description's **Decisions I made** is the reviewer's copy of an agent's calls. The ledger is the whole record.

It reads in two parts. **`## 🧭 Decisions`** is the summary Saje scans: one line per decision, with the kind's box, who, and what was decided. Each line's **›** jumps to its entry in **`## 🔎 Details`**, under a day heading, which holds the time (US Eastern), who in full (an agent's model, session and terminal; a person's source), links, and any detail:

```text
## 🧭 Decisions
- [f] 🤖 pr5.1: 🔑 no inline STS session policy on the hub-state role; key checks limit only what the code asks for. Undo: add one before pr5.5 wires it in [[#^d117|›]]
- [d] 👤 Saje: no T-REX wrapper change: plan with ExecutePlan, then a normal ExecuteApply; pr1.1 is dropped [[#^d118|›]]

## 🔎 Details
### 2026-12-08 Tue
- 10:37 · 🤖 pr5.1 (omp claude-opus-5-5 · f383b31bfe41 · ws/t1m) · [#221670](https://github.com/ddoghq/dd-source/pull/221670) ^d117
- 12:16 · 👤 Saje via chat with 🤖 lead (omp claude-opus-5-5 · cc8806133091 · laptop/t1q) ^d118
```

Templates live in the vault: [[🌳 Decision Ledger]] (`Extras/Templates/🌳 Decision Ledger.md`), which `ledger.sh` fills for a new ledger, and [[🌳 Decision Log]] (`Extras/Templates/🌳 Decision Log.md`), a full write-up for a decision too big for one line. The write-up template follows the Cloud Accounts Confluence decision logs: status, reviewers, context, problem, options compared, decision, consequences.

`L=~/.pi/agent/skills/decision-ledger/scripts/ledger.sh` below; `"$L" --help` lists every command.

## 1. Find the ledger
1. Find the project note the way `create-pr` Step 5.5 finds it (the Herdr space's `herdr_spaces:` entry, else a reference in context).
2. Run `"$L" path "<project note>"`. It prints the ledger's path and creates the note from the template if it's missing. A Datadog project's ledger goes in `Datadog/Projects/Project Details/`, where the project note's Project Details table lists it without a link.
   With no project note, use `--name "<name>"` in place of the note everywhere. The name is your Herdr workstream, else the repo and branch. The ledger still goes in Obsidian, under `Datadog/Projects/Project Details/`, with an empty `project:` for Saje to link later. Say in your report that it has no project note yet.

Done when you have the ledger's path.

## 2. Record a decision
Record each decision when it's made, not when the task ends, so a crash or restart can't lose it:

```sh
"$L" add "<project note>" <kind> "<who>" "<call>"                                       # made just now
"$L" add --at "2026-12-08 14:00" --details "<detail>" "<project note>" <kind> "<who>" "<call>"   # made earlier, with detail
```

The script stamps the time, files a late or backfilled decision at its place in both parts, and splits who and links between the summary and the details.

**Kind**, with its box (an Obsidian checkbox the vault's Tasks plugin marks NON_TASK, so task queries skip it):

| Kind | Box | Use |
|---|---|---|
| `flag` | `[f]` | an agent's 🚩 flag, open until Saje answers |
| `routine` | `[i]` | an agent's routine call |
| `person` | `["]` | a person's decision that keeps the scope as it was |
| `scope-up` | `[u]` | a person adds scope: new work, a new requirement |
| `scope-down` | `[d]` | a person cuts scope, or drops or defers work |

**Who** (the summary shows its first two words, `🤖 pr5.1` or `👤 Saje`; the details show it whole):
- **An agent:** what `"$L" whoami --model <your model> --role <role>` prints, e.g. `🤖 lead (omp claude-opus-5-5 · cc8806133091 · laptop/t1q)`. It gives the harness, model, the session ID's last 12 characters (`fd cc8806133091 ~/.omp/agent/sessions` finds the session), machine and terminal. Take your model from your system prompt. The role is your slice (`pr5.1`), `lead`, or a one-word name for your workstream. Pass `--session` when your harness doesn't export one.
- **Saje:** `👤 Saje via <source>`.
- **Anyone else:** `👥 <name> via <source>`.
- **The source** is where the decision was made: `chat with 🤖 lead (omp … · cc8806133091)`, a meeting note `[[📣 2026-12-08 - Samra 1-1]]`, or a Slack or PR link.

**Call**, the summary text:
- What was decided, then why, in a clause; 250 characters at most.
- An agent's flag starts with its class (📜 🔑 🛑 ⚠️ 🧱 ❓), says how to undo it, and a ❓ gives its options and a recommendation.
- End with its link in parentheses, `([#221670](…))`: the PR, commit, note, or thread. Links in parentheses move to the details entry.
- `--details` carries the rest the details should hold: the conversation it came from, the reasoning, at most 250 characters.
- A decision that needs more gets a note from the [[🌳 Decision Log]] template in `Datadog/Projects/Project Details/`, with `ledger:` and `decided_by:` filled in. The call then reads `<one-line summary> ([[🌳 <title> (Decision Log)]])`, and that link moves to the details like any other.

An agent's flag also goes under **Needs you** in its report, with a recommendation, and every agent call also goes in its PR's **Decisions I made**.

In a swarm, only the lead writes the ledger. Slices send flags to the lead as `decided:` status lines and keep routine calls in a decisions file the lead files at its done. Both carry the slice's own `whoami` and the time of the call (`swarm` skill).

On a Datadog Workspace, write to its notes-only vault copy at `~/Obsidian/Tech-2`, and `vault-ws-sync.sh` carries it to the laptop. If two machines edit the same ledger within one 5-minute sync pass, the newer copy wins and the other goes to the sync backups. That's why a swarm's ledger is written only from the laptop.

Done when every decision made in your turn, by you or told to you, has its line.

## 3. Watch for Saje's answers
Saje answers a flag in the note itself: `[f]` → `[w]` keeps the call; `[f]` → `[c]` with her answer on indented lines under it changes it. A 🤔 anywhere on the flag or its answer means she's still thinking: leave it. Her edit is the record, so leave the line as she wrote it.

While a flag of yours is open, keep a watcher running as a background job (a long timeout; start it again when the timeout ends it):

```sh
"$L" wait "<project note>" --who "🤖 <your role>"
```

It reads only the note's modified time, once a minute, and costs no tokens. When the note holds an answer you haven't handled and has been unchanged for 2 minutes (she's done typing), it prints the answers and exits, which wakes you. On a workspace the 2 minutes count up to the last vault sync pass (every 5 minutes while the laptop is awake), so an answer takes up to about 8 minutes to arrive. A swarm lead leaves out `--who`, to get every flag in the ledger, and leaves it out of `answers` and `handled` too: each `--who` keeps its own list of handled answers.

On each answer:
1. Act on it: `[w]` means carry on as you are; `[c]` means do what her answer says, and record any new call it leads you to as its own line.
2. `"$L" handled "<project note>" --who "🤖 <your role>" <id>…`, with the ids `wait` printed (`d042`), so it skips them next time. Then start `wait` again while you have open flags.

Starting work on a project, run `"$L" answers "<project note>" --who "🤖 <your role>"` once: answers to flags a previous agent in your role raised are now yours. Exit 3 means Saje may still be typing: run `wait` instead. An answer to an agent that has ended and had no successor waits there for the next one; the swarm lead picks up its slices'.

When Saje answers somewhere else (in chat, or relayed by `whats-up`), record it under its flag: `"$L" answer "<project note>" <id> keep|change "<where>" ["<her answer>"]`, which sets the box and adds her answer as an indented line with the time. Only Saje answers a flag. An `ask` form that submitted its preselection on timeout leaves the flag `[f]`.

Done when every answered flag of yours is acted on and handled, and `wait` is running for the ones still open.
