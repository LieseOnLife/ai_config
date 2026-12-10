---
name: ai-authored-pr-replies
description: "Informational Slack drafts, PR comments, and review or thread replies an agent writes for Saje: whole body in a blockquote under a 🤖 AI-authored header. PR-review requests stay in her own voice."
x-omp-provenance:
  generator: manage_skill
  updated: 2026-12-10T22:17:08.435Z
  sessions:
    - 01a261e7-964c-771f-8601-9c40fd6ce1c6
  projects:
    - /tmp
---

# AI-authored drafts and replies

Saje keeps her words and agent-written words visually apart. Readers take text outside a blockquote as hers; the 🤖 header tells them the quoted words are AI-written. She still sends every Slack draft and approves every reply to a person (AGENTS.md, "No person hears from an AI"). The format labels whose words they are, not who sends them.

## Pick the voice
- **Informational → robot format.** Status updates, findings, explanations, answers to questions, CI or review results, replies to review comments, bot replies the post-push protocol posts, and edits to an earlier agent-written comment (re-quote the whole body).
- **PR-review request → Saje's voice.** A post asking people to review a PR (e.g. in #cloudops, #cloud-accounts-support, or a team channel) is plain text: no blockquote, no header. Write it as her, with the `de-aiify` checklist.
- **Both in one draft:** the review ask in her voice first, then the informational part in robot format below it.

## Robot format
- The first line is the 🤖 header.
  - Slack: `> 🤖 **AI-authored**`.
  - GitHub: the header also names the model and says whether Saje saw the reply: `> 🤖 **AI-authored** · <model> · not reviewed by @<saje>`, or `> 🤖✅ **AI-authored** · <model> · approved by @<saje>` only when she approved that reply or its draft. `@<saje>` is `saje-liese_ddog` on `ddoghq`/`DataDog` repos and `LieseOnLife` on personal ones. `/review-pr-comments` has the full set of reply templates.
- Every line starts with `>`, including blank lines, list items, tables, and code fences. The whole body sits inside the quote, header and all.
- Saje's own words go outside the quote, above or below it, with no header.

### Slack draft
The Slack MCP tools take standard markdown (the `## Slack` section of AGENTS.md): `**bold**`, `[text](url)` links, bullets in place of tables.
```
> 🤖 **AI-authored**
>
> **Status:** the change is up for review in [repo#123](https://github.com/org/repo/pull/123).
>
> - `project-a`: closed, recoverable for 30 days
> - `project-b`: closed
>
> Nothing else depends on either project.
```

### GitHub comment or reply
```markdown
> 🤖 **AI-authored** · Claude Opus · not reviewed by @saje-liese_ddog
>
> @reviewer-login Short answer first.
>
> - Detail one.
> - Detail two.
>
>   | Table | Too |
>   |---|---|
>   | rows | quoted |
```

### Review request (Saje's voice)
```
Could someone review [repo#123](https://github.com/org/repo/pull/123)? Small Terraform change, closes two unused projects 🙏
```

## PR descriptions
PR descriptions follow the `create-pr` template, whose 🤖 footer already marks them AI-written; they are not quoted unless Saje asks.

## Checking
Every line of a robot-format body starts with `>`. Both checks print `unquoted lines: 0` when it does.

Slack draft, before creating it:
```bash
printf '%s\n' "$draft" | awk '$0 !~ /^>/ {bad++} END {print "unquoted lines:", bad+0}'
```
Posted PR comment (for inline review comments, use `pulls/comments/<id>`):
```bash
gh api "repos/<owner>/<repo>/issues/comments/<id>" -q .body | awk '$0 !~ /^>/ {bad++} END {print "unquoted lines:", bad+0}'
```
