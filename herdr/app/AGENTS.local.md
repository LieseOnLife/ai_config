# Saje's Herdr setup

## Where things live
- **Config backup:** `LieseOnLife/ai_config` → `herdr/app/` (`settings.json`, `keys.json`, `AGENTS.local.md`, `layouts/workstreams.json`) and `herdr/tui/config.toml`. After changing any of those here, run `~/repos/ai_config/scripts/sync-herdr.sh` from an ai_config worktree and open a PR (skill `ai-config-pr`).
- **Layout:** `workstreams` (a clone of `main`; the sidebar is the `workstreams` mod instead of `spaces` + `agents`). It's hers, so edit it directly.
- **Mods we added:**
  - `workstreams`: from `LieseOnLife/herdr-workstreams` (`~/repos/herdr-workstreams`, installed by its `install.sh`). Change it in that repo, never in this folder.
  - `github`: upstream `mrolafsson/herdr-github` `app/mods/github`, version pinned in ai_config `herdr/plugins.env`. Update by bumping the pin there.
- **Rule for new plugins/mods:** each gets its own repo, not ai_config.

## Conventions
- Saje uses the mouse. Anything she'll do daily must be a visible, clickable control; key bindings are extras only.
- **Spaces:** `Project: workstream` (e.g. `Pooling: fallback`) for project work. Loose tasks get a plain name (ticket key or short title). All daily rituals (`/morning`, `/evening`, `/weekly`) run in one space named `Rituals`.
- **Orchestrators** (top-level agents in a space): name the pane `<workstream>-lead` for the long-lived one and `<workstream>-<job>` for short-lived ones (e.g. `fb-lead`, `fb-pr7b-comments`). Subagents stay hidden.
- **Registry:** a space links to its Obsidian note through frontmatter (`herdr.space`, `herdr.prefix`, `herdr.openspec`, `herdr.links`), in `~/Obsidian/Tech-2/Datadog/{Projects,Tasks}`. Schema: the herdr-workstreams README. Project data never goes in ai_config.
- **Deep status:** the `/checkin` skill (any OMP orchestrator) answers "where are we?" for its space.
