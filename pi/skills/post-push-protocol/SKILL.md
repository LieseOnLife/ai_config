---
name: post-push-protocol
description: Mandatory follow-through after every `git push` (including force pushes and rebases) — wait on CI with the pr-ci-wait.sh script (no LLM), triage failures with one ci-triage agent, review major diffs with a lane-sized panel, handle PR comments, check auto-approval eligibility, report back. Push hooks inject a pointer to this skill; run it automatically without being asked.
---

# Post-Push Protocol

A `git push` is not "done". Run every step automatically, every time. Don't declare a task complete while any step is outstanding.

1. **Wait on CI with `pr-ci-wait.sh`, not an agent.** Never claim CI will pass. Watching CI through an LLM cost about $1 per slice PR in one swarm, for a job a script does for free.
   - Start one async `bash` job per push, with a tool timeout above the script's 55-minute deadline (omp: `timeout: 3600`), from the PR's worktree (on workspaces `gh` picks the GitHub account from the current directory's remote): `~/.pi/agent/scripts/pr-ci-wait.sh <PR URL> --sha <pushed sha>` (resolve the URL with `gh pr view --json url -q .url`). Its exit wakes you; keep working or end the turn meanwhile. A harness without background jobs runs it in the foreground.
   - Exit codes: **0** every check passed or was skipped → steps 3–5. **1** a check failed or was cancelled; it prints each one with its link → step 2. **124** still pending after 55 minutes (DDCI queues run for hours) → start it again. **3** no checks reported (ai_config and other repos without CI) → fine, go on. **2** usage or `gh` error → fix the call once, then report it.
   - It also prints how many PR comments arrived since the head commit, and from whom → step 4 when nonzero.
   - A new push supersedes the old job: kill it (`proc://<id>/kill`) and start one for the new sha. Stacked PRs get one job each.
   - **`devflow/mergegate` on dd-source PRs waits for an approval** (human, or auto-approval from step 5), so the script ignores it. It sits `pending` indefinitely (observed 5.5+ hrs); report "awaiting approval," not "stuck," and don't recommend a retrigger or empty-commit push for it.

2. **Triage failures before escalating:**
   - Hand the script's failure list, the PR URL and the head sha to one `ci-triage` agent (Terra; read-only on code). It reads the failing logs, re-runs flaky/infra failures **once** (`gh run rerun <run-id> --failed`), waits with the same script, and reports each failure as real, flaky or unclear. Passes after a re-run → note it, continue. Fails the same way → treat as real.
   - *Real failure* (your change broke it): fix immediately and push (re-triggers this protocol). Don't hand a fixable failure back to Saje.
   - *Ambiguous / needs Saje's call*: add the check name, log excerpt, and your recommendation to the report's **Needs you** list, then keep going with the rest.

3. **Auto-review your diff (major changes only** — new PR or ~50+ lines of real logic; skip typos, renames, docs-only and generated files). In `LieseOnLife` repos skip this step: the done contract's single check reads the diff. The panel scales with the PR's lane (`stacked-prs`): Agentic Review and codex already review every PR, so the panel is a pre-human check, not the only one. Dispatch it in one `task` call's `tasks[]` batch, never sequentially:
   - **Auto lane** (small, tightly scoped PRs meant for auto-approval: a focused `RISK_LEVEL_LOW` change in a pilot repo, see `stacked-prs`): one `reviewer`. Add a `security-reviewer` only when the diff touches auth, secrets, IAM or permissions, infra access, or network policy.
   - **Human lane** (everything else): reviewers only from the model families that did **not** write the code, one per other family. Each family has its own agent type, because the `task` tool takes no per-task model: Anthropic `reviewer-opus` (Opus), OpenAI `reviewer` (Sol, from `task.agentModelOverrides`), Google `reviewer-gemini` (Gemini 4 Neon). Code written on Opus gets `reviewer` and `reviewer-gemini`; on Terra or Sol, `reviewer-opus` and `reviewer-gemini`; on Gemini, `reviewer-opus` and `reviewer`. A security-sensitive diff gives one of them the security brief as well.
   - **In pi**, which doesn't read omp's `task.agentModelOverrides`, the seats are `reviewer-opus`, `reviewer-sol` and `reviewer-gemini` from `~/.pi/agent/agents/`, and a security review goes to one of them with the security brief.
   - Don't add more reviewers or raise their thinking level to "be safe"; in one swarm the full four-reviewer panel on every push was a third of the bill.
   - **Fix pushes:** review only the delta (`git diff <reviewed sha>..HEAD`) with the findings it addresses, using one reviewer (in the human lane, one of its off-family types). Never re-run the whole panel on a fix push.

   Same diff and brief to each (BLOCKING/IMPORTANT findings with file:line + recommendation; security brief for `security-reviewer`). Merge and dedupe findings across reviewers, noting which models agreed. Auto-fix obvious/safe issues and push; list design-tradeoff findings under **Needs you** with file:line and a recommendation — don't auto-apply those.

4. **Address PR comments** when the script reports new ones, or Agentic Review or a person has commented (the `/review-pr-comments` process, unprompted):
   - *Bots* (codex, sonarcloud, codecov, github-actions, `*[bot]`): respond **definitively** — fix + reply, or reply why it's not applicable. Never leave an open question.
   - *Humans*: never post as Saje. Put the link, summary, recommendation, and a draft reply under **Needs you**, then keep working; she approves or posts when she's back.
   - *Reply format*: robot format, the whole reply in a `>` blockquote whose first line is a 🤖 header naming the model and whether Saje saw it (🤖 not reviewed, 🤖✅ approved by her). Saje's own words go unquoted. Templates are in `/review-pr-comments`.

5. **Auto-approval check** (`ddoghq/dd-source`, `dd-go`, `ddtool` PRs, once every check except `devflow/mergegate` passes and step 4's comments are resolved): run `~/.pi/agent/scripts/autoapprove-check.sh <PR URL>`. It asks Change Policy (the auto-approval pilot's decision service) for a verdict and labels each failing check.
   - *Exit 0*: eligible; the approval arrives through the PR's auto-approval widget. Saje merges.
   - *Exit 2*: signals still computing (risk score, BewAIre). Re-run once after ~3 minutes; still 2 → report the pending signals in step 6.
   - *Exit 1*: fix every `FIXABLE` line (unresolved Agentic Review comments, CI) in **one** push, because each push drops the approval and re-runs the checks. `SCOPE` lines: do the split per `stacked-prs` (Auto-approval lane) and list it under **Decisions I made** in the report. `BLOCKED` lines: report "needs human review" with the reason.
   - *Exit 3*: token, network, or service error (repos outside the pilot can return 503). Report it and move on.

6. **Report back** in-session: what CI did (incl. re-runs), auto-review findings (fixed vs. needs-decision), comments handled, the auto-approval verdict, and anything needing Saje's attention. Bring issues proactively — she shouldn't have to ask "what's the status."
