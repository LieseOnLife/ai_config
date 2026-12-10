---
name: review-pr-comments
description: Inspect unresolved pull request review threads, evaluate automated feedback, implement appropriate fixes, and prepare definitive replies. Use when reviewing PR comments, addressing bot feedback, or checking unresolved review threads on the current branch.
---

# Review PR Comments

Review and respond to automated PR comments (Codex, linters, etc.) on the current branch's PR.

## Usage

```
$review-pr-comments [PR_NUMBER]
```

If no PR number provided, auto-detect from current branch.

## Process

1. **Fetch PR comments** - Get all review comments from the PR
2. **Categorize commenters:**
   - **Bots** - Evaluate and respond definitively
   - **Humans** - Highlight to user with link and recommendation
3. **For each bot comment:**
   - Read the referenced code and surrounding context
   - Evaluate if the suggestion is valid/relevant
   - **Make a decision** (do NOT defer to the bot or ask questions in the PR):
     - If valid and can fix: make the edit, reply confirming fix
     - If valid but needs user input: ask the user in Codex, then reply with the decision
     - If not applicable: reply explaining why
   - Reply must be definitive and state who made the decision
4. **For each human comment:**
   - Present to user in Codex with:
     - Direct link to comment
     - Summary of the feedback
     - Recommended action
     - Draft response for approval
5. **Commit fixes** - If edits were made, commit referencing the review
6. **Summary** - Report actions taken

## Decision Logic

When evaluating a bot suggestion:

```
1. Is the suggestion technically correct?
   - Yes → proceed to step 2
   - No → reply explaining why it's incorrect

2. Does it apply to this codebase/context?
   - Yes → proceed to step 3
   - No → reply explaining context difference

3. Can Codex implement the fix now?
   - Yes → implement fix, reply "Fixed in [commit]"
   - No (needs user input) → ask the user in Codex:
     "Bot suggested X. Options: A, B, C. Which do you prefer?"
     Then reply with chosen decision

4. Is this out of scope for current work?
   - Yes → reply "Acknowledged. Tracked for [future phase/ticket]"
   - No → implement or escalate per above
```

**IMPORTANT:** Never leave open questions in PR comments. All decisions happen in Codex, then a definitive answer is posted.

## Reply Format

All replies must:
1. Be definitive (no "should we...?" or "what do you think?")
2. State the decision clearly
3. Go out in robot format: the whole reply in a `>` blockquote, every line prefixed (a bare `>` for blank lines), and the first line a 🤖 header saying honestly who wrote it:

| Who wrote it | Header (first line) |
|---|---|
| Codex, not reviewed by Saje (bot replies, autonomous follow-ups) | `> 🤖 **AI-authored** · Codex · not reviewed by @<saje>` |
| Codex draft that Saje approved in-session (human-comment replies) | `> 🤖✅ **AI-authored** · Codex · approved by @<saje>` |

- Saje's own words, posted verbatim, go unquoted and without a header.
- `@<saje>` is Saje's account on that repo: `saje-liese_ddog` on `ddoghq`/`DataDog` repos, `LieseOnLife` on personal ones.
- Use 🤖✅ only when Saje approved that reply or its draft. A follow-up or correction she didn't see is 🤖.

**Template:**
```
> 🤖 **AI-authored** · Codex · not reviewed by @<saje>
>
> [Decision statement]
>
> [Rationale if needed]
```

## Output Format

### Human Reviews (Requires Your Attention)

```
## Human Review from @username
**Link:** https://github.com/org/repo/pull/123#discussion_r456
**File:** path/to/file.tf:42

**Comment:**
> [quoted comment text]

**Recommendation:** [Fix / Discuss / Defer / Acknowledge]
**Rationale:** [why this recommendation]

**Draft response:**
> 🤖✅ **AI-authored** · Codex · approved by @<saje>
>
> [suggested reply text]

→ Approve this response? [Y/n/edit]
---
```

### Bot Reviews (Handled)

```
| Bot | File | Issue | Decision | By |
|-----|------|-------|----------|-----|
| Codex | cavm.tf | Missing state role | Deferred to Phase 3 | Codex |
| CodeCov | tests/ | Coverage drop | Added tests | Codex |
```

## Bot Detection

Automated reviewers (respond definitively):
- `chatgpt-codex-connector[bot]` - OpenAI Codex
- `github-actions[bot]` - GitHub Actions
- `codecov[bot]` - Coverage
- `dependabot[bot]` - Dependencies
- `sonarcloud[bot]` - Code quality
- Any user with `[bot]` suffix or `type: "Bot"`

## Example Replies

**Fixed:**
```
> 🤖 **AI-authored** · Codex · not reviewed by @<saje>
>
> Fixed in commit abc123.
```

**Deferred (Codex decided):**
```
> 🤖 **AI-authored** · Codex · not reviewed by @<saje>
>
> Acknowledged. This role doesn't exist yet in the customer-access org since we're bootstrapping.
> It will be added in Phase 3 when state management infrastructure is set up.
```

**Deferred (Saje decided):**
```
> 🤖✅ **AI-authored** · Codex · approved by @<saje>
>
> Acknowledged. Deferring to Phase 3 per project scope.
```

**Not applicable:**
```
> 🤖 **AI-authored** · Codex · not reviewed by @<saje>
>
> This doesn't apply here. The customer-access org uses a different state backend
> pattern than ddog: the emissary role has direct S3 access.
```
