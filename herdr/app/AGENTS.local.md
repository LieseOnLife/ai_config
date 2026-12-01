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
- **Deep status:** the `/checkin` skill (any OMP orchestrator) answers "where are we?" for its space.
