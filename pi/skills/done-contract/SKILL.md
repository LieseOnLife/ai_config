---
name: done-contract
description: "Prove a task is done before reporting it: anything that ends in a PR, a handed-off brief, or a run while Saje is away. Criteria start FAIL, evidence flips them, a fresh-context grader decides."
---

# Done contract

A **done contract** lists what "done" means for one task. Every criterion starts **FAIL**. Only evidence you opened turns a row to PASS, and only a fresh-context grader's verdict lets you report ✅ done. A missing, unreadable, or ungraded contract counts as FAIL.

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
- **Make each row observable:** a command and its result, a test name, a CI check, a `path:line`, a PR state. "Fallback works" is too vague; "`go test ./pool/...` passes, including `TestFallbackEmptyPool`" is a criterion.
- **Leave hard-list actions out** (merging, posting to people): those are Saje's, never a criterion.
- **Resuming** (the file already exists, e.g. after a restart): keep its rows, set every PASS back to FAIL, and keep the old evidence as a lead for re-checking.

Done when the table covers the whole Ask and every row says FAIL.

## 2. Earn each PASS
Flip a row to PASS right after you open its evidence, and write what you saw: the command plus the output line that proves it, a `path:line`, or a URL. Tag it with the commit it was taken at (`@<short sha>`). A later commit that changes the same code sends that row back to FAIL until you check again.

A row you can't check from here (it needs prod, or Saje's eyes) stays FAIL with the reason. The task can't be ✅ done while it's open: it ends 🅿️ parked, with that row under **Needs you**.

Done when every row is PASS, or the only FAIL rows are ones only Saje can check.

## 3. Grade
Spawn the `advisor` agent as the grader (on a harness without it, a fresh subagent with read-only tools). Its brief:

- the contract's path and full text;
- repo, worktree path, base, HEAD sha, and PR URL;
- this instruction: "Grade this done contract. For every row, open the evidence yourself and re-run any cheap read-only check. Answer each row CONFIRMED, REJECTED (why), or UNVERIFIED (why). Then compare the Ask with the table and list anything it misses. End with one line: `VERDICT: PASS` only when every row is CONFIRMED and nothing is missing. Otherwise `VERDICT: FAIL`."

Write the grader's row results and its verdict line under `## Verdict`, with the HEAD sha it graded.

Done when the verdict is in the file.

## 4. Act on the verdict
- **`VERDICT: PASS`:** report ✅ done, with the graded table in the PR description under `✅ Done contract`. The PR description is the lasting record; the state file is scratch.
- **`VERDICT: FAIL` whose only open rows are ones only Saje can check:** report 🅿️ parked, with those rows under **Needs you** and the graded table in the PR description. After she checks them, earn the rows and grade again.
- **Anything else** (a REJECTED or UNVERIFIED row you can check, a missing criterion, a grader that errored or gave no verdict line): keep working. Fix, earn the rows again, grade again at the new HEAD. After a third FAIL verdict, park: a 🅿️ glance, and the open rows under **Needs you**.
