---
name: swarm
description: "Run one feature project as several agents at once: \"swarm this\", \"split this feature across agents\", \"run these slices in parallel\". Plan slices with dependencies, hand each to its own agent on the laptop or the workspace `ws`, start dependent slices when their upstream is graded, and grade the whole feature."
---

# Swarm

You are the **lead**: you plan a feature's slices, hand each to its own agent, unlock slices as their upstreams finish, and grade the assembled feature. Slice agents write the code and own their branches for the whole swarm. You own the board and the coordination.

The lead runs on the laptop, inside Herdr: `herdr-app`, `workspaces` and `hc exec --on <workspace>` exist only there. Started anywhere else (on a workspace, or outside Herdr), stop and tell Saje to start the lead in a laptop Herdr tab.

## 1. Plan the board
Slice the feature with the `stacked-prs` skill, then write the **board** at `~/.local/state/swarms/<feature>.md` (you are its only writer): the PR-stack table plus what a slice agent needs.

| PR | Purpose (one behavior) | Est. diff | Depends on | Interface it provides | Lane | Machine | Workstream | Target | Status |
|---|---|---|---|---|---|---|---|---|---|
| pr1.1 | … | ~250 | — | `pool.Reserve(ctx, req) (Lease, error)` in `libs/go/cavm/pool/reserve.go` | auto | ws2 | `Pooling: AWS Org Transfer: 🐝Swarm: pr1.1` | | waiting |

- **Depends on:** at most one upstream slice; its branch is the new slice's base. Stacks are chains or trees off `main`. Work that needs two unmerged stacks waits until one of them merges.
- **Interface it provides:** what downstream slices may rely on: names, signatures, file paths, API shapes, precise enough for a downstream brief to quote.
- **Lane:** as in `stacked-prs`, where the repo has the auto lane; otherwise leave it blank.
- **Machine:** a workspace from Saje's pool (`ws`, `ws2`, `ws3`; `hc machine ls`) for heavy builds and long test runs; the laptop for prod access or anything needing Saje's logins. Spread slices by load (`uptime`, `hc exec --on <name> uptime`): load above a machine's core count means it takes no more. A paused workspace costs up to 2 minutes to resume (split-agent's `wake.sh`); the supervisor pauses idle ones again.
- **Workstream:** `<Project>: <feature>: 🐝Swarm: <PR>`, so every slice nests under the feature's one 🐝Swarm workstream in the sidebar. The AWS Org Transfer swarm, for example:
  ```
  Pooling: AWS Org Transfer                    the feature; the lead runs here
    Pooling: AWS Org Transfer: 🐝Swarm           one space, a shell tab
      Pooling: AWS Org Transfer: 🐝Swarm: pr1.1  a slice agent
      Pooling: AWS Org Transfer: 🐝Swarm: ci1    a slice agent
  ```
- **Status:** waiting, ready, running, done, parked, or held (waiting on a parked upstream).
- **Stack cap:** each stack keeps the AGENTS.md cap (4 PRs Saje hasn't reviewed, 8 when she asked for small auto-reviewable PRs). A bigger feature becomes several stacks off `main`; say so in the plan.

The board also names its lead and keeps what Saje has to decide, so the `whats-up` skill can show her from any tab:

- `Lead: <your $HC_TERMINAL_ID> in <your workstream>` as its first line under the title.
- A `## Needs you` section: one line per open question only Saje can answer, as `- <ISO time> · holds <slices> · <question> · options: (a) … (b) … · recommend <x>: <why>`. When she answers, in your chat or relayed as `Saje decided (via whats-up): …`, remove the line, log `Saje decided: …`, and act on it: send the answer to each slice it holds (`hc send`), set those slices back to running and their held dependents to ready, add the slices back to the watch file, and restart the watcher if it isn't running. An answer that overrides one of your `Decided:` calls goes to every slice that call reached.
- A `## Log` section, where each reversible call you make starts with `Decided:`.

Write the feature's own done contract (`done-contract` skill, slug `<feature>`). Its rows cover the whole feature: every slice PR graded PASS at its current head, the end-to-end check that proves the assembled feature works (run at each stack's tip), and every stack verified clean.

Run the advisor planning gate on the board.

Done when every slice has all its columns filled, the feature contract is all FAIL, and the advisor's findings are folded in.

## 2. Hand off every ready slice
Before the first handoff, make the 🐝Swarm space on the laptop. The sidebar nests a space only under a space that exists, so keep it open while any slice runs:

```sh
n="<Project>: <feature>: 🐝Swarm"
herdr-app ls | jq -e --arg n "$n" 'any(.spaces[]; .name == $n)' >/dev/null \
  || herdr-app do space.new "$(jq -nc --arg n "$n" '{name: $n, folder: env.HOME, machine: "", focus: false}')"
```

For each ready slice, use the `split-agent` skill: `--new-space "<Project>: <feature>: 🐝Swarm: <PR>"`, and for workspace slices `--machine <name>`, with the worktree made first on top of the upstream's branch (split-agent step 2). The brief:

- **Depends on:** the upstream slice's branch and its interface, quoted from the board.
- **Ownership:** this slice's branch and PR, for the whole swarm: it pushes every commit there, including restacks and review fixes. Other slices belong to their agents; the board belongs to the lead.
- **Done contract:** the slice's criteria. Done means a graded PASS at the PR's current head, with the graded table in the PR description.
- **Report:** status-file lines only, for the lead: `started`, `resumed`, `done: <PR URL>`, `blocked: <question>`. Leave out split-agent's ping line and any message to Saje: the lead decides what reaches her.

Write the slice's target in the board, mark it running, and add it to the watch file (step 3) with 0 handled lines.

Done when every ready slice shows `started`.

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
- **`unreachable <target>`:** hc couldn't look at it three passes in a row. Find out why (`hc machine ls`, `hc ls`) before anything else: the slice may still be running behind a dropped link, and a second agent on its branch breaks one agent per branch.
- **`blocked <target>: …`:** it waits on a dialog or shows 🅿️ without a status line. Read its screen and answer, or park it.

After each event, set that slice's handled lines to `<n>` (or its condition to `gone`, `unreachable` or `blocked`; back to `-` once it moves on), remove done or parked slices from the watch file, and start the watcher again while any slice is running.

## 4. Unlock dependents and keep the stacks clean
- A slice whose upstream is done becomes ready: hand it off (step 2) on top of the upstream's branch.
- Restacks follow the `stacked-prs` rules, bottom-up, and each slice's own agent does its part: tell it to merge its new parent, wait for it to re-grade at its new head, then go to its child. You check each pair with `git merge-base --is-ancestor` and the 3-dot diff.
- Review comments and failed checks on a slice's PR stay with its agent: the sidebar's PR notes reach it, and the post-push protocol is its job.

Done when no slice is ready or running: each is done, parked, or held.

## 5. Grade the feature
- **Any slice parked or held:** the feature is 🅿️ parked. Report the board and the parked questions under **Needs you**; skip the feature grade.
- **Every slice done:** earn the feature contract's rows. Save the end-to-end check's output (through `hc exec --on <name> --timeout 600` when a tip is on a workspace) and each stack's clean-check output as logs in `~/.local/state/done-contracts/<feature>/`. Then grade it with the advisor by the `done-contract` skill, with this ground check in place of a single worktree's: for every slice PR, its URL and current `headRefOid`, a `VERDICT: PASS` at that head in its description, and passing checks; plus the saved logs. Report ✅ done only on `VERDICT: PASS`, with the board's final table in the report and in the feature's project-note callout.
