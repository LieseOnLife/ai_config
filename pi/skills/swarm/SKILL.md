---
name: swarm
description: "Run one feature project as several agents at once: \"swarm this\", \"split this feature across agents\", \"run these slices in parallel\". Plan slices with dependencies, hand each to its own agent on the laptop or the workspace `ws`, start dependent slices when their upstream is graded, and own integration."
---

# Swarm

You are the **lead**: you plan a feature's slices, hand each to its own agent, unlock slices as their upstreams finish, and own integration. The slice agents write the code. You keep the plan and the stack.

## 1. Plan the board
Slice the feature with the `stacked-prs` skill, then write the **board** at `~/.local/state/swarms/<feature>.md` (you are its only writer). It is the PR-stack table plus the columns a slice agent needs:

| PR | Purpose (one behavior) | Est. diff | Depends on | Interface it provides | Machine | Workstream | Status |
|---|---|---|---|---|---|---|---|
| pr1 | … | ~250 | — | `pool.Reserve(ctx, req) (Lease, error)` in `libs/go/cavm/pool/reserve.go` | ws | `Pooling: fallback: pr1` | waiting |

- **Depends on** names upstream slices. A slice with none is ready now.
- **Interface it provides** is what downstream slices may rely on: names, signatures, file paths, API shapes. Write it precisely enough that a downstream brief can quote it.
- **Machine:** `ws` for heavy builds and long test runs; the laptop for prod access or anything needing Saje's logins. Before adding a slice to a machine, check its load (`uptime`, `hc exec --on ws uptime`); load above its core count means the slice waits.
- **Workstream:** `<Project>: <feature>: prN`, so slices nest under the feature's workstream in the sidebar.
- **Status:** waiting, ready, running (target), done (PR, graded), parked (question).
- **Stack cap:** at most 4 unreviewed PRs per stack (8 when Saje asked for small auto-reviewable PRs). A bigger feature becomes several independent stacks off `main`.

Write the feature's own done contract (`done-contract` skill, slug `<feature>`). Its rows cover the whole feature: every slice PR graded PASS, the assembled stack works end to end (the check that proves it, run at the stack's tip), and the stack verified clean.

Run the advisor planning gate on the board.

Done when the board has every slice with all columns filled, the feature contract is all FAIL, and the advisor's findings are folded in.

## 2. Hand off every ready slice
For each ready slice, use the `split-agent` skill (`--new-space "<Project>: <feature>: prN"`, plus `--machine ws` for `ws` slices, whose worktree you make first, on top of the upstream slice's branch, as split-agent step 2 says). In the brief:

- **Depends on:** the upstream slice's branch (the new branch starts from it) and its interface, quoted from the board.
- **Ownership:** this slice's branch and PR only. Other slices belong to their agents; the board and restacks belong to you.
- **Done contract:** the slice's criteria. It reports done only with a graded PASS.
- **Report:** blocked questions about interfaces or scope go in the status file as `blocked: <question>`; you answer them.

Mark each slice running with its target.

Done when every ready slice shows `started` in its status file.

## 3. Wait without polling
Start one async watcher for the running slices that exits when any status file gains a `done:` or `blocked:` line: local slices in `/tmp/split-<slug>.status.md`, `ws` slices through `hc exec --on ws` (it stops at 60 seconds unless you pass `--timeout`). End your turn; the watcher's exit starts the next one.

- **`blocked:`** an interface or scope question: answer from the board with `hc send <target> "<answer>"`, update the board if the answer changes an interface, and tell every slice that relies on it. A question only Saje can answer goes under **Needs you**; that slice parks, and only its dependents wait.
- **`done:`** read its PR's graded table. Confirmed PASS: mark the slice done, and go to step 4. Anything less: send the slice back to work with the open rows.

Restart the watcher after each event while slices are still running.

## 4. Unlock dependents and integrate
- A slice whose upstreams are all done becomes ready: hand it off (step 2) on top of its upstream's branch.
- A branch belongs to its slice agent until that slice is done; after that it's yours. You alone restack, bottom-up, by the `stacked-prs` rules (merge the parent into the child, verify each pair CLEAN). When a restack moves the base of a running slice, tell its agent to merge its new parent.
- Review comments on a done slice's PR are yours too, by the post-push protocol.

Done when every slice is done or parked.

## 5. Grade the feature
Earn the feature contract's rows (step 1) and grade it with the advisor, by the `done-contract` skill. Report ✅ done only on `VERDICT: PASS`, with the board's final table in the report and the feature's project-note callout. Parked slices make the feature 🅿️ parked, with their questions under **Needs you**.
