---
name: cloud-accounts-primary-oncall
description: Cloud Accounts Primary On-call weekly Obsidian sync. Use when user invokes /cloud-accounts-primary-oncall or asks to sync the primary on-call note, pull cloud account creation tickets from CLOUDA or quota requests from CAPA, or capture Slack threads where Saje or @cloud-accounts-oncall was tagged in cloud-accounts-support, or requests in cloud-quota.
---

# Cloud Accounts Primary On-call Weekly Sync

Manages the weekly Cloud Accounts Primary On-call Obsidian note by pulling unassigned `Cloud Account Request` tickets from the CLOUDA Jira board, unassigned quota requests from the CAPA Jira board, Slack threads in `cloud-accounts-support` where Saje or `@cloud-accounts-oncall` was @mentioned, or Saje replied, and request threads in `cloud-quota`. Run via `/cloud-accounts-primary-oncall`.

## Config

- **Obsidian Ops folder**: `/Users/saje.liese/Obsidian/Tech-2/Datadog/Ops/`
- **Template**: `/Users/saje.liese/Obsidian/Tech-2/Extras/Templates/🌧️ Cloud Accounts Primary On Call.md` — **always read this file fresh at runtime; never inline its contents**
- **JIRA (accounts)**: CLOUDA project, `issuetype = "Cloud Account Request"`, unassigned, status ≠ Done/Closed/Resolved/Cancelled
- **JIRA (quotas)**: CAPA project, `labels = quota-management`, unassigned, status ≠ Done. CAPA is also the Capacity/Quota team's project backlog; only the `quota-management` label marks quota requests
- **Slack channel (accounts)**: `cloud-accounts-support` (`C08MPTABY23`) — **only threads where Saje (`U01D2L9K04T`) or the `@cloud-accounts-oncall` group (`S08BU18JQ0J`) was @mentioned, or Saje replied** (not a general channel digest)
- **Slack channel (quotas)**: `cloud-quota` (`C0A0P6WBZBP`) — the topic names `@cloud-accounts-oncall` as the interrupt handler, so **every request thread** counts, mentioned or not
- **On-call roles**: one person is the **IH** (interrupt handler, `@cloud-accounts-oncall`): Slack triage, access, PR reviews and quotas during business hours. Another is **Primary**: the 24/7 pager, who doesn't watch Slack and handles account creation. A third member covers **ITAR** (gov). Saje often holds only one of these roles, so tag every item with its role, and leave items in roles she doesn't hold out of the note and the report: she doesn't need them (Saje, 2026-12-21). Source: [Escalations, On-Call Rotations and SLOs](https://datadoghq.atlassian.net/wiki/spaces/CLOUDA/pages/4673569611)

---

## Step 1: Determine the Week

Compute Monday and Sunday of the **current calendar week**.

Find the current week's existing IH note in `/Users/saje.liese/Obsidian/Tech-2/Datadog/Ops/`, including renamed files: glob `🌧️*.md`, then match frontmatter `date_start` in Monday–Sunday and template `[[🌧️ Cloud Accounts Primary On Call]]`. The filename need not contain `Primary Oncall`. If more than one matches, resolve the active note from its links and current-state summary before writing; never silently create a duplicate.

- **Match found** → **update mode**. Use that file exactly as named; do not rename.
- **No match** → **create mode**. Filename:
  ```
  /Users/saje.liese/Obsidian/Tech-2/Datadog/Ops/🌧️{YYYY-MM-DD} - Cloud Accounts Primary Oncall.md
  ```
  where `{YYYY-MM-DD}` is Monday's date.

---

## Step 1.5: Find Who Holds Each Role

Look this up on every run, because rotations hand over mid-week:

- **IH and ITAR**: the newest `set the channel topic` post in `cloud-accounts-support`, e.g. `IH: <@U01D2L9K04T|Saje> :govcloud: ITAR: <@…>`. The topic bot sets `IH: None` every night outside office hours (about 19:06 to 09:06), so `None` says nothing new about who is IH: keep the name in the note, leave `ih` out of any `window.json` update, and look at the schedule below only when the note has no IH.
- **Primary**: the Datadog On-Call schedule `Cloud Accounts - Primary [PN2GXAR]`. The Datadog MCP may be signed out, so call the API through `dd-auth`; the single quotes keep the keys out of the transcript:
  ```bash
  dd-auth --domain app.datadoghq.com -- sh -c 'curl -sf -H "DD-API-KEY: $DD_API_KEY" -H "DD-APPLICATION-KEY: $DD_APP_KEY" "https://api.datadoghq.com/api/v2/on-call/schedules/3b7118c5-b12e-4a9e-ade8-6ce97f759af6/on-call?include=user"' | jq -r '.included[].attributes.name'
  ```
  The IH shift is schedule `48b26f55-f8bf-41ef-a153-1c3627f95b92` (`Cloud Accounts - Office Hours Support`). Use it only when the topic says `None` and the note has no IH, since it covers one shift, not the week. If a lookup prints nothing (login expired, API error), keep the names already in the frontmatter and say so in the report, instead of blanking the role.

Write the names into the frontmatter (`ih:`, `itar:`, `primary:`, linking `[[👤First Last]]` when that people note exists) and into the `# Current Tasks` headings (`## 🙋 IH: {name}`, `## 🛂 ITAR: {name}`, `## 🧑‍🚀 Primary: {name}`). Keep a heading and its `tasks` block only for the roles Saje holds; delete the others, and remove any task lines tagged only with roles she doesn't hold. Older notes that have a single `tasks` block under `# Current Tasks` get her roles' blocks instead (copy them from the template).

---

## Step 2: Create or Open the Page

### Create mode

1. Read the template fresh.
2. Ask the user: *"What's the link to last week's handoff?"*
3. Drop the `<%* … %>` Templater block. Substitute variables:
   - `gcDate` / `date_start` → Monday's date
   - `date_end` → Monday + 5 days (Saturday)
   - Place the handoff link under `# Last Week`
4. Write the file. Proceed with Steps 3–7.

### Update mode

Read the file into memory. Add new items (Steps 3–5), refresh the status of existing open items (Step 4c), and link it from today's daily note (Step 6). Never remove existing lines.

---

## Step 3: Pull JIRA Tickets

### 3a: CLOUDA account requests

Query CLOUDA via Atlassian MCP. JQL:
```
project = CLOUDA AND issuetype = "Cloud Account Request" AND assignee is EMPTY AND statusCategory != Done
```

For each ticket, determine the **cloud provider** using both methods:
1. Check Jira labels and components.
2. Scan title/description for keywords:
   - `AWS`, `Amazon`, `S3`, `IAM`, `EC2` → **AWS**
   - `GCP`, `Google Cloud`, `BigQuery`, `GCS` → **GCP**
   - `Azure`, `Microsoft`, `AD`, `AAD`, `subscription`, `Standard…Family` vCPU families → **Azure**
   - `L-XXXXXXXX` service-quota codes, `service-quotas`, 12-digit account IDs → **AWS**
   - `OCI`, `Oracle` → bucket under closest match or ask the user (no OCI section in template)
   - Ambiguous → ask the user

Format each ticket as:
```
- [ ] [CLOUDA-XXXX](https://datadoghq.atlassian.net/browse/CLOUDA-XXXX) - [[👤First Last]] / {Team} - {status} 🤖 [{worker}](herdr://agent/{worker}) {role tag} {priority}
```

When the requester is an individual person, link as `[[👤First Last]]`. When it's a team or org unit, use the team name as plain text. In every item format, include the worker link only when assigned; `{worker}` is its local or machine-qualified terminal address.

**Skip** any ticket that already has its own `[CLOUDA-XXXX](…)` task line in the doc. A key that only appears inside a Slack thread description doesn't count.

### 3b: CAPA quota requests

JQL:
```
project = CAPA AND labels = quota-management AND assignee is EMPTY AND statusCategory != Done
```

Without the label, the query returns the whole CAPA engineering backlog (sub-tasks, `tech-debt`, `interrupt-handler` improvement tickets). Those aren't requests, so leave them out. Assigned `quota-management` tickets are already being worked; skip them too.

The summary carries the provider (`AWS quota: …`, `GCP quota: …`, `Azure quota: …`). Take `quota name`, `account name`, and `location` from the description bullets, because Azure summaries leave out the location. Request `description` in the query's `fields`. Most tickets are filed by `Robot Slack SRE` on behalf of Cloud Quota Manager (CQM), so name the quota and account instead of the reporter. Format:
```
- [ ] [CAPA-XXXX](https://datadoghq.atlassian.net/browse/CAPA-XXXX) - `{quota}` on `{account}` ({location}) - {status} 🤖 [{worker}](herdr://agent/{worker}) {role tag} {priority}
```

If a human filed it, add ` - [[👤First Last]]` after `({location})`. If a human-filed ticket has no provider prefix or quota bullets, use Step 3a's provider logic and `{summary} - [[👤First Last]] - {status} {role tag} {priority}`.

**Skip** any ticket that already has its own `[CAPA-XXXX](…)` task line in the doc. A key that only appears inside a Slack thread description doesn't count.

---

## Step 4: Pull Slack Threads

Follow `~/.pi/agent/skills/oncall-orchestrator/slack-scope.md` for discovery and scope. Search from Monday through today unless the incremental rule below applies.

If a live terminal has both `workstreams.role=orchestrator` and `workstreams.kind=oncall` (`hc ls --json --label workstreams.role=orchestrator --label workstreams.kind=oncall`), use this note's frontmatter `synced_oncall:` timestamp as the exclusive activity cutoff. If that key is absent, use the full weekly window; legacy `synced:` is not a cutoff. Page channel messages after it, filter their timestamps client-side, and read only roots with newer activity. Skip full reads of existing `[x]`, `[X]`, and `[-]` lines; when a skipped root has newer activity, append a brief linked activity note beneath the line without changing its marker. After a successful sync, set only `synced_oncall:` to the time the pass began; preserve `synced_admin:` and legacy `synced:` and leave all cutoffs unchanged on failure. Never use `synced:` as this skill's cutoff.

### Classify (both channels)

**Read the full thread before including anything.** Classify each as open or completed:

**Completed** (`[x]`):
- Thread resolved (✅ / :done: / :white_check_mark: reaction, "thanks, that worked!", or otherwise clearly closed)
- Saje or a teammate answered and the requester acknowledged
- Saje or a teammate reviewed/approved a PR

**Cancelled / moved** (`[-]`):
- Saje or a teammate moved it somewhere else: another channel (e.g. the forwarder crossposted it to #cloudops), another team, or Corp IT / a Freshservice ticket
- A PR review request outside the review scope (below)
- Add a sub-bullet comment saying where it went, with a link when there is one

**Open** (`[ ]`):
- Question unanswered or awaiting follow-up
- PR in the review scope, needs review
- Acknowledged but not yet acted on

If Saje creates a Jira ticket from a thread (e.g. via the Jira bot), the work is still ours: keep the item open and add a `📋` sub-bullet naming the ticket.

Determine the cloud provider from context (same keyword logic as Step 3a). If unclear, ask the user.

Format open items:
```
- [ ] [Slack thread]({thread_url}) - [[👤First Last]] - {brief description} 🤖 [{worker}](herdr://agent/{worker}) {role tag} {priority}
```

Include the worker link when an orchestrator assigned a worker; omit it for unowned items. Use the actual local or machine-qualified terminal address for `{worker}`.

`{thread_url}` is the parent permalink: `https://dd.enterprise.slack.com/archives/{channel_id}/p{thread_ts without the dot}`, with no `?thread_ts=` query. Search results link to the matching reply, so convert it.

Format completed items:
```
- [x] [Slack thread]({thread_url}) - [[👤First Last]] - {brief description} ✅ {YYYY-MM-DD}
```

Format cancelled / moved items:
```
- [-] [Slack thread]({thread_url}) - [[👤First Last]] - {brief description} ❌ {YYYY-MM-DD}
	- ➡️ Moved to {where, linked}
```

Sub-bullet comments are tab-indented and start with an emoji: `➡️` moved or not ours, `📋` tracked in a ticket.

Always link the person's name as `[[👤First Last]]`.

**Skip** any thread whose parent ID (`p{thread_ts without the dot}`) already appears in the doc.

#### Priority

Every open request (ticket or thread) ends with an Obsidian Tasks priority emoji. Re-rate open items on each run, because a bump or a new reply changes the rating. Completed and moved items don't need one.

| Emoji | Level | When |
|---|---|---|
| 🔼 | Medium | Normal request, no time pressure. The default. |
| ⏫ | High | Seems urgent: the requester bumped it or pinged Saje, a customer, demo, or incident is waiting, it's past the ~3-day SLA, or CQM refiled a prod quota that's still open (a duplicate CAPA ticket). |
| 🔺 | Highest | Needs doing now: prod is broken or blocked (e.g. master apply failing), a live security exposure, an active incident, or a deadline today. |

**Look at now:** when the item is in a role Saje holds this week, she herself must act or answer now (she was asked directly, or only she can do the step, e.g. a manual apply she owns), and it's ⏫ or 🔺, also set the checkbox to `[!]`. Never use `[!]` on another role's items. Only Saje clears `[!]`: a sync never turns it back into `[ ]`, though it still moves the item to `[x]` or `[-]` when the thread shows it finished.

Name each 🔺 and `[!]` item in the report, and say which ratings changed since the last run.

#### Role

Every task line carries a role tag, placed just before the priority emoji. The `# Current Tasks` blocks filter on these tags:

| Tag | Owns |
|---|---|
| `#oncall/primary` | Account lifecycle: every CLOUDA `Cloud Account Request` ticket (creation and deletion), and Slack asks to create, vend, delete or extend an account, sandbox, project or subscription |
| `#oncall/itar` | Gov work: `:govcloud:` posts, `Cloud Accounts ITAR Ping` threads, and PRs that touch `organizations/aws/gov*` or gov accounts |
| `#oncall/ih` | Everything else in both channels: access requests, PR reviews, questions, manual applies, and all CAPA and `cloud-quota` quota requests |

- A thread that spans two of Saje's roles (e.g. a PR batch with one gov PR, when she is IH and ITAR) gets both tags. It stays open until every ask in it is resolved; when one role's part finishes, drop that role's tag and add a sub-bullet saying what's left.
- Skip items whose only roles are ones Saje doesn't hold: don't write them to the note. A thread that spans her role and another gets only her role's tag, and its line covers only her part.
- Primary doesn't watch Slack. When an account lifecycle ask sits only in a Slack thread, the IH has to hand it to Primary. When Saje is IH and Primary is someone else, that handoff is her task: tag it `#oncall/ih`, with a sub-bullet saying to hand it to Primary, and check it off once it's passed on.
- If Saje holds several roles, everything in them is hers.

#### PR review scope

On-call reviews only cloud-inventory changes under `organizations/` and the Terraform modules those configs source. Before classifying any PR thread, list its files (`gh pr view N -R ddoghq/cloud-inventory --json files -q '.files[].path'`). It's **in scope** when any file is:
- under `organizations/`, or
- under `terraform-modules/{name}/` for a module sourced from `organizations/`. As of 2026-11: `aws-chaos-cloud`, `aws-cloud-perimeter-fed`, `aws-gov-service-allowlist`, `aws-gov-valid-instance-types`, `aws-iam-common`, `aws-iam-human`, `aws-saml`, `aws-sso-account-assignments`, `aws-tfstate`, `azure-automated-log-forwarding`, `azure-emissary-ad-group`, `azure-iam-human`, `gcp-iam-human`, `gcp-log-forwarding`, `gcp-log-pubsub-export`, `gcp-organization`, `gcp-organization-iam`, `gcp-project`, `gcp-restricted-policies`, `nebius-*`, `oci-iam-human-sso`, `oci-tfstate`. For any other module, run `gh search code "terraform-modules/{name}" --repo ddoghq/cloud-inventory --json path`; it counts only if a hit sits under `organizations/`.

Everything else belongs to another team: `managed-iam/`, `domains/`, `datacenters/`, and other repos (dd-source, corpit-lambdas). Find the owner in cloud-inventory's `.github/CODEOWNERS` (the last matching pattern wins). CODEOWNERS names `@ddoghq/compute-cloud-accounts` on a few paths outside `organizations/` (e.g. `terraform_deployment_permission_sets.tf`, `logging-bucket`); those are still out of scope, so name the other owner listed.

- **Mixed PR**: review only the in-scope files, and name them in the description.
- **Out of scope**: `[-]` ending `❌ {date of the request or crosspost}`, with the sub-bullet `➡️ Not ours: only touches {paths}; {owning team} reviews it`.
- The scope covers PR reviews only. Access questions, account creation and deletion, and other asks in the thread stay ours.

### 4c: Refresh existing open items

Under `# Account Requests Tasks`, every task line whose status isn't `[x]` or `[-]` is open (`[ ]`, `[!]`, `[?]`, `[/]`, `[*]`, or any other custom status). Check each one, update it in place, re-rate its priority (see Priority above), and add the role tag if it's missing (see Role above):

- **CLOUDA/CAPA ticket lines:** query the key (`key = CLOUDA-XXXX`, fields `status`, `assignee`, `resolutiondate`, `updated`). If it's Done, change the line to `- [x] … - Done ({assignee first name}) ✅ {resolution date, else updated date}`.
- **Slack thread lines:** re-read every thread whose root had activity in the window (the roots collected by the shared scope). Use the Classify rules above:
  - Completed → change the status to `[x]`, rewrite any "waiting on…" / "needs our review" tail to say what happened (e.g. "we approved and it merged 11/10"), and end the line with `✅ {date it was resolved}`.
  - Moved → change the status to `[-]`, drop the "waiting on…" tail, end the line with `❌ {date}`, and add a `➡️ Moved to …` sub-bullet.
  - Still open but with new facts (a ticket was created, part of it moved) → keep the status and add a sub-bullet comment.
- For PR threads, check the PR state (`gh pr view N -R ddoghq/cloud-inventory --json state,reviewDecision,mergedAt,files`) before marking done, and re-apply the PR review scope: an open PR line that's out of scope becomes `[-]` with a `➡️ Not ours` sub-bullet, and any "needs our review" text in its existing sub-bullets is dropped.
- Use the date of the resolving event (approval, merge, acknowledgement, crosspost), not today's date.
- Keep the existing sub-bullets and any status Saje set by hand (e.g. `[*]` "Reviewing now") unless the thread shows it finished.

---

## Step 5: Write to the Document

Insert items under `# Account Requests Tasks`. Each provider section (`## AWS`, `## GCP`, `## Azure`) keeps this order:

1. **CLOUDA tickets**, directly under `## {Provider}` and above any `###` sub-heading. Insert new ones after the last existing CLOUDA line, not at the end of the section.
2. **`### Slack Mentions`**: `cloud-accounts-support` threads. Create it after the CLOUDA list if it doesn't exist; append at the end of this sub-section, above `### Quotas`.
3. **`### Quotas`**: CAPA tickets and `cloud-quota` threads. Create it last in the provider section if it doesn't exist; append at its end, above the next `##`/`#` heading.

Append new items only within the target sub-section. Change existing lines only as Step 4c describes, and never remove them. Leave `# Handoff`, `## Feedback`, and `# Last Week` (after initial create) untouched for manual entry.

---

## Step 6: Link from Today's Daily Note

Today's daily note is `/Users/saje.liese/Obsidian/Tech-2/Calendar/Daily Notes/{today YYYY-MM-DD}.md`. When it doesn't already link this week's on-call note, add the wikilink as its own line directly under its `# {Weekday} Notes` heading:
```
[[{current IH note filename without .md}]]
```
Leave the rest of the daily note as it is. When today's daily note doesn't exist yet, skip this step and say so in the report (`/morning` creates daily notes).

---

## Step 7: Report

Print a brief summary, opening with who holds each role this week. Cover only items in Saje's roles; leave the other roles' items out:
- New JIRA tickets added (CLOUDA and CAPA, by provider)
- New Slack threads added (`cloud-accounts-support` mentions and `cloud-quota` requests)
- Existing items checked off (`[x]`) or cancelled as moved (`[-]`), with where they went
- PR reviews marked not ours, with the owning team, so Saje can redirect the requester
- Whether today's daily note now links the on-call note
- Anything needing attention (unanswered questions, ambiguous provider, missing info)
- IH handoffs: account lifecycle asks that sit only in Slack and haven't been passed to Primary yet
- Every 🔺 and `[!]` item, and any ratings that changed since the last run
