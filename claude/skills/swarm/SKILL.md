---
name: swarm
description: "Run one feature project as several agents at once: \"swarm this\", \"split this feature across agents\", \"run these slices in parallel\". Plan slices with dependencies, hand each to its own agent on the laptop or a workspace, start dependent slices when their upstream is graded, and grade the whole feature."
---

# Swarm

You are the **lead**: you plan a feature's slices, hand each to its own agent, unlock slices as their upstreams finish, and grade the assembled feature. Slice agents write the code and own their branches for the whole swarm. You own the board and the coordination.

The lead runs on the laptop, inside Herdr: `herdr-app`, `workspaces` and `hc exec --on <workspace>` exist only there. Started anywhere else (on a workspace, or outside Herdr), stop and tell Saje to start the lead in a laptop Herdr tab.

## 1. Plan the board
Slice the feature with the `stacked-prs` skill, then write the **board** at `~/.local/state/swarms/<feature>.md` (you are its only writer): the PR-stack table plus what a slice agent needs.

```markdown
# <feature>
Lead: <your $HC_TERMINAL_ID> in <your workstream>
Cap: 4 per workspace
Workspaces: ws, ws2, ws3
```

| PR | Purpose (one behavior) | Est. diff | Depends on | Interface it provides | Lane | Machine | Workstream | Target | Status |
|---|---|---|---|---|---|---|---|---|---|
| pr1.1 | … | ~250 | — | `pool.Reserve(ctx, req) (Lease, error)` in `libs/go/cavm/pool/reserve.go` | auto | pool | `Pooling: AWS Org Transfer: 🐝Swarm: pr1.1` | | waiting |

- **Depends on:** at most one upstream slice; its branch is the new slice's base. Stacks are chains or trees off `main`. Work that needs two unmerged stacks waits until one of them merges.
- **Interface it provides:** what downstream slices may rely on: names, signatures, file paths, API shapes, precise enough for a downstream brief to quote.
- **Lane:** as in `stacked-prs`, where the repo has the auto lane; otherwise leave it blank.
- **Machine:** `pool` for heavy builds and long test runs; `laptop` for prod access or anything needing Saje's logins. Pick the workspace at handoff (step 2), not in the plan.
- **Workstream:** `<Project>: <feature>: 🐝Swarm: <PR>`, so every slice nests under the feature's one 🐝Swarm workstream in the sidebar. The AWS Org Transfer swarm, for example:
  ```
  Pooling: AWS Org Transfer                    the feature; the lead runs here
    Pooling: AWS Org Transfer: 🐝Swarm           one space, a shell tab
      Pooling: AWS Org Transfer: 🐝Swarm: pr1.1  a slice agent
      Pooling: AWS Org Transfer: 🐝Swarm: ci1    a slice agent
  ```
- **Status:** waiting, ready, running, unreachable, interrupted, done, parked, or held (waiting on a parked or unreachable upstream).
- **Stack cap:** each stack keeps the AGENTS.md cap (4 PRs Saje hasn't reviewed, 8 when she asked for small auto-reviewable PRs). A bigger feature becomes several stacks off `main`; say so in the plan.

The board also names its lead and keeps what Saje has to decide, so the `whats-up` skill can show her from any tab:

- The `Cap` in the header is configurable per board. Set `Workspaces` to Saje's assigned machines when she names them; otherwise use `ws, ws2, ws3`. Use only those listed throughout the swarm.
- A `## Needs you` section: one line per open question only Saje can answer, as `- <ISO time> · holds <slices> · <question> · options: (a) … (b) … · recommend <x>: <why>`. When she answers, in your chat or relayed as `Saje decided (via whats-up): …`, log `Saje decided: …` and act on it. For a parked slice, remove the line, send the answer (`hc send`), set the slice running and its held dependents waiting, add it back to the watch file, and restart the watcher if needed. An answer that overrides one of your `Decided:` calls goes to every slice that call reached.
- A `## Log` section, where each reversible call you make starts with `Decided:`.

Write the feature's own done contract (`done-contract` skill, slug `<feature>`). Its rows cover the whole feature: every slice PR graded PASS at its current head, the end-to-end check that proves the assembled feature works (run at each stack's tip), and every stack verified clean.

Run the advisor planning gate on the board.

Done when every slice's planning columns are filled, the feature contract is all FAIL, and the advisor's findings are folded in. Fill Target and the chosen workspace at handoff.

## 2. Hand off ready slices
Before the first handoff, make the 🐝Swarm space on the laptop. The sidebar nests a space only under a space that exists, so keep it open while any slice runs:

```sh
n="<Project>: <feature>: 🐝Swarm"
herdr-app ls | jq -e --arg n "$n" 'any(.spaces[]; .name == $n)' >/dev/null \
  || herdr-app do space.new "$(jq -nc --arg n "$n" '{name: $n, folder: env.HOME, machine: "", focus: false}')"
```

For each `pool` slice, choose at handoff from the board's `Workspaces` (`hc machine ls`):

1. Count **all live agents** on each machine, across swarms and orchestrators, including idle or blocked agents. `hc ls --json` lists live terminals: count entries in `.terminals` whose `machine` is `<machine>` (`null` is the laptop), `state` is `live`, and which have a `status` or an agent CLI (`omp`, `pi`, `claude`, `codex`); shells are not agents. Keep the last readable agent names and addresses for recovery (step 3). If the machine's list cannot be read, use its board count as an estimate only; refresh it before handoff. Reserve slots for launches and unconfirmed board agents not already counted.
2. Exclude unreachable workspaces (step 3) and those at the board's cap. A paused workspace is eligible until waking it fails. Pick the fewest agents; for a tie, wake tied paused workspaces with `~/.pi/agent/skills/split-agent/scripts/wake.sh <name>` and pick the lowest 1-minute load from `hc exec --on <name> uptime`, then the board's workspace order. Wake the chosen workspace before the first `hc exec`; after a wake, refresh its agent count and choose again if the order or cap changed. This board-based choice replaces split-agent's standalone load-based choice.
3. If wake or SSH fails, handle the workspace as in step 3 and choose again. If wake reports broken signing instead (exit 3), exclude it and put its printed fix in `## Needs you`. Never send new slices to an unreachable workspace.

If all pool workspaces are capped or unavailable, leave the slice `ready`; start it when a slot opens. Wake an eligible paused workspace rather than exceed a running one's cap. Laptop slices do not use the workspace cap. While ready slices wait on other swarms' agents, run one async capacity watcher over `hc ls --json` and reselect when a slot opens, even if this board has no running slice.

For example, if all three workspaces are assigned, `ws` has 4 live agents, `ws2` has 2, and `ws3` is paused with a board estimate of 0, wake `ws3` and refresh its count before choosing. When all three have 4, the next slice stays `ready` until a slot opens.

For each ready slice, use the `split-agent` skill: `--new-space "<Project>: <feature>: 🐝Swarm: <PR>"`, and for workspace slices `--machine <name>`, with the worktree made first on top of the upstream's branch (split-agent step 2). For an interrupted slice or continuation, reuse its existing branch and worktree instead. The brief:

- **Depends on:** the upstream slice's branch and its interface, quoted from the board.
- **Ownership:** this slice's branch and PR: it pushes every commit there, including restacks and review fixes while active. If retired, a continuation of this slice takes later work on the same branch. Other slices belong to their agents; the board belongs to the lead.
- **Done contract:** the slice's criteria. Done means a graded PASS at the PR's current head, with the graded table in the PR description.
- **Report:** status-file lines only, for the lead: `started`, `resumed`, `done: <PR URL>`, `blocked: <question>`. Leave out split-agent's ping line and any message to Saje: the lead decides what reaches her.

When the tab opens, write its chosen machine and target in the board, mark it running, and add it to the watch file (step 3) with 0 handled lines.

Done when every ready slice has started or is waiting for an eligible workspace. Go to step 3 while any slice is active or a workspace is unreachable; if all capacity is held by parked slices, report the board and their questions under **Needs you** until Saje answers.

## 3. Wait without polling
The watch file `~/.local/state/swarms/<feature>.watch` has one line per running slice: `<target> <status file> <lines handled> [<condition handled>]`, with the status file's absolute path on its machine (`/home/bits/.local/state/split/<slug>.status.md` on a workspace). Run the watcher as one async job with a long timeout, and end your turn; its exit starts your next one.

```sh
~/.pi/agent/skills/swarm/scripts/watch.sh ~/.local/state/swarms/<feature>.watch 60
```

It prints one event and exits:

- **`new <target> lines=<n>: …`** with a `blocked:` line: answer an interface or scope question from the board with `hc send <target> "<answer>"`. If the answer changes an interface, update the board and tell every slice that relies on it. A question only Saje can answer: the slice parks, its dependents are held, and the question goes in the board's `## Needs you` and under **Needs you** in your report.
- **`new … resumed`:** the slice restarted after a pause and picked up where it was; nothing to do.
- **`new … done: <PR URL>`:** check the PR yourself before believing it: `gh pr view <PR> --json state,headRefOid,body` shows `VERDICT: PASS` graded at the current `headRefOid` with no FAIL, REJECTED or UNVERIFIED rows, and `gh pr checks <PR>` passes everything except human-approval gates (`devflow/mergegate`). Then mark it done and go to step 4. Anything less: send it back with the open items.
- **`gone <target>`:** hc says the slice's terminal ended. Read its last screen (`hc read <target>`), then hand the slice off again or park it.
- **`unreachable <target>`:** hc couldn't look at this terminal three passes in a row. Check `hc machine ls` and SSH (`hc exec --on <machine> --timeout 30 true`): a missing terminal on a reachable machine is `gone`, not a lost workspace. If hc cannot see the workspace or SSH times out, mark its running slices `unreachable`, hold their dependents, keep their targets and slots, set their watch conditions to `unreachable`, and exclude the workspace from handoffs. Do the same when handoff detects an unreachable workspace, even with no running slices. Recover it below.
- **`blocked <target>: …`:** it waits on a dialog or shows 🅿️ without a status line. Read its screen and answer, or park it.

After each event, set that slice's handled lines to `<n>` (or its condition to `gone`, `unreachable` or `blocked`; back to `-` once it moves on), remove done or parked slices from the watch file, and start the watcher again while any slice is running. Keep unreachable slices in the watch file with condition `unreachable`: their agents may still be running and their slots remain reserved.

The watcher does not announce recovery itself. Run one bounded async recovery job per unreachable workspace alongside it: probe `hc exec --on <machine> --timeout 30 true` for up to 10 minutes. If still unreachable, log `Decided:` and run `workspaces restart --container-only <name>`, then wait up to 5 minutes for it to answer. If still dead, log and run `workspaces restart <name>` and wait another 5 minutes. Workspace names: `ws` = `saje-liese`, `ws2` = `saje-liese-2`, `ws3` = `saje-liese-3`. If it still fails, leave it excluded and report the failure; keep working on other machines.

On recovery, inspect the old targets with `hc get <target> --json` and `hc ls --all --json`: restore live slices and their watch entries, and set their held dependents to `waiting`. Mark confirmed killed slices `interrupted`, remove their old watch entries, and hand them off again on their existing branches and worktrees when a slot opens. Keep unconfirmed agents reserved; never start a second agent while the first might still be alive. For each restart, identify killed agents across the workspace from the last readable inventory and the recovered terminal list, including agents outside this swarm; name them in `## Log` and the report (say when an identity cannot be recovered).

## 4. Unlock dependents and keep the stacks clean
- A slice whose upstream is done becomes ready. After each event that frees a slot, hand off ready slices (step 2), on top of their upstream's branch.
  - To free capacity, or at the end of the swarm, close a finished slice's space with `herdr-app do space.close '{"id":"<id>","confirmed":true}'` (find its ID by name and machine in `herdr-app ls`). Its workstream stays in the sidebar with its PR. Keep its slot reserved until the agent ends.
  - Delete a workstream only when Saje asks, or when you decide it is dead (its PR merged or was abandoned): log `Decided:` in `## Log`, then run `herdr-workstreams delete "<full space name>"`, adding `--machine <machine>` for a workspace. Closing a space for capacity is not a deletion.
- Restacks follow the `stacked-prs` rules, bottom-up, and each slice's agent does its part: tell it to merge its new parent, wait for it to re-grade at its new head, then go to its child. You check each pair with `git merge-base --is-ancestor` and the 3-dot diff.
- Review comments and failed checks on a slice's PR stay with its agent: the sidebar's PR notes reach it, and the post-push protocol is its job. For either restacks or review fixes after its space was closed, hand the same slice off again on its existing branch and worktree with its prior context; the continuation uses a slot under the same cap.

Done when no slice is ready, running, unreachable, or interrupted: each is done, parked, or held.

## 5. Grade the feature
- **Any slice parked, held, unreachable, or interrupted:** the feature is 🅿️ parked. Report the board and any questions under **Needs you**; skip the feature grade.
- **Every slice done:** earn the feature contract's rows. Save the end-to-end check's output (through `hc exec --on <name> --timeout 600` when a tip is on a workspace) and each stack's clean-check output as logs in `~/.local/state/done-contracts/<feature>/`. Then grade it with the advisor by the `done-contract` skill, with this ground check in place of a single worktree's: for every slice PR, its URL and current `headRefOid`, a `VERDICT: PASS` at that head in its description, and passing checks; plus the saved logs. Report ✅ done only on `VERDICT: PASS`, with the board's final table in the report and in the feature's project-note callout.
