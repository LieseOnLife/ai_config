---
name: swarm
description: "Run one feature project as several agents at once: \"swarm this\", \"split this feature across agents\", \"run these slices in parallel\". Plan slices with dependencies, hand each to its own agent on the laptop or a workspace, start dependent slices when their upstream is graded, sweep the whole feature with code-janitor, and grade it."
---

# Swarm

You are the **lead**: you plan a feature's slices, hand each to its own agent, unlock slices as their upstreams finish, and grade the assembled feature. Slice agents write the code and own their branches for the whole swarm. You own the board and the coordination.

The lead runs on the laptop, inside Herdr: `herdr-app`, `workspaces` and `hc exec --on <workspace>` exist only there. Started anywhere else (on a workspace, or outside Herdr), stop and tell Saje to start the lead in a laptop Herdr tab.

## 1. Plan the board
If you are also the project's orchestrator, follow the `orchestrator` skill, including its receiving-work, marking and resume rules.

Slice the feature with the `stacked-prs` skill, then write the **board** at `~/.local/state/swarms/<feature>.md` (you are its only writer): the PR-stack table plus what a slice agent needs.

```markdown
# <feature>
Lead: <your $HC_TERMINAL_ID> in <your workstream>
Ledger: <the path `ledger.sh path` prints for the feature's project note (`decision-ledger` skill)>
Cap: 4 per workspace
Workspaces: ws, ws2, ws3
```

| PR | Purpose (one behavior) | Est. diff | Depends on | Interface it provides | Lane | Machine | Workstream | Target | Status |
|---|---|---|---|---|---|---|---|---|---|
| pr1.1 | … | ~250 | — | `pool.Reserve(ctx, req) (Lease, error)` in `libs/go/cavm/pool/reserve.go` | auto | pool | `Pooling: AWS Org Transfer: 🐝Swarm: pr1.1` | | waiting |

- **Depends on:** at most one upstream slice; its branch is the new slice's base. Stacks are chains or trees off `main`. Work that needs two unmerged stacks waits until one of them merges.
- **Interface it provides:** what downstream slices may rely on: names, signatures, file paths, API shapes, precise enough for a downstream brief to quote.
- **Lane:** as in `stacked-prs`, where the repo has the auto lane; otherwise leave it blank. The lane also picks the slice's model at handoff (step 2).
- **Machine:** `pool` by default; `laptop` only for prod access, Saje's laptop-only logins, or her Obsidian vaults. Pick the workspace at handoff (step 2), not in the plan.
- **Workstream:** `<Project>: <feature>: 🐝Swarm: <PR>`, so every slice nests under the feature's one 🐝Swarm workstream in the sidebar. The AWS Org Transfer swarm, for example:
  ```
  Pooling: AWS Org Transfer                    the feature; the lead runs here
    Pooling: AWS Org Transfer: 🐝Swarm           one space, a shell tab
      Pooling: AWS Org Transfer: 🐝Swarm: pr1.1  a slice agent
      Pooling: AWS Org Transfer: 🐝Swarm: ci1    a slice agent
  ```
- **Status:** waiting, ready, running, unreachable, done, parked, or held (waiting on a parked or unreachable upstream).
- **Stack cap:** each stack keeps the AGENTS.md cap (4 PRs Saje hasn't reviewed, 8 when she asked for small auto-reviewable PRs). A bigger feature becomes several stacks off `main`; say so in the plan.

The board names its lead and its ledger, so the `whats-up` skill can show Saje from any tab what waits on her:

- The `Cap` in the header is configurable per board. Set `Workspaces` to Saje's assigned machines when she names them; otherwise use `ws, ws2, ws3`. Use only those listed throughout the swarm.
- **Decisions go in the project's decision ledger** (`decision-ledger` skill), and for this swarm you are its only writer. Each call you make gets a `routine` line, or a `flag` line when AGENTS.md **Decisions** makes it a flag, with your own `whoami` as who. Each open question only Saje can answer gets a `flag` line with the asking slice's `whoami`: `❓ <question> · holds <slices> · (a) … (b) … · recommend <x>: <why>`. Each decision Saje or someone else makes along the way gets a `person`, `scope-up` or `scope-down` line, with where it was made. She answers flags in the note itself (`decision-ledger` step 3), which your ledger watcher (step 3) reports. An answer in your chat or relayed as `Saje decided (via whats-up): …` you record under its flag with `ledger.sh answer`. Act on each answer, then mark it `handled`: a slice's answer goes to the slice with `hc send` while it's live, and you carry it out yourself when it has ended. Resume live parked agents with `hc send` and the watch file; put confirmed-ended slices back to `ready`. Their held dependents return to `waiting`. An answer that changes one of your calls goes to every slice that call reached.
- A `## Needs you` section for what blocks slices but isn't a decision (a broken login or signing, a capacity park), as `- <ISO time> · holds <slices> · <what> · fix: <the fix>`.
- A `## Log` section for events: handoffs, outages, restacks.

Write the feature's own done contract (`done-contract` skill, slug `<feature>`). Its rows cover the whole feature: every slice PR graded PASS at its current head, the janitor pass (step 5) finished with an outcome in its report for every routed slice, the end-to-end check that proves the assembled feature works (run at each stack's tip), and every stack verified clean.

Run the advisor planning gate on the board.

Done when every slice's planning columns are filled, the feature contract is all FAIL, and the advisor's findings are folded in. Fill Target and the chosen workspace at handoff.

## 2. Hand off ready slices
Before the first handoff, make the 🐝Swarm space on the laptop. The sidebar nests a space only under a space that exists, so keep it open while any slice runs:

```sh
n="<Project>: <feature>: 🐝Swarm"
herdr-app ls | jq -e --arg n "$n" 'any(.spaces[]; .name == $n)' >/dev/null \
  || herdr-app do space.new "$(jq -nc --arg n "$n" '{name: $n, folder: env.HOME, machine: "", focus: false}')"
```

For each `pool` slice, choose at handoff from the board's `Workspaces`:

1. List the eligible workspaces: leave out those under or awaiting recovery (step 3) and those whose wake reported broken signing (exit 3) until Saje fixes it; put the printed fix under `## Needs you`. A paused workspace stays eligible even if Herdr reports it unreachable.
2. Run `~/.pi/agent/skills/split-agent/scripts/pick-workspace.sh --reserve <feature>-<slice> --machines <eligible, board order> --cap <board cap>`. It counts live agents per workspace from `hc ls --json` (all swarms, orchestrators and remote subagents, plus slots other leads have reserved), picks the fewest, breaks ties by 1-minute load then your order, and wakes a paused workspace only when no running one has room. It prints the workspace; release the slot with `--release <feature>-<slice>` once the slice's terminal is live. Exit 4 means capped; exit 3 prints a signing fix (record it as above, drop that workspace, run it again); exit 2, or any other wake or SSH failure, goes to step 3.

When capped, first close this swarm's done spaces if allowed (step 4). Otherwise leave slices `ready` and run one async capacity watcher over `hc ls --json` with a 10-minute timeout. If it times out, no workspace is eligible, or nothing running can free a slot, the laptop is the backup: hand the next waiting slice to `laptop` (one laptop slice at a time, so Saje's machine stays usable), note it in the ledger, and park the rest under `## Needs you`. When capacity returns, set parked slices back to `ready`. Laptop slices do not use the workspace cap.

For example, if all three workspaces are assigned, `ws` has 4 live agents, `ws2` has 2, and `ws3` is paused with a board estimate of 0, wake `ws3` and refresh its count before choosing. When all three have 4, wait only while a slot can open; otherwise hand the next slice to the laptop and park the rest.

For each ready slice, use the `split-agent` skill: `--new-space "<Project>: <feature>: 🐝Swarm: <PR>"`, and for workspace slices `--machine <name>`, with the worktree made first on top of the upstream's branch (split-agent step 2). For a restarted slice or continuation, reuse its existing branch and worktree on the original machine; wait for a slot there.

For omp or pi slices, pass `--model` by lane: auto → `ai-gw-openai/openai/gpt-6.1-terra:high`; human or blank → `ai-gw-anthropic-200k/anthropic/claude-opus-5-5:high`. For omp slices also pass `--config '~/.omp/agent/swarm-slice.yml'`, quoted so `~` expands on the slice's machine: it compacts at 120k tokens and lets the slice manage its own context (a notebook it keeps with `context_notes`, rollover with `new_context`, search over its raw history), so it doesn't keep re-reading a huge context, which was most of a slice's cost on the 1M-context default. The overlay loads only for slice agents. A claude or codex lead leaves both flags out. A Terra slice whose done contract fails grading twice continues on the Opus model, on the same branch and worktree; give it a `routine` ledger line. The brief:

- **Depends on:** the upstream slice's branch and its interface, quoted from the board.
- **Ownership:** this slice's branch and PR: it pushes every commit there, including restacks and review fixes while active. If retired, a continuation of this slice takes later work on the same branch. Other slices belong to their agents; the board belongs to the lead.
- **Done contract:** the slice's criteria. Done means a graded PASS at the PR's current head, with the graded table in the PR description.
- **Report:** status-file lines only, for the lead: `started`, `resumed`, `done: <PR URL>`, `blocked: <question>`, and `decided: <class> · <the call> · <PR or path> · <who>` for each flag call (AGENTS.md **Decisions**), written when the call is made, with the work going on. `<who>` is what `~/.pi/agent/skills/decision-ledger/scripts/ledger.sh whoami --model <your model> --role <slice>` prints, and `blocked:` lines end with it too. Each routine call goes, as it's made, on its own line in the decisions file beside the status file (`<slug>.decisions.md` in place of `<slug>.status.md`): `<ISO time> · <the call> · <PR or path> · <who>`, so the lead can file it at the time it was made without being woken. Both kinds also go in the PR's **Decisions I made**. Leave out split-agent's ping line and any message to Saje: the lead decides what reaches her.

When the tab opens, write its chosen machine and target in the board, mark it running, and add it to the watch file (step 3) with 0 handled lines.

Done when every ready slice has started, is waiting on the bounded capacity watcher, or is parked. Go to step 3 while slices run or recovery is in progress.

## 3. Wait without polling
The watch file `~/.local/state/swarms/<feature>.watch` has one line per running slice: `<target> <status file> <lines handled> [<condition handled>]`, with the status file's absolute path on its machine (`/home/bits/.local/state/split/<slug>.status.md` on a workspace). Run the watcher as one async job with a long timeout, and end your turn; its exit starts your next one. While the ledger has an open flag, also run its watcher as a second async job; whichever exits first starts your next turn, and you restart the one that exited.

```sh
~/.pi/agent/skills/swarm/scripts/watch.sh ~/.local/state/swarms/<feature>.watch 60
~/.pi/agent/skills/decision-ledger/scripts/ledger.sh wait "<the board's Ledger: path>"
```

The ledger watcher prints the flags Saje answered in the note (`<id> [w|c] <line>`, her answer indented under it): handle them as step 1 says.

`watch.sh` prints one event and exits:

- **`new <target> lines=<n>: …`** with a `blocked:` line: answer an interface or scope question from the board with `hc send -- <target> "$msg"`, building `msg` with a single-quoted heredoc or fixed format, never pasting source text into the shell command; give the answer a `routine` ledger line. If the answer changes an interface, update the board and tell every slice that relies on it. A question only Saje can answer: the slice parks, its dependents are held, and the question goes in the ledger as a `flag` line (class ❓) and under **Needs you** in your report.
- **`new … decided: …`:** file it as a `flag` ledger line, with the slice's who and `--at` the line's time. The slice keeps working; answer it only when the call breaks the board's interfaces.
- **`new … resumed`:** the slice restarted after a pause and picked up where it was; nothing to do.
- **`new … done: <PR URL>`:** check the PR yourself before believing it: `gh pr view <PR> --json state,headRefOid,body` shows `VERDICT: PASS` graded at the current `headRefOid` with no FAIL, REJECTED or UNVERIFIED rows, and `gh pr checks <PR>` passes everything except human-approval gates (`devflow/mergegate`). Then file its calls: each line of its decisions file (read it as `watch.sh` reads status files) as a `routine` ledger line with `--at` its time, skipping lines already filed; then run `~/.pi/agent/skills/decision-ledger/scripts/pr-decisions.sh --as saje-liese_ddog <owner/repo> <n>` and file each PR-description call that neither file holds, as a `flag` or `routine` line at the PR's `createdAt`. Then mark it done and go to step 4. Anything less: send it back with the open items.
- **`gone <target>`:** hc says the slice's terminal ended. Read its last screen (`hc read <target>`) and file its decisions file's unfiled lines, then hand the slice off again or park it.
- **`unreachable <target>`:** check `hc machine ls` and SSH (`hc exec --on <machine> --timeout 30 true`); a missing terminal on a reachable machine is `gone`. Otherwise mark its running slices `unreachable`, hold their dependents, remove them from the watch file while keeping their handled counts, and exclude the workspace from handoffs. Recover it below, including when handoff detects the failure.
- **`blocked <target>: …`:** it waits on a dialog or shows 🅿️ without a status line. Read its screen and answer, or park it.

For every slice blocked on a question only Saje can answer, end its **Needs you** report line and its ledger line with a Markdown link: `[<slice> (<target>)](herdr://agent/<target>)`, using the laptop or machine-qualified target from the board. If she asks to be taken to an agent, run `herdr-app do agent.focus '{"terminal":"<target>"}'`.

After each event, set that slice's handled lines to `<n>` (or its condition to `gone` or `blocked`; back to `-` once it moves on), remove done or parked slices, and restart the watcher while any slice is running.

For an unreachable workspace, follow AGENTS.md's **Workspaces are agent-managed** rule. Run one async recovery job: wait up to 10 minutes for it to answer. If still down, look up its `host` in `hc machine ls --json` (`.machines[]` matches by `name`) and check `workspaces list`: if PAUSED, run split-agent's `wake.sh <machine>`; otherwise run `workspaces restart --container-only <host>`, then a full `workspaces restart <host>` if needed. Name killed agents in the report.

On recovery, inspect the old targets: set live slices `running` and re-add them to the watch file with condition `-` and their handled counts; set confirmed-killed slices to `ready`. Return their held dependents to `waiting`. Never duplicate an unconfirmed agent: a slice whose agent can't be confirmed live or ended is parked with a `## Needs you` line. If recovery fails, keep the workspace excluded, park its slices, and add a `## Needs you` line.

## 4. Unlock dependents and keep the stacks clean
- A slice whose upstream is done becomes ready. After each event that frees a slot, hand off ready slices (step 2), on top of their upstream's branch.
  - When capped, or at the end, close a done slice's space only if the sidebar already remembers that exact workstream (the check below fails on a sidebar that doesn't keep workstreams, or one that hasn't drawn this row yet) and all its tabs belong to that slice. Otherwise leave it open, count its live agent, and say so in the report. Set `$name` and `$machine` (empty for laptop); the ID lookup needs exactly one nonempty match:
    ```sh
    key=$(jq -nc --arg n "$name" --arg m "$machine" '[(if $m == "" then null else $m end), $n]') &&
      jq -e --arg k "$key" '.["workstreams.known"][$k] != null' ~/.config/herdr-app/shared.json >/dev/null &&
      id=$(herdr-app ls | jq -er --arg n "$name" --arg m "$machine" '[.spaces[] | select(.name == $n and (.machine // "") == $m) | .id] | select(length == 1) | .[0] | strings | select(length > 0)') &&
      herdr-app do space.close "$(jq -nc --arg id "$id" '{id: $id, confirmed: true}')"
    ```
    Confirm with `hc ls --json` that its terminal ended before counting the slot free; until then, or if the machine is unreachable, keep it ineligible for handoffs.
  - Once a slice's space is closed and its terminal confirmed ended, delete its workstream too, so the sidebar drops it (Saje, 2026-12-15): `herdr-workstreams delete "<full space name>"`, adding `--machine <machine>` for a workspace. Close the `🐝Swarm` space and delete its workstream only at the end (step 6), when no slice is waiting, ready, running, parked or held: step 2 makes it only before the first handoff. Delete only workstreams this swarm created, and never a parent that still has descendants. If `herdr-workstreams delete` isn't available yet (an unknown-command exit), tell her and leave the workstream.
- Restacks follow the `stacked-prs` rules, bottom-up, and each slice's agent does its part: tell it to merge its new parent, wait for it to re-grade at its new head, then go to its child. You check each pair with `git merge-base --is-ancestor` and the 3-dot diff.
- Review comments and failed checks on a slice's PR stay with its agent: the sidebar's PR notes reach it, and the post-push protocol is its job. For either restacks or review fixes after its space was closed, hand the same slice off again on its existing branch and worktree with its prior context; the continuation uses a slot under the same cap.

Done when no slice is `ready` or `running`, and no recovery is running.

## 5. Janitor pass
Skip this step when any slice is parked or held; step 6 parks the feature. Otherwise sweep the assembled feature once with the `code-janitor` skill (`~/.pi/agent/skills/code-janitor/SKILL.md`). Slices come from different agent sessions, so the smells that span slices (duplicate types, drifting patterns) are the ones no slice sees alone.

1. **Audit.** Give one read-only remote subagent (`remote-subagents` skill: `--agent task --repo '~/dd/<repo>' --ref origin/<default branch> --machines <eligible workspaces, as in step 2> --cap <board cap>`, the board as an `--input`; it runs `git fetch origin` in its worktree first) code-janitor steps 2–3 unattended; use a local `task` subagent only when no workspace can take it. A review agent would report only bugs and drop most smells. Its scope is every open slice's own diff, `git diff <base ref>...origin/<slice>`: the base ref is `origin/<parent slice's branch>`, or for a root slice or one whose parent merged, the default branch exactly as `git symbolic-ref --short refs/remotes/origin/HEAD` prints it (`origin/main`); merged slices are out. It reads code with `git show` and counts references with `git grep -w <name>` across every open slice tip, so a symbol one branch of a tree uses isn't dead in another; nothing is checked out. Each finding belongs to the slice whose diff holds the lines it changes; a duplicate belongs to the slice that added the later copy. Save its reply as `~/.local/state/swarms/<feature>.janitor.md`, headed by each slice's audited sha.
2. **Approve.** Give the mechanical tier one `routine` ledger line. When the judgment tier has findings, file one `flag` line (class ❓) that holds no slices and points at the report, with your recommendation; the feature doesn't wait on it.
3. **Route, bottom-up per stack.** A slice is routed when it has mechanical findings or its parent's head moved in this step; its children stay `waiting` until it's done again. Record its `headRefOid` in the board as its pre-janitor head and mark it `running`. Write its findings next to its status file, `.status.md` becoming `.janitor.md` (on a workspace: `hc exec --on <name> -i -- sh -c 'cat > <path>' < <section file>`, after waking a paused one as in step 2). Then reach its agent by its state in `hc ls --json`: live and not blocked, add it back to the watch file with the status file's current line count as handled, and `hc send` it; live but blocked, or on an unreachable machine, handle it as step 3's `blocked` or `unreachable` event first; ended (confirmed), hand it off again (step 4), which starts a fresh status file. One slice never gets a second agent while the first may still run. The message: "Read `~/.pi/agent/skills/code-janitor/SKILL.md` and run its step 4 on the approved findings in `<path>`, touching only lines your PR added. Your parent `<branch>` is now at `<sha>`: `git fetch origin` and restack onto it first, per `stacked-prs` and this repo's rules. Record any finding you reverted, with the reason, in your PR description. Then push, re-grade your done contract, and report `done: <PR URL>`." Leave out the parent sentence when the parent didn't move.
4. **Check.** Handle its events as in step 3. A `done:` also needs `headRefOid` past the pre-janitor head (or, with no parent move, every finding listed as reverted in the PR description), and a moved parent must pass step 4's ancestor and 3-dot checks. Then append the slice's outcome to the report (pre-janitor head → new head, findings applied and reverted) and route its children.

Done when no routed slice is `waiting`, `ready` or `running`, and the report has an outcome for every routed slice. No mechanical findings: the saved report alone finishes the step. A slice that parks here holds its children, and step 6 parks the feature.

## 6. Grade the feature
- **Any slice parked or held:** the feature is 🅿️ parked. Report the board and any questions under **Needs you**; skip the feature grade.
- **Every slice done:** earn the feature contract's rows. Save the end-to-end check's output (through `hc exec --on <name> --timeout 600` when a tip is on a workspace) and each stack's clean-check output as logs in `~/.local/state/done-contracts/<feature>/`. Then grade it with the advisor by the `done-contract` skill, with this ground check in place of a single worktree's: for every slice PR, its URL and current `headRefOid`, a `VERDICT: PASS` at that head in its description, and passing checks; plus the saved logs and the janitor report. Report ✅ done only on `VERDICT: PASS`, with the board's final table in the report and in the feature's project-note callout.
