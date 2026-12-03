---
name: stacked-prs
description: Plan, execute, and restack stacked PRs — PR-stack table format, vertical slicing, auto-approval lane, per-PR stop gates, scope-drift flags, and the bottom-up restack procedure when main moves. Use when scoping any non-trivial feature, finishing a PR group, or updating a stack after main changes.
---

# Stacked PRs

## Slicing
- Each PR has one clear, independently reviewable purpose — a coherent unit of value, not just "a layer".
- **Slice vertically, not horizontally.** Each PR delivers one behavior end-to-end (model + handler + test for one capability), NOT "all the models" then "all the handlers".
- ~200-550 lines of diff per PR is a reviewability target, not a blocker. Prefer one cohesive vertical behavior over splitting to hit a number. Larger PRs are fine for generated code, tests, file moves, review-requested refactors, when splitting would create unsafe/incoherent intermediate states, or with explicit owner approval. PRs build in sequence; each merges once its parent lands.
- Branches: `saje/feature-name-pr1`, `-pr2`, etc.

## Auto-approval lane
In `ddoghq/dd-source`, `dd-go`, and `ddtool`, a PR on pilot services gets approved by Change Policy (the auto-approval pilot) when every check passes, so Saje merges without waiting on a second reviewer. CAVM services (`cavm-api`, `cavm-aws-worker`, `covm`, …) are in the pilot. Slice so as many PRs as possible land in the **auto** lane:
- **Service scope.** A file counts toward a service when it sits in that service's app dir (`domains/compute/apps/cavm-aws/` → `cavm-aws-worker`). The PR touches at least one pilot service and no non-pilot service. Lib files (`domains/compute/libs/go/cavm/…`) and OpenSpec `tasks.md` ticks ride along in a service PR. A PR touching only libs, cavmctl, or shared code matches no service and always needs a human.
- **Ownership.** Saje's teams own every file (`author:CodeOwnerTeamMembership=all`). Non-owned paths such as `domains/compute/shared/libs/` go in their own PR.
- **Low risk.** Change Risk Scoring must say `RISK_LEVEL_LOW`: one focused behavior, small diff, risky parts split out.

Add a **Lane** column to the PR-stack table: `auto`, or `human: <reason>` (lib-only, cavmctl-only, non-owned files). Shape slices for the lane; leave the code design alone. After push, `post-push-protocol` runs the live check.

## Plan-time gate (HARD — no code without it)
Every implementation plan opens with a PR-stack table. Group tasks by PR boundary; end each group with an explicit "Open PR" step. Explain rows above the target, but don't force a split on line count alone. A `pr-size-guard` warning is advisory.

| PR | Purpose (one behavior) | Est. diff | Depends on | Lane |
|----|------------------------|-----------|------------|------|
| pr1 | ... | ~250 lines | — | auto |

## Execution-time gate
When a PR group is finished, open the PR ready for review (`create-pr` skill), run the post-push protocol, then start the next group as a stacked branch on it. Stop at 4 PRs Saje hasn't reviewed, or 8 when she asked for small auto-reviewable PRs, and switch to other work. Saje reviews the stack bottom-up when she's back.

## Scope drift
Need files outside the agreed slice? Fold them in if it's a few on-topic lines, otherwise give them their own stacked PR. Either way, name the drift in the PR description and the report.

## Restacking when `main` moves (HARD — this has burned us)
- **NEVER `git merge main` (or `origin/main`) into a child branch.** Merging `main` independently into two stacked branches makes them diverge — the merge-base regresses into `main`, the child diff balloons with unrelated commits/files, and DDCI task-sourcing breaks.
- **Bottom up:** merge latest `main` into the *base* branch (pr1) only, then cascade **parent → child** (`merge pr1 into pr2`, then `pr2 into pr3`, …). Each child gets `main` transitively.
- **Verify every parent→child pair — don't trust `git diff --stat` counts:**
  ```bash
  git merge-base --is-ancestor origin/saje/<parent> origin/saje/<child> && echo CLEAN || echo DIVERGED
  git diff --name-only origin/saje/<parent>...origin/saje/<child>   # must show ONLY the child's real files
  ```
  Files from other domains/teams in the 3-dot diff (e.g. `domains/apm/...` in a `domains/compute` PR) = tangled stack. Stop and restack; don't push.
