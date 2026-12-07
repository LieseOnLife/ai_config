# Saje's Herdr setup

**Guiding doc:** the Obsidian note `[[🐑 Herdr Workstreams]]` (now `~/Obsidian/Tech-2/Datadog/Projects/🐑 Herdr Workstreams.md`; if it moved, find it with `rg -l 'herdr_spaces:' ~/Obsidian/Tech-2 | grep -i 'herdr workstreams'`). Read its design rules and Feature requests list before changing this setup. Every feature Saje asks for gets a line there in her words, with a status (✅ live, 🚧 open PR, ⏳ queued, 💭 parked, ⚠️ partial); update the status in the same change that ships it.

## Where things live
- **Config backup:** `LieseOnLife/ai_config` → `herdr/app/` (`settings.json`, `keys.json`, `AGENTS.local.md`, `layouts/workstreams.json`) and `herdr/tui/config.toml`. After changing any of those here, run `~/repos/ai_config/scripts/sync-herdr.sh` from an ai_config worktree and open a PR (skill `ai-config-pr`).
- **Layout:** `workstreams` (a clone of `main`; the sidebar is the `workstreams` mod instead of `spaces` + `agents`). It's hers, so edit it directly.
- **Mods we added:**
  - `workstreams`: from `LieseOnLife/herdr-workstreams` (`~/repos/herdr-workstreams`, installed by its `install.sh`). Change it in that repo through a PR (its `main` takes no direct pushes), never in this folder.
  - `github`: upstream `mrolafsson/herdr-github` `app/mods/github`, pinned by commit + archive sha256 in ai_config `herdr/plugins.env`. Update by bumping the pin there.
- **Rule for new plugins/mods:** each gets its own repo under the `LieseOnLife` account, not ai_config. After the first push, changes go through PRs.

## Conventions
- Saje uses the mouse. Anything she'll do daily must be a visible, clickable control; key bindings are extras only.
- **Spaces:** `Project: workstream` (e.g. `Pooling: fallback`) for project work. Loose tasks get a plain name (ticket key or short title). All daily rituals (`/morning`, `/evening`, `/weekly`) run in one space named `Rituals`. **Ask Saje before renaming a space** (agents and the sidebar both); tabs and panes may be named or renamed freely, without asking.
- **Orchestrators** (top-level agents in a space): name the pane `<workstream>-lead` for the long-lived one and `<workstream>-<job>` for short-lived ones (e.g. `fb-lead`, `fb-pr7b-comments`). Subagents stay hidden.
- **Registry (optional):** a space can link to any Obsidian note in `~/Obsidian/Tech-2` (project, task, Topic, FAFO, …) through flat, typed properties (`herdr_spaces` list, `herdr_prefix` text, `herdr_openspec` text, `herdr_links` list; Obsidian has no map or nested-list properties). Types are registered in the vault's `.obsidian/types.json`. Workstreams without a note group by their `Project:` name prefix (e.g. `FAFO: herdr-mods`). Schema: the herdr-workstreams README. Project data never goes in ai_config.
- **Status:** the `/wtf` skill (any OMP orchestrator) answers "where are we?" for its space, or for every agent when asked for all.

## Outsourcing to the workspace (machine `ws`)
`ws` is Saje's Datadog Workspace `saje-liese` (Linux, home `/home/bits`, repos under `~/dd/`, omp at `/home/bits/.local/bin/omp` with her ai_config). Setup, gotchas and status: the Obsidian note `[[🛰️ Herdr Remote Workspaces]]`.
- **Hand off** when Saje says to outsource a task: one workstream per task on `ws`, through the `split-agent` skill with `--machine ws --new-space "Project: workstream" --folder /home/bits/dd/<repo>`. Its brief carries the done-contract criteria and ends with the ping line below.
- **Keep `ws` current:** after an ai_config PR merges, run `workspaces dotfiles sync saje-liese` from the laptop. A stale `ws` can fail every model call: on 2026-12-07 a dispatched agent died on its first prompt because `ws` lacked the #85 fix.
- The remote orchestrator works in a worktree at `~/dd/<repo>-worktrees/<name>`. For its PRs to show in the sidebar, open a tab in that worktree (`tab.new --space <id> --folder <worktree>`); the badge appears after a short delay.
- **Pinging Saje:** every brief ends with: "When you finish, get blocked on a decision only Saje can make, or hit an error you can't fix: (1) run `notify-saje '<workstream (the space name)>: done|blocked|failed. <PR link or the question>'`, which DMs her phone from the Datadog app; (2) post the details to her self-DM (`slack_send_message`, channel_id `U01D2L9K04T`) as the written record. Then wait." The self-DM alone never notifies her, because Slack doesn't alert her about her own messages. At the laptop, Herdr's sound and toast cover it.
- **It can:** git and `gh` (signed commits; wmux renews GitHub on its own), the AI Gateway, and MCP (Slack, Atlassian, Datadog, Google, agentic-review) through wmux's proxy, which renews each sign-in. **It can't:** reach prod. If a login lapses, check `wmux auth status --workspace saje-liese` on the laptop.
- Check on it with `hc read ws/<t>` or Glance; don't send it commands while Saje is typing in it.
