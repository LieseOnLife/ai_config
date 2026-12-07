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
- **Make each row observable by someone else:** a CI check, a test name in a saved log, a `path:line`, a PR state. "Fallback works" is too vague; "`go test ./pool/...` passes, including `TestFallbackEmptyPool`" is a criterion.
- **Leave out what only a person can give:** hard-list actions (merging, posting to people) and human-approval gates such as `devflow/mergegate` on dd-source. "CI passes" means every check except those.
- **Resuming** (the file already exists, e.g. after a restart): keep its rows, set every PASS back to FAIL, and keep the old evidence as a lead for re-checking.

Done when the table covers the whole Ask and every row says FAIL.

## 2. Earn each PASS
Flip a row to PASS right after you open its evidence, and record evidence the grader can open itself, tagged with the commit it was taken at (`@<short sha>`):
- a CI check or run URL (the way to prove Bazel or other expensive tests);
- a log you saved: run the command with its output going to `~/.local/state/done-contracts/<slug>/<row>.log`, the command and sha on its first line;
- a `path:line`, a PR state, or a URL.

A pasted output line alone isn't evidence. Any commit after a row's sha sends it back to FAIL until you check it again at the new HEAD.

A row you can't check from here (it needs prod, or Saje's eyes) stays FAIL with the reason. The task can't be ✅ done while it's open: it ends 🅿️ parked, with that row under **Needs you**.

Done when every row is PASS, or the only FAIL rows are ones only Saje can check.

## 3. Grade
Spawn the `advisor` agent as the grader (on a harness without it, a fresh subagent with read-only tools). Its brief:

- the contract's path and full text;
- repo, worktree path, base, HEAD sha, and PR URL;
- this instruction: "Grade this done contract. First check the ground: `git status --porcelain` is empty, and HEAD matches the PR's head (`gh pr view --json headRefOid`). For every row, open the evidence yourself (CI checks with `gh pr checks`, saved logs, files, URLs) and check that its sha is HEAD. Answer each row CONFIRMED, REJECTED (why), or UNVERIFIED (why). A row marked as only Saje can check is CONFIRMED-Saje only if no one but her could check it; otherwise REJECTED. Then compare the Ask with the table and list anything it misses. End with one line: `VERDICT: PASS` only when the ground holds, every row is CONFIRMED, and nothing is missing. Otherwise `VERDICT: FAIL`."

Write the grader's row results and its verdict line under `## Verdict`, with the HEAD sha it graded. A grader that errors or gives no verdict line counts as `VERDICT: FAIL (grader error)`; write that.

Done when a verdict line is in the file.

## 4. Act on the verdict
A verdict holds only for the sha it graded, in a clean worktree. Any later commit (a CI fix, a review fix) means grading again before you report done.

- **`VERDICT: PASS`:** report ✅ done, with the graded table in the PR description under `✅ Done contract`. The PR description is the lasting record; the state file is scratch.
- **`VERDICT: FAIL` where nothing is missing and every open row is CONFIRMED-Saje:** report 🅿️ parked, with those rows under **Needs you** and the graded table in the PR description. After she checks them, earn the rows and grade again.
- **Anything else** (a REJECTED or UNVERIFIED row, a missing criterion, a grader error): keep working. Fix, earn the rows again, grade again at the new HEAD. Every FAIL counts: after the third, park with a 🅿️ glance and the open rows under **Needs you**. A grader error that repeats once (a model or login outage) parks at once, as **Blocked means parked** says.
