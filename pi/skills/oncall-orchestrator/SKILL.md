---
name: oncall-orchestrator
description: Run Saje's Oncall week: watch changed Slack, Jira and review requests, assign one worker per item, maintain the IH note and hand off at the end of her role window.
---

# Oncall orchestrator

## 1. Start or resume

Follow the `orchestrator` skill first: set `workstreams.role=orchestrator`, `workstreams.kind=oncall` and `workstreams.project=Oncall` on `$HC_TERMINAL_ID` on every start and resume, name the tab 🎻, and run on the laptop in `📟 Oncall: 🎻Orchestrator` with `~/.omp/agent/orchestrator.yml`. If another live Oncall orchestrator exists, report its address and stop this one.

Look up IH, ITAR and Primary independently using `cloud-accounts-primary-oncall` Step 1.5, even if `/morning` provided roles; use the schedule's role-window end for each role, or next Monday 00:00 local for a role known only from the topic. If a lookup fails, retain the note's last known role and report the failed source, but dispatch no new work for that unknown role. Repeat at handover and on each timer event. The laptop supervisor maintains the `🎻 Oncall roles` sentinel, a small omp session running `role-watch.sh` as an asynchronous bash job without a model reading Slack. It checks IH and ITAR every 30 minutes between 07:00 and 22:00 local, including midday handovers, refreshes Primary at most every two hours and runs the guarded launcher. Outside those hours it waits. Run only while Saje holds a confirmed role. On first start record the current Unix time; on every start and resume run the existing `cloud-accounts-primary-oncall` and `cloud-admin` weekly syncs before starting the watcher, preserving user-set markers and text in both notes. Correlate Slack links, Jira keys and PR URLs in the seeded notes and every new source event before claiming an item: one underlying ask gets one worker even when multiple sources report it.

Then prune, on every start and resume, before starting the watcher. Check each `items.tsv` row and every live Oncall tab (`hc ls --table | rg -i oncall`, including earlier weeks' tabs) against its source: PR state and review decision, Jira status, newest Slack thread reply. An item is no longer relevant when its PR merged or closed, its required review is already satisfied by someone else, its ticket is Done or Cancelled, or its thread was answered or moved to a channel we don't own. For each one: `hc kill` its worker, remove its clean detached review worktree (`git status --porcelain` empty; a dirty one or a branch with unpushed commits stays and goes under **Needs you**), delete its `items.tsv` row, close its note line `[x]` with the reason, and list its stale Slack drafts under **Needs you** for Saje to delete. Keep handoffs whose PR is still open, and workers on unreachable machines, until they can be checked. Read a tab's screen (`hc read <t>`) before killing it: text between the two rules above its status bar is Saje's unsent input. When that input still asks for work, keep the tab and put it under **Needs you**; when the item is resolved anyway, kill it. Record the pruned items under the note's **Decisions I made**.

Use Monday's local date (`YYYY-MM-DD`) for `~/.local/state/oncall/<week>/`. Create `items.tsv` if absent and initialize `cursor.json` only if absent, with `{"ts":"<recorded start time>"}`. The seed captures existing backlog and the watcher discovers activity since the seed began, rather than treating the entire old backlog as new. The registry's four tab-separated columns are item ID (Slack parent ts, Jira key, or `<owner>/<repo>#<number>`), worker terminal address, absolute status-file path on that worker's machine, and the last routed Unix timestamp. Keep one row per item. Never reset a cursor on resume. Read `slack-scope.md` before interpreting events. The two weekly syncs keep independent note cutoffs: Primary uses `synced_oncall:` and Cloud Admin uses `synced_admin:`. When its own key is absent, each searches the full weekly window rather than using legacy `synced:`; neither advances the other's key.

## 2. Watch and route

Run one asynchronous bash job inside this omp session, with a long timeout. Source the script in a subshell: MCP commands are builtins of omp's bash engine, not executables inherited by a separately launched bash.

```sh
(source ~/.pi/agent/skills/oncall-orchestrator/scripts/watch.sh --state-dir "$HOME/.local/state/oncall/<week>")
```

It checks every three minutes, pages Slack, Jira and review requests, routes fixed-format activity pointers to live workers, watches status files and emits a daily timer even on a quiet day. It appends deduplicated events to `events.jsonl` before advancing each source cursor; its one-line exit is only a wake-up. Inspect unacknowledged events (those whose `eid` is absent from `acked.txt`) and carry out step 3. Skip activity held for unreachable owners; the watcher retries it. Acknowledge by the exact `eid`, after recording a claim or handoff in `items.tsv` and the note; acknowledge status, worker, timer and refresh events after applying their updates. Record unknown-role items in the note for re-evaluation on role refresh, then acknowledge them. For off-topic items requiring neither claim nor handoff, record the classification and acknowledge them:

```sh
(source ~/.pi/agent/skills/oncall-orchestrator/scripts/watch.sh --state-dir "$HOME/.local/state/oncall/<week>" --ack "$eid")
```

Restart the watcher after each acknowledgement. On failure, retain the cursor and report the failing source under **Needs you**; repair access and restart. An unreachable worker is not confirmed dead: investigate its terminal/machine rather than starting a duplicate. A confirmed ended worker's event includes `previous_status`; read its status file (with `hc exec` for a workspace) and include the prior status lines when replacing it.

On status events, consume only new worker lines and update the IH note without loading complete threads into your own working context. Treat `plan:` and `update:` as low-priority: fold them into the note and acknowledge them without interrupting Saje. On the daily timer, refresh each role independently and pipe every looked-up role as JSON to `~/.pi/agent/skills/oncall-orchestrator/scripts/window-write.sh` (the shared `/morning` lock and merge): `confirmed:false` when the lookup succeeds but Saje no longer holds the role; a topic-only role keeps the earliest `start` confirmed this week, except that a role listed in the week's `wrapped` marker that Saje holds again gets the current time as `start`; a failed lookup sends nothing for that role. A `wrap` event signals an observed handover or recorded role end; validate it as in step 5. Before every dispatch, check that the relevant role is confirmed and its window has not expired; unknown or expired roles get no new worker. On each `refresh` event (every tenth completed watcher cycle), refresh every Jira key and PR in `items.tsv` directly, including assigned or deferred tickets due now and PRs that have left the review queue; reconcile their status and route updates to their owners. Forward Saje's redirects with `hc send -- <worker> "$msg"`; build `msg` using a single-quoted heredoc, never paste untrusted text into a shell command. Capture her exact words and context in files and run `~/.pi/agent/skills/capture/scripts/capture.sh add --words <file> --session <id> --context <file>`, then continue without waiting.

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
2. Carry it out without waiting. For a cloud-inventory grant, create the PR ready for review and prepare the Slack reply as a draft.
3. Follow the FULL AGENTS.md hard list, including when following another skill such as cloud-admin-process: no Slack sends (drafts only), no Jira writes (comments, transitions, assignment), no PR replies/review requests/marking an existing PR ready, no merges, no prod/gov applies. Opening a NEW PR ready for review with no reviewers is allowed. Prepare each blocked action and append `blocked: <action and draft>` to the status file; Saje decides those steps.
4. Append `started`, `plan: …`, `update: …`, `blocked: …`, and `done: …` status lines as appropriate. When the item came from a Slack message or has a Slack thread, put its permalink in every report to Saje and every status line, even if the message was later deleted. Send urgent blockers and questions with `hc send -- <target> "$msg"`, building `msg` with a single-quoted heredoc or fixed format; never paste source text into the shell command. Capture corrections using the same command as step 2.

Record the live target and absolute status path in `items.tsv` before acknowledging. Put `🤖 [<target>](herdr://agent/<target>)` on the item's IH note line, along with its role, priority and source link; replacement updates the link without changing a hand-set status. One worker owns one item; cross-linked Jira/Slack entries referring to the same work should point to that worker rather than spawn duplicates. Record an out-of-role handoff in `items.tsv` with target `handoff` and the note path as status file, then acknowledge only after the handoff is in both records. Keep the claim while the worker is unreachable; replace it only after confirmed ended.

## 4. Answer and hand off across projects

For “what's next”, read the IH note and answer with open items in Saje's current roles in priority order, with each worker's latest status. Keep only one line per item in your working context. Use the `orchestrator` skill's label lookup and `hc send` for cross-project requests; record each handoff in the IH note, or put the ready brief under **Needs you** if no target orchestrator is live.

## 5. Wrap up

On a `wrap` event, re-read `window.json` and the current time. Wrap the event's previously confirmed window on an explicit handover; for an end event, wrap only if that window's current recorded end has passed. Ignore stale events for an extended or reconfirmed window. If another role continues, hand off the ended role and keep watching. After the final confirmed role ends, finish the IH note and list unresolved items, their role holders, next action and worker links in handoffs for the next IH. Report every still-working worker under **Needs you** rather than closing it. Before stopping, write `~/.local/state/oncall/<week>/wrapped` atomically as JSON `{"at":<current Unix seconds>,"roles":["ih","itar","primary"]}`, listing only roles actually wrapped. Then pipe those roles' full entries, with `confirmed` set to false, to `~/.pi/agent/skills/oncall-orchestrator/scripts/window-write.sh` to preserve continuing roles and the rest of the file under the shared lock; do not overwrite a later window. The marker suppresses only those roles' windows that started at or before the wrap; a later role window can start Oncall again. Stop the watcher job and end this session.
