---
name: done-contract
description: "Prove a task is done before reporting it: anything that ends in a PR, a handed-off brief, or a run while Saje is away. Criteria start FAIL, evidence flips them, a fresh-context grader decides."
---

# Done contract

A **done contract** lists what "done" means for one task. Every criterion starts **FAIL**. Only evidence you opened turns a row to PASS, and only a fresh-context grader's verdict lets you report ✅ done (step 4 has the one exception). A missing, unreadable, or ungraded contract counts as FAIL.

Checks are **budgeted**: two per contract, one in `LieseOnLife` repos. `~/.pi/agent/skills/done-contract/scripts/grade.sh` counts them.

## 1. Write the contract, before the first edit
Path: `~/.local/state/done-contracts/<slug>.md`, where the slug is the workstream or branch in kebab case (`pooling-fallback-pr2`). It lives outside the worktree, so worktree cleanup leaves it alone. The agent doing the task is its only writer.

```markdown
# Done contract: <task title>
Ask: <Saje's words, quoted from her message or the brief>
Repo: <owner/repo> · Branch: <branch> · Base: <base branch>

| # | Criterion | Status | Evidence |
|---|---|---|---|
| 1 | <observable outcome> | FAIL | |

## Verdict
none yet
```

- **Cover the whole ask:** every requested behavior, every edge case the brief names, and the repo's own checks for the change (tests, lint, CI). Someone holding the Ask next to the table finds nothing missing.
- **Make each row observable by someone else:** a CI check, a test name in a saved log, a `path:line`, a PR state. "Fallback works" is too vague; "`go test ./pool/...` passes, including `TestFallbackEmptyPool`" is a criterion.
- **Claim what was asked, no more.** A row is a behavior Saje wants, never a guarantee about every possible input ("every typo is caught"): a grader can always find one more. Extras you added get no row.
- **Leave out what only a person can give:** hard-list actions (merging, posting to people) and human-approval gates such as `devflow/mergegate` on dd-source. "CI passes" means every check except those.
- **Resuming** (the file already exists, e.g. after a restart): keep its rows, set every PASS back to FAIL, and keep the old evidence as a lead for re-checking.

Done when the table covers the whole Ask and every row says FAIL.

## 2. Earn each PASS
Flip a row to PASS right after you open its evidence, and record evidence the grader can open itself, tagged with the commit it was taken at (`@<short sha>`):
- a CI check or run URL (the way to prove Bazel or other expensive tests);
- a log you saved: run the command with its output going to `~/.local/state/done-contracts/<slug>/<row>.log`, the command and sha on its first line;
- a `path:line`, a PR state, or a URL.

A pasted output line alone isn't evidence. A later commit sends back to FAIL the rows it could affect, and always the CI rows, until you check them again at the new HEAD.

A row you can't check from here (it needs prod, or Saje's eyes) stays FAIL with the reason. The task can't be ✅ done while it's open: it ends 🅿️ parked, with that row under **Needs you**.

Done when every row is PASS, or the only FAIL rows are ones only Saje can check.

## 3. Grade
Set `G=~/.pi/agent/skills/done-contract/scripts/grade.sh`, then:

1. `"$G" start <slug> --worktree <dir> --pr <url>` spends one check and prints the grader's whole brief, contract included. After a FAIL it prints a recheck of only the failed and affected rows. `--ground "<text>"` replaces the worktree when the ground is several PRs.
2. Spawn the `advisor` agent with that output as its brief (on a harness without it, a fresh subagent with read-only tools). Pass it on unchanged: a request to also hunt for new problems makes every check find some.
3. Write the grader's row results under `## Verdict`, then `"$G" verdict <slug> PASS|FAIL "<summary>"`. A grader that errors or gives no verdict line is `FAIL "grader error"`.

**Exit 4 means the checks are spent:** park (step 4). When Saje approves another, record her words with `"$G" allow <slug> "<her words>"`. That buys exactly one check, however she phrased it; when it fails too, park again.

Done when the script has recorded the verdict.

## 4. Act on the verdict
A verdict holds for the sha it graded, in a clean worktree. After a PASS, a commit that only touches wording or comments keeps it: note that beside the verdict. Any other commit needs a recheck, and so does every commit in a `swarm` slice, because its lead compares heads. The PASS reset the count.

- **`VERDICT: PASS`:** report ✅ done, with the graded table in the PR description under `✅ Done contract`. The PR description is the lasting record; the state file is scratch.
- **`VERDICT: FAIL` where nothing is missing and every open row is CONFIRMED-Saje:** report 🅿️ parked, with those rows under **Needs you** and the graded table in the PR description. After she checks them, earn the rows and grade again.
- **Any other FAIL, with a check left:** fix the REJECTED and UNVERIFIED rows, earn them again, and recheck. NOTES go in the report as they are, unfixed.
- **Any other FAIL, with none left:** fix what's REJECTED, run your own checks, then stop.
  - In a `LieseOnLife` repo, report ✅ done when every row passes your own checks, and say plainly: "checked once, <n> problems fixed since, not rechecked".
  - Elsewhere, park with a 🅿️ glance. Under **Needs you**, list the open rows, what each would do to her in practice, and whether you'd merge as it is.

**A finding about an extra** (something you added that she didn't ask for, like a guard or a validator) is a sign to shrink it. Remove the extra, or document its limit, and recheck nothing for it. Another patch to it brings another finding.
