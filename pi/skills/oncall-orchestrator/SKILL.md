---
name: oncall-orchestrator
description: Run Saje's Oncall week: watch changed Slack, Jira and review requests, assign one worker per item, maintain the IH note and hand off at the end of her role window.
---

# Oncall orchestrator

## 1. Start or resume

Your job is to get Oncall work done, interrupt Saje only for actions she must take, and keep the IH note a clean queue (section 6). Most wakes need nothing from her.

Follow the `orchestrator` skill first: set `workstreams.role=orchestrator`, `workstreams.kind=oncall` and `workstreams.project=Oncall` on `$HC_TERMINAL_ID` on every start and resume, name the tab 🎻, and run on the laptop in `📟 Oncall: 🎻Orchestrator` with `~/.omp/agent/orchestrator.yml` (it pins GPT-6.2 Sol at medium effort; switch to high with `agent://<id>/effort` only for an ambiguous or irreversible call). If another live Oncall orchestrator exists, report its address and stop this one.

Look up IH, ITAR and Primary independently using `cloud-accounts-primary-oncall` Step 1.5, even if `/morning` provided roles; use the schedule's role-window end for each role, or next Monday 00:00 local for a role known only from the topic. If a lookup fails, retain the note's last known role and report the failed source, but dispatch no new work for that unknown role. Repeat at handover and on each timer event. The laptop supervisor maintains the `🎻 Oncall roles` sentinel, a small omp session running `role-watch.sh` as an asynchronous bash job without a model reading Slack. It checks IH and ITAR every 30 minutes between 07:00 and 22:00 local, including midday handovers, refreshes Primary at most every two hours and runs the guarded launcher. Outside those hours it waits. Run only while Saje holds a confirmed role. On first start record the current Unix time; on every start and resume run the existing `cloud-accounts-primary-oncall` and `cloud-admin` weekly syncs before starting the watcher, preserving user-set markers and text in both notes. Correlate Slack links, Jira keys and PR URLs in the seeded notes and every new source event before claiming an item: one underlying ask gets one worker even when multiple sources report it.

Then prune, on every start and resume, before starting the watcher. Check each `items.tsv` row and every live Oncall tab (`hc ls --table | rg -i oncall`, including earlier weeks' tabs) against its source: PR state and review decision, Jira status, newest Slack thread reply. An item is no longer relevant when its PR merged or closed, its required review is already satisfied by someone else, its ticket is Done or Cancelled, or its thread was answered or moved to a channel we don't own. For each one: reap its worker (section 6), delete its `items.tsv` row, add its ID with `--ignore`, move its note line to **Done** with the reason, and list its stale Slack drafts under **Needs you** for Saje to delete. Keep handoffs whose PR is still open, and workers on unreachable machines, until they can be checked. Read a tab's screen (`hc read <t>`) before killing it: text between the two rules above its status bar is Saje's unsent input. When that input still asks for work, keep the tab and put it under **Needs you**; when the item is resolved anyway, kill it. Record the pruned items under the note's **Decisions I made**.

Use Monday's local date (`YYYY-MM-DD`) for `~/.local/state/oncall/<week>/`. Create `items.tsv` if absent and initialize `cursor.json` only if absent, with `{"ts":"<recorded start time>"}`. The seed captures existing backlog and the watcher discovers activity since the seed began, rather than treating the entire old backlog as new. The registry's four tab-separated columns are item ID (Slack parent ts, Jira key, or `<owner>/<repo>#<number>`), worker terminal address, absolute status-file path on that worker's machine, and the last routed Unix timestamp. Keep one row per item. Never reset a cursor on resume. Read `slack-scope.md` before interpreting events. The two weekly syncs keep independent note cutoffs: Primary uses `synced_oncall:` and Cloud Admin uses `synced_admin:`. When its own key is absent, each searches the full weekly window rather than using legacy `synced:`; neither advances the other's key.

## 2. Watch and route

Run one asynchronous bash job inside this omp session, with a long timeout. Source the script in a subshell: MCP commands are builtins of omp's bash engine, not executables inherited by a separately launched bash.

```sh
(source ~/.pi/agent/skills/oncall-orchestrator/scripts/watch.sh --state-dir "$HOME/.local/state/oncall/<week>" --note "<IH note path>")
```

`--note` is saved in the state dir, so later restarts of the week may omit it. It checks every three minutes, pages Slack, Jira and review requests, routes fixed-format activity pointers to live workers, watches status files and emits a daily timer even on a quiet day. It appends deduplicated events to `events.jsonl` before advancing each source cursor, then exits printing every pending event, one per line. Handle the whole batch (step 3 for each), then acknowledge all of it in one call and restart the watcher once. Skip activity held for unreachable owners; the watcher retries it. Acknowledge by exact `eid` (repeat `--ack` per event; one bad ID rejects the whole call), after recording a claim or handoff in `items.tsv` and the note; acknowledge status, worker, timer and refresh events after applying their updates. Record unknown-role items in the note for re-evaluation on role refresh, then acknowledge them. Acknowledge out-of-role and off-topic items without writing them to the note, and add their IDs with `--ignore` (repeatable) so later activity on them never wakes you again; do the same for items Saje drops or that are resolved:

```sh
(source ~/.pi/agent/skills/oncall-orchestrator/scripts/watch.sh --state-dir "$HOME/.local/state/oncall/<week>" --ack "$eid1" --ack "$eid2")
(source ~/.pi/agent/skills/oncall-orchestrator/scripts/watch.sh --state-dir "$HOME/.local/state/oncall/<week>" --ignore "$item_id")
```

Never wrap the watcher in another loop or script that acknowledges events for you. On failure, retain the cursor and report the failing source under **Needs you**; repair access and restart. An unreachable worker is not confirmed dead: investigate its terminal/machine rather than starting a duplicate. A confirmed ended worker's event includes `previous_status`; read its status file (with `hc exec` for a workspace) and include the prior status lines when replacing it.

**Saje's answers in the note.** A `reply` event means Saje answered or ticked a **Needs you** item (section 6): `id` is its `ny-<key>`, `mark` its checkbox character, `text` all her lines beneath it joined by ` / `, and `item` the item line. The watcher withdraws a queued answer she has since changed, cleared or removed; still re-read the item in the note before acting and act on what it says now. Treat her words as instructions from her. Do what she asked within the hard list: edit a draft, forward a redirect to the item's worker (`hc send`), drop the item (`--ignore` with its Slack, Jira or PR item ID, not the `ny-` key), or prepare the next step. Then add one indented `- 🤖 <what you did, with links>` line beneath her answer, never editing her lines. When her answer or a ticked box (`x`, `-`, `*`) resolves the item, verify it against the source and move it to **Done**; when the next step is still hers, keep the item and rewrite its text to that step. Acknowledge the event after the note is updated. Her answers are also corrections when they correct you: capture them as below.

Only `blocked:` and `done:` status lines wake you, and the watcher has already sent Saje one desktop notification for each. `started`, `plan:` and `update:` lines only refresh `latest-status.tsv` (item ID, latest line); read it when you rewrite the note or answer "what's next". On a `blocked:` event, put the action under the note's **Needs you** with its draft. On a `done:` event, move the item to **Done** and reap its worker (section 6). Never load complete threads into your own working context. On the daily timer, refresh each role independently and pipe every looked-up role as JSON to `~/.pi/agent/skills/oncall-orchestrator/scripts/window-write.sh` (the shared `/morning` lock and merge): `confirmed:false` when the lookup succeeds but Saje no longer holds the role; a topic-only role keeps the earliest `start` confirmed this week, except that a role listed in the week's `wrapped` marker that Saje holds again gets the current time as `start`; a failed lookup sends nothing for that role. A `wrap` event signals an observed handover or recorded role end; validate it as in step 5. Before every dispatch, check that the relevant role is confirmed and its window has not expired; unknown or expired roles get no new worker. On each `refresh` event (every tenth completed watcher cycle), refresh every Jira key and PR in `items.tsv` directly, including assigned or deferred tickets due now and PRs that have left the review queue; reconcile their status and route updates to their owners. Forward Saje's redirects with `hc send -- <worker> "$msg"`; build `msg` using a single-quoted heredoc, never paste untrusted text into a shell command. Capture her exact words and context in files and run `~/.pi/agent/skills/capture/scripts/capture.sh add --words <file> --session <id> --context <file>`, then continue without waiting.

## 3. Classify and hand off an event

Read just enough of the event and source to identify the item, role and provider. Apply `cloud-accounts-primary-oncall`'s Role and PR review scope rules; acknowledge an out-of-role item without writing it to the note or starting a worker (Saje, 2026-12-21: she doesn't need other roles' tasks). For an in-role item, check `items.tsv` and terminal state again to avoid duplicate workers. If a worker is live, route the update to it; if it ended, replace it with prior status in the brief. Preserve a manually closed `[-]` or `[x]` line: note a later reply beneath it without reopening it.

For a new or replacement worker, use the `orchestrator` skill's allocator and `split-agent`: reserve a workspace, prepare a worktree there for code/PR work, start `open-tab.sh` with `--new-space '📟 Oncall: <id> <short title>'`, and release the reservation once live. Use the laptop for its documented exceptions or allocator overflow, and report overflow. For a workspace code/PR worker, run the following on the selected workspace; the remote shell expands `~` on that machine (set `ws`, `repo`, `id`, and `ref` first):

```sh
hc exec --on "$ws" --timeout 600 -- sh -c 'git -C ~/dd/"$1" fetch -q origin' _ "$repo" || exit 1
# A replacement worker reuses the item's existing worktree (and its unfinished work); only a new one is created.
# mode=--detach for a review; mode="-b saje/oncall-<id>" for changes.
made=$(hc exec --on "$ws" --timeout 600 -- sh -c 'p="$HOME/dd/$1-worktrees/oncall-$2"; if git -C ~/dd/"$1" worktree list --porcelain | grep -qxF "worktree $p"; then echo reuse; else git -C ~/dd/"$1" worktree add $4 "$p" "$3" >/dev/null && echo new; fi' _ "$repo" "$id" "$ref" "$mode") || exit 1
folder=$(hc exec --on "$ws" --timeout 600 -- sh -c 'printf "%s/dd/%s-worktrees/oncall-%s" "$HOME" "$1" "$2"' _ "$repo" "$id") || exit 1
if [[ $made == new ]]; then
  status=$(hc exec --on "$ws" --timeout 600 -- git -C "$folder" status --porcelain) || exit 1
  [[ -z "$status" ]] || { echo "new worktree is not clean: $folder" >&2; exit 1; }
fi
~/.pi/agent/skills/split-agent/scripts/open-tab.sh --host herdr --machine "$ws" --agent omp --brief "$brief" --name "$name" --new-space "$space" --folder "$folder"
```

Never launch a code worker in the main checkout. The self-contained brief names the source, role, owner, status file, orchestrator address, hard-list, note path and prior status. Tell the worker:

1. Read the whole item and relevant context. Write a concrete plan to its status file before acting.
2. Carry it out without waiting. For a cloud-inventory grant, create the PR ready for review and prepare the Slack reply as a draft. When Saje approves a PR someone requested in Slack, draft no reply: the response is an `:approved:` reaction on the request's main message, or `:done:` if she also ran the terraform apply. Ask her before each reaction; with her yes, you may add it.
3. Follow the FULL AGENTS.md hard list, including when following another skill such as cloud-admin-process: no Slack sends (drafts only), no Jira writes (comments, transitions, assignment), no PR replies/review requests/marking an existing PR ready, no merges, no prod/gov applies. Opening a NEW PR ready for review with no reviewers is allowed. Prepare each blocked action and append `blocked: <action and draft>` to the status file; Saje decides those steps.
4. Append `started`, `plan: …`, `update: …`, `blocked: …`, and `done: …` status lines as appropriate. When the item came from a Slack message or has a Slack thread, put its permalink in every report to Saje and every status line, even if the message was later deleted. Send urgent blockers and questions with `hc send -- <target> "$msg"`, building `msg` with a single-quoted heredoc or fixed format; never paste source text into the shell command. Capture corrections using the same command as step 2.

Record the live target and absolute status path in `items.tsv` before acknowledging. Add the item to the IH note's **Active** list in the section 6 format; replacement updates the worker link without changing a hand-set status. One worker owns one item; cross-linked Jira/Slack entries referring to the same work should point to that worker rather than spawn duplicates. Record an out-of-role handoff in `items.tsv` with target `handoff` and the note path as status file, then acknowledge only after the handoff is in both records. Keep the claim while the worker is unreachable; replace it only after confirmed ended.

## 4. Answer and hand off across projects

For “what's next”, read the IH note and `latest-status.tsv` and answer with Saje's open actions first, then active items in priority order, with each worker's latest status. Keep only one line per item in your working context. Use the `orchestrator` skill's label lookup and `hc send` for cross-project requests; record each handoff in the IH note, or put the ready brief under **Needs you** if no target orchestrator is live.

## 5. Wrap up

On a `wrap` event, re-read `window.json` and the current time. Wrap the event's previously confirmed window on an explicit handover; for an end event, wrap only if that window's current recorded end has passed. Ignore stale events for an extended or reconfirmed window. Acknowledge those with `--ack`. When a role's handoff is done, even while another role continues, acknowledge its `wrap` event with `--wrapped "$eid"` instead of `--ack`: that also records the wrapped window in `~/.local/state/oncall/<week>/wrapped`, so its handoff stops counting as unfinished. Never edit that file by hand, and never use `--wrapped` before the handoff is done. If another role continues, keep watching. After the final confirmed role ends, finish the IH note and list unresolved items, their role holders, next action and worker links in handoffs for the next IH. Reap every `done:` worker; report every still-working worker under **Needs you** rather than closing it. Before stopping, record the last wrap with `--wrapped`. Then pipe the just-wrapped roles' full entries, with `confirmed` set to false, to `~/.pi/agent/skills/oncall-orchestrator/scripts/window-write.sh` to preserve continuing roles and the rest of the file under the shared lock; do not overwrite a later window. The marker suppresses only the windows it records; a role's later window can start Oncall again. Stop the watcher job and end this session.

## 6. Note, notifications and cleanup

**IH note.** Saje opens the note to find what she must do. Keep it to this layout below the frontmatter and the role lines, and rewrite sections in place rather than appending a diary:

```md
## Needs you
- [!] <question or action, phrased so a word answers it>? **Rec:** <your recommendation and why, one clause> · [<source>](<link>) · draft: [<file>](<path>) ⏫ ^ny-<key>
	- <Saje answers here>
	- 🤖 <what you did about it>

## Active
- [ ] <item title> · <role> · [<source>](<link>) · 🤖 [<target>](herdr://agent/<target>)
	- [i] <latest status line, one only, replaced on each update>

>[!success]- Done (<count>)
>- [x] <item title> · [<source>](<link>) · <outcome in a few words> ✅ YYYY-MM-DD

>[!note]- Decisions I made
>- 🚩 <flag still open, with its ledger link>
```

**Needs you** is a plain section, not a callout, so Saje can type under an item. Each `- [!]` item is one decision or action, most urgent first, self-contained so she can answer without opening anything: what is asked, by whom, your recommendation, the link and the draft. End it with a block ID `^ny-<key>` (letters, digits and dashes, e.g. `^ny-6669`, `^ny-az-strata`); the watcher reads only top-level task lines that have one, and only inside `## Needs you`; write each open item as `- [!]`, since any other checkbox counts as her tick. Every other line below an item, up to the next task line, heading, callout or `---`, is Saje's answer, unless it starts with `🤖`, so write nothing beneath an item except your own `- 🤖` lines. Never change an item's checkbox in place: move it to **Done** when resolved, so the only checkbox changes are hers. Keep the block ID when you rewrite an item's text.

Use non-task statuses for every sub-bullet under **Active**, so the Tasks plugin never counts them as Saje's tasks: `[i]` status, `[f]` blocker or risk, `[k]` key fact, `["]` quote from the requester, `[b]` link, `[n]` note. A `[!]` task appears only under **Needs you**, and a `[ ]` task only as the parent of an **Active** item. The **Done** and **Decisions** callouts stay folded (`-`); list only 🚩 flags in **Decisions**, never routine calls. Remove an item's sub-bullets when it moves to **Done**. Never write out-of-role items, classifications, watcher cycles or "acknowledged" lines to the note.

**Notifications.** The watcher sends one desktop notification for each new `- [!]` item under **Needs you** (its text, keyed `ny:<key>`), so Saje learns of it without opening the note; write each item so its first 200 characters say what she must decide. For an action that is not a Needs you item, notify yourself, deduplicated by key:

```sh
~/.pi/agent/skills/oncall-orchestrator/scripts/notify.sh --state-dir "$HOME/.local/state/oncall/<week>" --key "<item-id>:<action>" "Oncall: needs you" "<item>: <action>"
```

Worker `blocked:`/`done:` lines and new **Needs you** items are already notified by the watcher, so put every action you find yourself (human replies to send, approvals, Jira writes) under **Needs you** rather than notifying for it. Never notify for routine progress.

**Reaping.** When a worker reports `done:`, or prune finds its item resolved: copy each of its drafts from a workspace to the same path under the laptop's `~/.local/state/split/` (`hc file read --on <m> <path> > <local path>`) and list it under **Needs you** as a `file://` link, read its screen (`hc read <t>`; unsent input keeps the tab, as in step 1), then `hc kill <t>` and `hc rm <t>` so it isn't restored as a kept shell. Leave its worktree in place: removing one needs Saje's approval unless its PR merged, so list leftover review worktrees for `worktree-cleanup` at wrap. Then delete the worker's Herdr workstream, so the sidebar drops it (killing its tabs leaves the empty workstream behind): `herdr-workstreams delete '<full space name>'`, adding `--machine <m>` for a workspace. Delete only when the name starts with `📟 Oncall: ` (or the older `Oncall: `) and its only tabs were Oncall workers you started, and only after `hc ls --on <m>` shows none of its tabs left (a tab kept for unsent input keeps the workstream); never delete any other workstream. `herdr-workstreams ls` reads a snapshot that can lag a delete; a repeat delete answering `Unknown workstream` confirms it is gone. Set the item's `items.tsv` target to `handoff` with the note path as status file, so a later reply wakes you instead of a dead worker.
