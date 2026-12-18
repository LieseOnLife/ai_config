---
name: morning
description: Run the morning routine — generate standup + tiered channel digest and add to today's Obsidian daily page.
---

# Morning Routine

Generate standup and channel digests, then append to today's Obsidian daily note.

## Process

### Step 0: Determine Date Range
Check what day today is and when the last Slack Summary was written:
- **Normal weekday (Tue-Fri):** Cover yesterday only.
- **Monday or after a gap:** Check `Calendar/Daily Notes/` for the most recent `*- Slack Summary.md` file. Cover from the day after that summary through yesterday. For example, on Monday cover Friday through Sunday.

Use the full date range for both the standup and all channel reads.

### Step 0.2: Oncall and captures

Use `cloud-accounts-primary-oncall` Step 1.5 to refresh IH and ITAR from the topic and Primary from its schedule independently. A failed lookup is unknown, not an off week; report the missing source and dispatch nothing for an unknown or expired role. Find a live Oncall orchestrator with `hc ls --json --label workstreams.kind=oncall`; if present, report its address and send it the fresh role results and end times using `hc send -- <target> "$msg"` with `msg` built from a single-quoted heredoc or fixed format.

After each successful lookup, pipe every looked-up role as JSON into `~/.pi/agent/skills/oncall-orchestrator/scripts/window-write.sh`, for example: `printf '%s\n' '{"roles":{"ih":{"confirmed":true,"start":123,"end":456}}}' | ~/.pi/agent/skills/oncall-orchestrator/scripts/window-write.sh`. Set `confirmed:false` when Saje does not hold the role or it has expired. The helper takes the same kernel lock as the supervisor and atomically merges each supplied role into `~/.local/state/oncall/window.json`; never write that file directly. Use actual numeric Unix seconds. For a topic-only role, retain the earliest time it was first confirmed this week as `start`; never move it forward on refresh, except when the week's `wrapped` marker lists that role and Saje holds it again: then use the current time as `start`. Topic-only roles end Sunday; don't invent schedule endpoints. Preserve prior roles on lookup failure, but dispatch nothing for an unknown role. The supervisor uses the window to restart during confirmed roles.

Run `~/.pi/agent/skills/oncall-orchestrator/scripts/start.sh` (the shared guarded launcher uses `open-tab.sh --host herdr --agent omp` and the orchestrator overlay). Report its returned address. If Saje holds no role, start nothing. If Herdr is unavailable, report the launch command and do not claim it started.

Count unchecked capture lines plus every `🚩 staged` line (checked or not, a staged change waits for an interactive `/evening`), and include `Captures waiting for /evening: N` in the final reply. A missing note means zero:

```sh
file="$HOME/Obsidian/Tech-2/Topics/🎣 Captures.md"
if [[ -f "$file" ]]; then grep -Ec '^[[:space:]]*(🚩[[:space:]]*)?-[[:space:]]+\[( \]|[xX]\][[:space:]]+🚩 staged)' "$file" || true; else echo 0; fi
```

### Step 0.5: Catch Up AI Sessions
For each weekday in the Step 0 range, open `Calendar/Daily Notes/YYYY-MM-DD.md`. If the note exists and has no `### 🤖 AI sessions` section, `/evening` didn't run that day. Run step 2 (AI sessions) of the `evening` skill for that date. Skip its questions, the summary and the stuck-task check. List the days you caught up in the final reply.

### Step 1: Today's Meetings

Fetch today's calendar events and create / link meeting notes before generating the standup.

**1. Fetch events** with the Google Calendar MCP (`datadog-google-calendar`). Ping it first; if it's unavailable, handle it the way Step 1.5 step 0 describes. Call `list_events` on the primary calendar with `time_min`/`time_max` set to today's local midnight and tomorrow's (RFC 3339 with the America/New_York offset) and `max_results` 100. Keep an event only when:
- its `status` isn't `cancelled`,
- your own attendee entry (`saje.liese@datadoghq.com`) has `responseStatus: accepted` (this drops declined, tentative and unanswered invites), and
- it has at least one other attendee and a start time (this drops personal blocks such as Home, Lunch and Review Day, and all-day events).

For each event, use `summary` (title), `start`, `organizer.email` and the other attendees' emails.

De-dupe events by `title + start time`.

**2. Classify each event.** Normalize the title (strip leading emojis, trailing ` (from #channel)`, extra whitespace).

**Always use the attendee list to disambiguate generic titles** (e.g. "Catchup!", "Sync", "Chat", "Quick chat", "1:1"). For generic titles, identify the non-self attendee(s) and search `Calendar/Meetings/` for a parent that mentions them by name. Never assume a generic title maps to a specific recurring parent without confirming via attendees.

For specific titles, search `Calendar/Meetings/` for a recurring parent file `📢 *<normalized-title>*.md` (case-insensitive substring match).

- **Parent found AND attendees match** → recurring. Use that parent's title.
- **No parent, or attendees don't match** → treat as one-off, name it `📣 YYYY-MM-DD - <Title> with <Person>.md` so it's promotable. Surface it in the summary at the end so the user can promote it later if it actually recurs.

**3. Create the occurrence file** at `Calendar/Meetings/📣 YYYY-MM-DD - <title>.md`, where `<title>` is:
- Recurring: `📢 <Parent Title>` (e.g. `📣 2026-05-13 - 📢 Samra 1-1.md`)
- One-off: the normalized event title

Skip if the file already exists. Use the template at `Extras/Templates/📣 Meeting.md` as the source of truth for the body — read it fresh each run, then substitute:

- `<% meetingDate %>` → today's date (`YYYY-MM-DD`)
- The Templater header (the `<%* ... -%>` block that prompts for title and renames the file) is **not** copied — you're creating the file directly at the final path.
- Populate frontmatter fields:
  - `date:` → `YYYY-MM-DD`
  - `meeting:` → `"[[📢 <Parent Title>]]"` for recurring, blank for one-off
  - `people:` → attendees as `[[👤First Last]]`, from the event's attendee emails (optional)

Do **not** inline the template body in this skill — always read `Extras/Templates/📣 Meeting.md` from the vault so template edits flow through automatically.

**4. Append to the recurring parent** (recurring events only). Insert directly after the `![[Meetings.base#📢Meetings within a Recurring]]` embed line:

```markdown
# [[YYYY-MM-DD]] 
![[📣 YYYY-MM-DD - 📢 <Parent>#Overview]]
```

Skip if a section with today's date already exists in the parent.

**5. Update today's daily note** `>[!meetings]` callout. For each meeting:
- Recurring → `> [[📢 <Parent Title>]]`
- One-off → `> [[📣 YYYY-MM-DD - <Title>]]`

De-dupe against any wikilinks already in the callout. Preserve any lines the user has already added.

**6. Summarize** at the end of this step: list each meeting handled, whether it was recurring or one-off, and flag any one-offs that look like they might warrant a recurring parent.


### Step 1.5: Fill In Past Meeting Notes

For every day in the Step 0 date range, fill in that day's meeting notes from the AI summaries Zoom and Google Meet send after each meeting. Run this after Step 1 so today's notes exist, and before the standup so you can add decisions and outcomes from these recaps to the standup's Done/Doing items.

**0. Check the MCP servers first.** Step 1.5 needs `datadog-gmail` (Zoom and Gemini emails), `datadog-google-workspace` (Gemini docs) and `datadog-google-calendar` (past days' events). Call each server's `ping` tool. A server is unavailable if its tools are missing or the ping fails (disabled, disconnected, or OAuth expired).
- **Interactive run:** ask Saje (with the ask tool) to load each unavailable server, naming it and the fix: `/mcp enable <name>` if it's disabled, `/mcp reauth <name>` if auth expired, otherwise `/mcp reconnect <name>`. Offer **Retry** and **Skip** as the options. When she picks Retry, ping again; if it still fails, ask again. If she skips, run Step 1.5 with what's available (e.g. Zoom only, without `datadog-google-workspace`), or skip it entirely without Gmail. Never skip silently.
- **`scheduled-headless` run:** don't block. Add this once to today's daily note: `- [!] Load the <name> MCP (/mcp reconnect <name>) and re-run meeting notes for <date range> ➕ YYYY-MM-DD`. Then continue with what's available.
- List any unavailable server and how it was handled in the Step 1.5 report.

**1. Collect the summaries.** Search the whole range plus today, because emails can arrive hours later:
- **Zoom:** in Gmail (`search_messages`, then `get_message`), `from:no-reply@zoom.us subject:"Meeting assets for" after:<first day, YYYY/MM/DD> before:<tomorrow, YYYY/MM/DD>`. The body is HTML, so strip the tags and keep the "View in Zoom" link (`datadog.zoom.us/launch/hub?type=summary&mid=…`) and each `tasks.zoom.us?…&stepId=…` link next to its next-step text. The sections are *Quick recap*, *Next steps* (grouped by owner) and *Summary* (topic headings), and the attendees are listed at the end.
- **Google Meet:** in Gmail, `from:gemini-notes@google.com after:<first day, YYYY/MM/DD> before:<tomorrow, YYYY/MM/DD>`. The subjects look like `Notes: “<title>” <Mon D, YYYY>`. Read the full notes from the Drive doc named `<title> - YYYY/MM/DD HH:MM TZ - Notes by Gemini`. Find it with `search_files` (`name contains 'Notes by Gemini' and mimeType = 'application/vnd.google-apps.document' and modifiedTime > '<first day, YYYY-MM-DD>T00:00:00'`). Drive needs hyphenated dates, and meetings someone else organized also leave an unreadable shortcut with the same name. Read the doc with `get_doc_as_markdown`.
- List each day's calendar events so you can tie a summary to its meeting by title and start time. Use the same Google Calendar MCP call as Step 1 (`list_events` with `time_min`/`time_max` for that day). Zoom subjects use the raw calendar title (e.g. `⛵Mentoring-the-Ship`, `Cloud Accounts: Ops Review/Oncall Handoff`), not the note name.

**2. Find the note.** Glob `Calendar/Meetings/📣 YYYY-MM-DD - *` for the meeting's date. Match on title words, recurring parent and attendees, not the exact filename Step 1 created, because Saje often renames notes (e.g. drops ` with <Person>`). For generic titles, confirm by attendees, as in Step 1. If the meeting has no note (accepted late, or not created that morning), create it under Step 1's rules **using the meeting's date, not today's**. For a recurring parent, insert its `# [[YYYY-MM-DD]]` section in reverse-date order, below any newer dates. Add it to that day's `>[!meetings]` callout if that daily note exists. Use the daily-note fallback only when a summary can't be matched to a calendar event, or matches more than one: append it to that day's daily note under `## 🤖AI notes - <meeting title>`.

**3. Write `## 🤖AI notes`** at the end of the `# Overview` section: after anything already there and before the next `#` heading (e.g. the full template's `# Notes`), so the parent's `#Overview` embed shows it. **Never change Saje's own notes.** Skip a meeting whose note already has `## 🤖AI notes` (or whose daily-note fallback already has `## 🤖AI notes - <that title>`), so re-runs never duplicate. If the note's frontmatter has no `authorship`, or has `authorship: human`, set `authorship: mixed`. Layout:

```markdown
## 🤖AI notes
_Zoom summary ([view in Zoom](<hub link>)). Attendees: <names, rooms>._

### Quick recap
<one tight paragraph>

### Next steps
- [ ] [<Saje's action>](<tasks.zoom.us link>) #week/YYYY-Www
- [i] [[👤First Last]] [<someone else's action>](<tasks.zoom.us link>)

### Summary
#### <Topic>
<2–4 short sentences>
```

- For Gemini, start with `_Gemini notes ([doc](<doc link>)). Attendees: …_` and use the doc's *Summary*, *Next steps* and *Details*.
- **Rewrite rather than paste.** Use short, plain sentences, refer to Saje as "you", and cut small talk (laptops, injuries) unless it matters.
- **Fix obvious transcription errors** (e.g. "Databricks"/"Cavum"/"Sage" → Datadog/CAVM/Saje) and say so in the italic line.
- **Rooms:** Zoom lists conference rooms as attendees (e.g. `NYC 17.06 Marigold`). Use a person's name only when the summary names them (e.g. "Roashan (NYC)"). Otherwise write `NYC room (attendee unclear)`.
- **Action items:** for Saje's own, use `- [ ]` (`- [!]` if urgent or blocked), tagged with the current week (`#week/YYYY-Www`). They appear on the weekly page through its live query, so never copy them onto the weekly page. Note any that repeat an older meeting's open item, e.g. "carried over from 10-19". For everyone else's, use `- [i] [[👤Person]]`, grouping one person's items on a single line joined with ` · `. Link a follow-up to its next meeting when one is scheduled (`→ [[📣 YYYY-MM-DD - …]]`).

**4. Summarize** in the final report: each note filled in, each one with no summary (e.g. Meet calls without Gemini, or in-person meetings), and Saje's new action items.

### Step 2: Generate Standup
Generate the standup from the date range above using the Slack MCP server. Use `slack_search_public_and_private` with `from:me` and date filters (e.g., `from:me after:YYYY-MM-DD before:YYYY-MM-DD`) to find your own activity, and `slack_read_channel` to pull context from relevant threads. Summarize what you did, what you're doing, and any blockers, each with a Slack permalink where there's a relevant thread.

### Step 3: Read DMs
Search for DMs received during the date range using `slack_search_public_and_private` with `to:me` and date filters (e.g., `to:me after:YYYY-MM-DD before:YYYY-MM-DD`).

- Group messages by sender
- For DM threads with multiple back-and-forth messages, summarize the conversation rather than listing every message
- Skip automated/bot DMs unless they contain something actionable
- If a DM conversation is long, use `slack_read_channel` with the sender's user ID to get the full context
- Include Slack permalinks for each conversation so you can jump straight to it
- Apply the same status markers as channel digests (use sparingly)

### Step 3.5: Record Slack Conversations (subagent, runs alongside Step 4)
Significant Slack conversations become `💬` meeting notes with a verbatim transcript. The spec lives in `~/.pi/agent/skills/slack-conversations/SKILL.md`, and the `slack-scribe` subagent carries it out, so the main session never loads the raw transcripts.

1. **Build the candidate list** from Steps 2–3 (`from:me` and `to:me` results). Include every human DM or group DM with messages in the range, and every channel thread Saje posted in. Use one line per conversation: `channel_id | thread_ts or - | participants | one-line hint`. Don't pre-filter beyond dropping bots; the subagent applies the qualify rules.
2. **Dispatch** one `slack-scribe` task with the date range and the candidate list, then go straight on to Step 4. Don't wait. Saje's Slack calls are rate-sensitive, so keep your own Step 4 channel reads at most 3–4 concurrent while the scribe runs.
3. **Before Step 5**, collect the scribe's report table (wait for it if it hasn't finished). In the Slack Summary, every DM or channel bullet about a recorded conversation (created, continued or unchanged) also links its note: `— [[💬 YYYY-MM-DD - <title>|notes]]`.
4. **If the scribe fails or Slack is unavailable,** write the Slack Summary anyway and add this once to today's daily note: `- [!] Re-run /skill:slack-conversations for <date range> ➕ YYYY-MM-DD`.
5. List each conversation in the final report as **created**, **continued**, **unchanged** or **skipped** (with the reason), plus Saje's new action items from those notes.

### Step 4: Generate Tiered Channel Digests
Read each channel via the Slack MCP server (`slack_search_channels` to resolve the channel ID, then `slack_read_channel` with date-range filtering) and summarize threads, decisions, and action items. Generate digests in 3 tiers:

**Core** (full digest — summarize threads, decisions, action items):
Channels: cloud-accounts-team, cloud-platform, cavm-dev, transcendent, basement, infra-all, dc-automation, engineering-sales-tackle-collab, account-microchipping

**Ops** (flag anything needing attention):
Channels: cavm-ops, cloud-accounts-conductor, cloud-accounts-ops, cloud-accounts-support, cloudops

**Secondary** (headlines only — brief 1-liner per notable message):
Channels: cloud-accounts-finops-connect, trex-stacks, cloud-foundations-security-collab, homelab, rainbowdogs, rainbowdogs-committees, snippets, unifi, aws-org-modernization, computers, eng-backroom, obsidian-md, eng-announcements, claude, uk1-dc-deployment

For secondary channels, only include channels that had notable activity. Use separate bullet points when relevant.

### Step 5: Format as Obsidian Callouts
Combine all output into this format.

**Formatting rules:**
- Callouts use `>[!type]` (no space between `>` and `[`). All continuation lines use `>` prefix.
- Channel names must be **hyperlinks** to the Slack channel, not `#channel-name` (which creates Obsidian tags). Format: `[channel-name](https://dd.slack.com/archives/CHANNEL_ID)`
- **Omit channels with no notable activity.** Do not include "Quiet" entries — just skip them entirely.
- **Deduplicate cross-posted items.** If the same message, PR, or topic appears in multiple channels, include it only once — in the highest-tier channel where it first appears (Core > Ops > Secondary). Skip the duplicate in lower tiers.
- When someone is mentioned, link them as `[[👤First Last]]` (e.g., `[[👤Pierre Peronnet]]`). Use full names where known.
- Include links to Slack threads, PRs, Confluence pages, etc. inline. Capture permalinks during the channel read step.
- **Every item must have a Slack permalink** so the user can jump straight to the thread. This applies to standup Done/Doing items, channel digest bullets — everything.
- Use bullet points for channel summaries — each notable item gets its own bullet.
- Secondary headlines can have **separate bullet points** when there are multiple notable items (not forced to one line).
- Secondary channels must also include **hyperlinks** to the Slack channel, same as core/ops.
- **Status markers**: Most items should use plain `- ` bullets. Reserve custom checkbox statuses for items that truly stand out — use sparingly (a few per digest, not on every line). Available markers:
  - `- [f]` **fire** — urgent, blocking, or severe issues
  - `- [!]` **important** — action items or decisions requiring your attention
  - `- [?]` **question** — open questions needing answers
  - `- [I]` **idea** — insightful posts, useful analysis, novel approaches
  - `- [k]` **key** — key decisions made by the team
  - `- [w]` **win** — promotions, milestones, team wins
  - `- [>]` **forwarded** — items delegated or handed off to someone
  - `- [b]` **bookmark** — useful resources, docs, or tools worth saving
  - `- [i]` **information** — FYI announcements, policy changes, informational posts
  - If everything is marked, nothing stands out. Be selective.
- **False-positive prevention for `[!]` and `[?]`** — these are the markers Saje actually scans for action. If you mark too many, they get cancelled (`[-]`) and the signal degrades. Apply these rules strictly:
  - **`#cloud-accounts-support` questions default to plain `- ` bullets**, not `[?]` or `[!]`. The oncall handles routine support. Only escalate to `[!]` if Saje is @mentioned by name in-thread, or oncall has explicitly escalated to her, or it touches code/decisions only she owns (e.g., CAVM internals she authored).
  - **Homelab / computers / claude / unifi / obsidian-md / rainbowdogs / snippets / eng-backroom** — never `[!]` or `[?]`. Use plain bullets, or `[i]` / `[b]` / `[I]` if genuinely interesting.
  - **Status updates and FYI threads in group DMs** (Eyal/Tanya/Samra/Andy ownership-migration channel, etc.) — plain bullets unless there's a direct ask of Saje. "Eyal flagged X is blocked" is `[i]`, not `[!]`.
  - **`[?]` only when Saje is the most likely answerer** — not for open team-wide questions or oncall-routable questions. If anyone else on the team would answer it first, it's a plain bullet.
  - **Cross-team PR review pings** → `[!]` only if Saje is named on the PR or it lands in a channel where she's a default reviewer (cloud-accounts-team, cavm-dev, cloud-platform). Drive-by LFRs in cloudops/support → plain.
  - **Rule of thumb:** before marking `[!]` or `[?]`, ask "would Saje cancel this with `[-]`?" If yes, downgrade to plain.

The file starts with `# Slack Summary` (from the template), then a tasks block (all statuses, no filter), then the content below. Use `## Section` headers to separate standup and each tier. Each channel is a `### heading` inside its callout.

```markdown
# Slack Summary

(tasks block from template)

## Standup
>[!summary] Standup - YYYY-MM-DD
>**Done:**
>- [item with PR/Jira links] — [thread](slack-permalink)
>- [item without a notable thread, no Slack link needed]
>**Doing:**
>- [items — add Slack link if there's a relevant thread]
>**Blockers:** None

## DMs
>[!quote]+ Direct Messages
>### [[👤Person Name]]
>- [!] Asked about [topic/request](url) — [thread](slack-permalink)
>- Shared [info/update](url) — [thread](slack-permalink)
>### [[👤Person Name 2]]
>- Quick question about [topic] — [thread](slack-permalink)
>(only include people who sent DMs — skip if no DMs in the date range)

## Core Channels
>[!info]+ Core Channels
>### [channel-name](https://dd.slack.com/archives/CHANNEL_ID)
>- [[👤Person Name]] did [routine thing with link](url)
>- [k] [[👤Person Name]] decided [key decision](url) — [thread](slack-permalink)
>- [w] [[👤Person Name]] promoted to Senior Engineer!
>- [I] [[👤Person Name]] posted [insightful analysis](url) — [thread](slack-permalink)
>### [channel-name-2](https://dd.slack.com/archives/CHANNEL_ID)
>- [f] [[👤Person Name]] flagged [urgent/blocking issue](url) — [thread](slack-permalink)
>- [!] [[👤Person Name]] needs [action from you](url) — [thread](slack-permalink)
>- [?] [[👤Person Name]] asking about [open question](url)
>(continue for each core channel WITH activity — skip quiet channels)

## Ops Channels
>[!warning]+ Ops Channels
>### [channel-name](https://dd.slack.com/archives/CHANNEL_ID)
>- [i] Normal deployment activity — all services healthy
>- [f] [[👤Person Name]] flagged [urgent/blocking issue](url) — [thread](slack-permalink)
>- [!] [[👤Person Name]] needs [action required](url)
>- [?] [[👤Person Name]] asking about [unresolved ops question](url)
>(continue for each ops channel WITH activity — skip quiet channels)

## Secondary
>[!note]+ Secondary (Headlines)
>### [channel-name](https://dd.slack.com/archives/CHANNEL_ID)
>- [i] [[👤Person]] shared [policy change announcement](url)
>- [b] [[👤Person]] shared [useful resource/tool](url)
>### [channel-name-2](https://dd.slack.com/archives/CHANNEL_ID)
>- [w] [[👤Person]] achieved [milestone/win](url)
>- [I] [[👤Person]] posted [insightful analysis](slack-permalink)
>(only channels with notable activity)
```

### Step 6: Write to Slack Summary File
**Always write the file directly — do not show a preview or ask for confirmation.**
The digest goes in a **separate file** that is embedded in the daily note via the Daily Note template.

**File location:** `Calendar/Daily Notes/YYYY-MM-DD - Slack Summary.md`

**Use the Slack Summary template** from `Extras/Templates/Slack Summary.md`. The file should have:
- Frontmatter: `weekday`, `date`, `type: slack_summary`, `template: ["[[Slack Summary]]"]`, `tags: [🐶]`, `authorship: ai`
- A tasks block at the top (no status filter — shows all statuses)
- Then all the formatted callouts

Write the file directly using the Write tool to the vault path:
```
/Users/saje.liese/Obsidian/Tech-2/Calendar/Daily Notes/YYYY-MM-DD - Slack Summary.md
```

The Daily Note template automatically embeds `![[YYYY-MM-DD - Slack Summary]]` on weekdays, so no need to touch the daily note.

If the Slack Summary file already exists for today, warn and ask whether to overwrite or skip.

### Step 6.5: Weekly Dashboard
After the Slack Summary is written, read `~/.pi/agent/skills/weekly/SKILL.md` and follow **Morning Integration**. Preserve the `scheduled-headless` argument when present. This pass links today's daily note, imports only new actionable Slack/DM work, or handles a missing weekly page exactly as that skill specifies. Skip any Slack/DM action that Step 3.5 already recorded as a checkbox or `Tracked on` bullet in a `💬` note: week-tagged ones already reach the weekly page through its live query. Failure here must not undo the Slack Summary.

### Step 6.6: Retro Trends
Run this after Step 6.5 finishes: it reads the current week's page, which Step 6.5 updates. Pick each meeting note Step 1 handled today whose title or `meeting:` link contains `retro` (case-insensitive) and that doesn't already have `## 📈 Trends since last retro`. Dispatch one subagent per note. Each subagent reads `~/.pi/agent/skills/retro-trends/SKILL.md`, writes the section into that note only, and returns the skill's §4 report. Wait for them before Step 7.

If a subagent fails, the main session adds this to today's daily note, unless an open copy for that note is already there: `- [!] Re-run /skill:retro-trends for [[<retro note>]] ➕ YYYY-MM-DD`. Failure here must not undo the Slack Summary.

### Step 6.7: Check for a Newer GPT on the Gateway
Read `~/.pi/agent/skills/gpt-upgrade/SKILL.md` and follow it. When the gateway serves a newer GPT than the pins, or a pinned model was retired, it moves every machine and pin in one pass and opens one ai_config PR. Put its one-line report in the final reply.

### Step 7: Done
Do **not** offer to post the standup to Slack. Include Step 0.2's Oncall result and capture count, Step 1's meeting list, Step 1.5's notes report, Step 3.5's Slack-conversation report, Step 6.6's retro-trends headlines (window and length, plus missing sources) and Step 6.7's GPT pin line in the final reply.

## Channel Configuration
To update channels, edit this file directly. The three tiers are:
- **Core**: Your team's primary channels — full summaries
- **Ops**: Operational channels — alert-focused
- **Secondary**: Channels you monitor — headlines only
