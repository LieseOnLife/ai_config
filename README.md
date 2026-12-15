# 🐶 AI Config Backup

Backup and restore personal configuration for Claude Code, Codex, pi, omp, Grinch, and Zed, plus a fresh-Mac setup script that installs the AI tooling itself.

## What is backed up

### Claude Code

- Global instructions, settings, hooks, commands, skills, agents, prompts, and helper scripts under `claude/`
- Plugin and marketplace metadata, but not plugin contents or credentials

### Codex

- Global guidance in `codex/AGENTS.md`
- Model, sandbox, approval, MCP, and agent defaults in `codex/config.toml`
- Codex-native user skills converted from both Claude commands and Claude skills, except the ones in `codex/skills-from-pi.txt`, which install as symlinks to the pi skills
- Custom agents, lifecycle hooks, command rules, and helper scripts

The detailed Claude-to-Codex mapping and deliberate omissions are documented in `codex/README.md`.

### pi

- Global instructions in `pi/AGENTS.md` (ported from `claude/CLAUDE.md`)
- Per-repo context notes (`pi/<repo>.md`, e.g. `cloud-inventory.md`, `dd-source.md`) that `AGENTS.md` tells the agent to load
- Provider, model, thinking, and package defaults in `pi/settings.json`
- MCP server config (Atlassian, Datadog, Slack, Google Workspace) in `pi/mcp.json`
- Five lifecycle extensions ported from Claude hooks (worktree guard, PR size guard, terraform OTEL fix, auto-format-on-edit, post-push protocol), the `/snippets` prompt-snippets extension, and `research-web-unattended` (turns off research-web's "long query?" and "high-context search?" questions, which wait forever on unattended runs), in `pi/extensions/`
- Subagent definitions (`advisor`, `bzl`, `coder`, `direction-reviewer`, `slack-scribe`) in `pi/agents/`
- Slash-command prompt templates in `pi/prompts/`
- Helper scripts (worktree context, morning routine, CI checks, the `away-check.sh` login check, `vault-ws-sync.sh` vault copy for Datadog Workspaces, the `agent-supervisor.sh` restart-and-nudge job, `herdr-copy-sync.sh`, which opens an identical PR (same branch, title and description) in the internal copy of herdr-workstreams after each merge, Obsidian tooling) in `pi/scripts/`
- Skills in `pi/skills/`, mostly ported from Claude

Not backed up: credentials (`auth.json`, `models-store.json`), the model registry (`models.json`), MCP cache, installed npm packages, sessions, and trust decisions. Two directories belong to other installers and are excluded from both sync and install (so `install-pi.sh --delete` leaves them alone): `skills/openspec-*`, which `setup.sh` regenerates from the OpenSpec CLI, and `extensions/trajectory`, which the Trajectory installer owns. `sync-pi.sh` also drops Trajectory's machine-specific `trajectory` entry from `mcp.json` (requires `jq`).

### Zed

- `zed/settings.json` (and `keymap.json` once one exists), including the Datadog AI Gateway model setup

Not backed up: extensions, themes, the prompt library database, and Zed's local state.

### Herdr

- Herdr app (`~/.config/herdr-app`): `settings.json`, `keys.json`, `AGENTS.local.md` (setup notes and conventions for agents), and the `workstreams` layout, in `herdr/app/`
- Herdr TUI: `~/.config/herdr/config.toml` in `herdr/tui/`
- Pins for app mods and themes that live in their own repos, in `herdr/plugins.env`: the upstream GitHub popup ([mrolafsson/herdr-github](https://github.com/mrolafsson/herdr-github) `app/mods/github`), the workstreams sidebar ([LieseOnLife/herdr-workstreams](https://github.com/LieseOnLife/herdr-workstreams)), and the `herdr-pink` theme that `settings.json` selects ([LieseOnLife/herdr-themes](https://github.com/LieseOnLife/herdr-themes)). Small Herdr mods go in `herdr-workstreams`; ask Saje before creating a new repo for other mods or themes.

Not backed up: Herdr's shipped layouts and mods (rewritten on every start), its state files (`view.json`, `shared.json`, `layouts/.state/`, ...), and the TUI's plugins, sessions, and logs. The omp and pi `herdr-glance.ts` extensions and the Claude Code and Codex `herdr-glance.js` hooks live in [herdr-workstreams](https://github.com/LieseOnLife/herdr-workstreams/tree/main/publishers) and publish each orchestrator's last message or open question as the `workstreams.glance` terminal label that the sidebar shows. In Claude Code, pressing Esc while a question is open can leave the question in the glance until the next prompt; Herdr still shows the actual agent state. Herdr's generated agent-state integrations are installed by Herdr.

### omp (oh-my-pi)

- Global instructions in `omp/agent/AGENTS.md`
- Model roles, subagent model overrides, skill directories, extension paths, and UI defaults in `omp/agent/config.yml`
- MCP server config (Atlassian, Datadog, Gmail, Google Calendar/Workspace, Slack) in `omp/agent/mcp.json`
- Lifecycle extensions (worktree guard, PR size guard, post-push protocol, auto-format, terraform OTEL fix, prompt snippets, research-web unattended, pi model/Baseten shims) in `omp/agent/extensions/` and shared helpers in `omp/agent/lib/`
- Prompt templates in `omp/agent/prompts/`, subagent definitions (`advisor`, `bzl`, `coder`, `direction-reviewer`, `reviewer-opus`, `slack-scribe`) in `omp/agent/agents/`, domain rules in `omp/agent/rules/`, and auto-learned skills in `omp/agent/managed-skills/`
- Plugin and marketplace metadata (`omp/marketplaces.json`, `omp/plugins/*.json`), but not plugin contents

Skills from `~/.pi/agent/skills` are loaded by omp through `config.yml` and are backed up under `pi/`. omp and pi also load skills from `~/repos/obsidian-vault-template/skills` (private repo `LieseOnLife/obsidian-vault-template`; clone it there). That repo owns the `new-obsidian-vault` skill, so it isn't copied here.

The Obsidian skills from [kepano/obsidian-skills](https://github.com/kepano/obsidian-skills) (`defuddle`, `json-canvas`, `knap`, `obsidian-bases`, `obsidian-cli`, `obsidian-markdown`) come from a clone at `~/repos/obsidian-skills`; clone it there with `git clone https://github.com/kepano/obsidian-skills.git ~/repos/obsidian-skills`. `codex/skills/<name>` and `claude/skills/<name>` are symlinks into that clone, so omp, pi, and Codex (through `~/.agents/skills`) and Claude Code (through `~/.claude/skills`) all load the same copy. Use the clone rather than the Claude marketplace plugin: kepano rarely bumps the plugin version, so version-based plugin updaters miss new skills. `omp/agent/extensions/obsidian-skills-pull.ts` runs `git pull --ff-only` in the background at session start, at most once a day, and warns if the pull fails.

Not backed up: credentials and OAuth state, `*.db` files (agent, history, models, skill descriptions), blobs, cache, logs, sessions, and runtime `*.lock` files.

### Grinch browser routing

- `grinch/grinch.js`: external web links default to the Commercial Chrome profile named `datadoghq.com`.
- `ddog-gov.com`, `fed.dog`, `amazonaws-us-gov.com` (AWS GovCloud console + regional subdomains), and the GovCloud SSO start host `d-9067f50546.awsapps.com` use the GovCloud Chrome profile named `ddog-gov.com`.
- `github.com/LieseOnLife/…` (personal repos, PRs, issues; owner matched case-insensitively) uses the personal Chrome profile named `Your Chrome`.
- `prod.dog`, `staging.dog`, `ddbuild.io`, all other GitHub URLs, and unmatched URLs use Commercial.
- `grinch/open-gov`: a terminal helper for explicitly opening any HTTP(S) URL in GovCloud.

Profiles are referenced by Chrome display name, not directory (`Default`, `Profile N`),
because directory numbering differs per Mac. Grinch, `open-gov`, and the installer
resolve names through Chrome's `Local State`; all three refuse a missing name.
`open-gov` and the installer also refuse a name shared by several profiles (Grinch
silently picks one, so keep names unique). Rename profiles in Chrome (or edit the
names) before installing on another Mac. The names are unrelated to AppGate's
connection labels (Commercial Green / gov-green).
Normal navigation inside Chrome stays in its current profile; no browser extension
or blanket AppGate/Terminal rule is installed. AppGate SSO on a different hostname
needs an explicit rule; `fed.dog` routing alone does not verify the login flow.

## Structure

```text
ai_config/
├── claude/
│   ├── agents/
│   ├── commands/
│   ├── hooks/
│   ├── prompts/
│   ├── scripts/
│   ├── skills/
│   ├── CLAUDE.md
│   └── settings.json
├── codex/
│   ├── agents/
│   ├── hooks/
│   ├── rules/
│   ├── scripts/
│   ├── skills/
│   ├── AGENTS.md
│   ├── config.toml
│   ├── hooks.json
│   └── skills-from-pi.txt
├── pi/
│   ├── agents/
│   ├── extensions/
│   ├── prompts/
│   ├── scripts/
│   ├── skills/
│   ├── AGENTS.md
│   ├── <repo>.md
│   ├── mcp.json
│   └── settings.json
├── omp/
│   ├── agent/
│   │   ├── agents/
│   │   ├── extensions/
│   │   ├── lib/
│   │   ├── managed-skills/
│   │   ├── prompts/
│   │   ├── rules/
│   │   ├── AGENTS.md
│   │   ├── config.yml
│   │   └── mcp.json
│   ├── plugins/
│   └── marketplaces.json
├── grinch/
│   ├── grinch.js
│   ├── open-gov
│   └── test_grinch.py
├── zed/
│   └── settings.json
├── herdr/
│   ├── app/
│   ├── tui/
│   └── plugins.env
└── scripts/
    ├── setup.sh
    ├── grinch-common.sh
    ├── install-grinch.sh
    ├── sync-grinch.sh
    ├── install-claude.sh
    ├── install-codex.sh
    ├── install-pi.sh
    ├── install-omp.sh
    ├── install-zed.sh
    ├── sync-claude.sh
    ├── sync-codex.sh
    ├── sync-pi.sh
    ├── sync-omp.sh
    ├── sync-zed.sh
    ├── install-herdr.sh
    ├── sync-herdr.sh
    └── sync-all.sh
```

## Fresh Mac setup

```bash
./scripts/setup.sh --dry-run   # show what would be installed
./scripts/setup.sh
```

Run it after the dotfiles repo's `install_apps.sh` (or Datadog's `laptop-setup.sh`), which provides Homebrew and general CLI tools. Already-installed tools are skipped, so re-running is safe. In order, it:

1. Installs missing tools:

   | Tool | Source |
   |------|--------|
   | Claude Code CLI | `claude.ai/install.sh` (to `~/.local/bin`) |
   | Codex CLI | `brew install --cask codex` |
   | pi | `pi.dev/install.sh` |
   | omp | `can1357/tap/omp` |
   | OpenCode | `brew install opencode` |
   | pi-setup | `dogbrew` (needs Appgate; warns if dogbrew is missing) |
   | Zed | `brew install --cask zed` |
   | acli (Atlassian CLI for Jira/Confluence) | `atlassian/homebrew-acli` tap |
   | Grinch | `bric3/tap/grinch` |
   | OpenSpec CLI | `npm install -g @fission-ai/openspec` (installs `node` if missing) |

   Third-party formulae/casks are trusted individually (`brew trust --formula|--cask`) before installing. Casks that write to `/Applications` (Zed, Grinch) need sudo, so on a Jamf-managed Mac the script first asks Privileges for temporary admin (like `~/.privilegesalias` does for interactive `brew`), brew prompts for your password, and the admin grant is revoked when setup exits. Vendor installers are downloaded fully before they run. A tool that fails to install becomes a warning at the end; fix it and re-run.
2. Runs the Herdr, Claude, Codex, pi, Zed, and Grinch config installers below, cloning herdr-workstreams before linking its publishers. Each still asks before overwriting; a declined or failed installer becomes a warning instead of stopping setup.
3. Regenerates the six `openspec-*` skills into `~/.pi/agent/skills` (`openspec init <tmp> --tools pi`), so they track the installed OpenSpec version.
4. Runs the [Trajectory](https://github.com/datadog-labs/trajectory) installer last (if it is already installed it asks, defaulting to yes), so it reconnects every agent and re-adds the MCP entries the config installs just reset. OpenCode's config (`~/.config/opencode`) comes entirely from this step, so it is not backed up here.

Afterwards, sign in: `claude`, `codex`, `opencode auth login`, and `acli jira auth login`.

## Install

```bash
./scripts/install-herdr.sh
./scripts/install-claude.sh
./scripts/install-codex.sh
./scripts/install-pi.sh
./scripts/install-zed.sh
./scripts/install-omp.sh
./scripts/install-grinch.sh
```

All installers support `--dry-run`. The Codex installer writes configuration to `~/.codex/` and global user skills to `~/.agents/skills/`, symlinking the skills in `codex/skills-from-pi.txt` to `~/.pi/agent/skills/`. The pi installer writes to `~/.pi/agent/` (resource dirs only — credentials, cache, sessions, and the model registry are left untouched). The omp installer writes to `~/.omp/agent/` plus plugin/marketplace metadata under `~/.omp/` (databases, blobs, cache, logs, and sessions are left untouched). Restart Codex afterward and use `/hooks` to review and trust the installed hooks. Restart pi (or run `/reload` in an interactive session) to load the new extensions, skills, and prompts. Restart omp to pick up its config and extensions.

Install Herdr first so `~/repos/herdr-workstreams/publishers/` exists. Each agent installer links its glance publisher into its existing extension or hook path; it converts an identical old copy, but leaves different files and links untouched. If the clone is missing, install Herdr and rerun the agent installer. Sync excludes these publishers, which belong in herdr-workstreams. Claude and Codex keep their existing hook commands; restart Claude, and restart Codex and review `/hooks` after installing.

### Enable Grinch on macOS

Install Grinch first, then run `./scripts/install-grinch.sh --dry-run` and
`./scripts/install-grinch.sh`. This installs `~/.config/grinch/grinch.js` and
`~/.local/bin/open-gov`; keep `~/.local/bin` on PATH. Competing Grinch configs
must be migrated explicitly. Chrome profiles, credentials, and AppGate settings
are never copied or changed.

Launch Grinch. Grinch never re-reads its config on its own; the installer sends
a running Grinch `SIGHUP` (its Reload Config), so rerun `./scripts/install-grinch.sh`
after rule edits, or choose Reload Config (⌘R) from its menu. An instance started
before a config existed can otherwise keep ignoring links.
Then select **Grinch** in **System Settings → Desktop & Dock → Default web
browser**. The installer does not change that system preference or other URL-scheme
handlers.

```bash
open-gov 'https://identity.example/login' # explicitly bypass the Commercial default
python3 grinch/test_grinch.py            # requires macOS and Grinch (tested with 0.8.8)
```

Tests use a temporary HOME and mock the browser launcher; they do not open URLs.
Actual AppGate authentication and browser-window selection still need a manual check.

## Sync

```bash
# Everything
./scripts/sync-all.sh

# One tool
./scripts/sync-claude.sh
./scripts/sync-codex.sh
./scripts/sync-pi.sh
./scripts/sync-omp.sh
./scripts/sync-grinch.sh
./scripts/sync-zed.sh
./scripts/sync-herdr.sh
```

Grinch sync requires a prior install and copies **only** `grinch.js`; its local
managed marker, diagnostic logs, and runtime files are excluded. Maintain the
`open-gov` helper in this repo and reinstall it after changes. Grinch install/sync
`--dry-run` performs no writes. Backups are on demand, not continuously scheduled.

**Note:** non-dry-run `sync-all.sh` also invokes the existing DataDog experimental
push script for Claude configuration. Use `sync-grinch.sh` for a Grinch-only backup
without commits or pushes.

All sync scripts support `--dry-run`. `sync-codex.sh`, `sync-pi.sh`, `sync-zed.sh`, and `sync-omp.sh` require a prior install from this repo, which prevents an uninitialized machine from replacing the curated backup with empty or unrelated local directories.

## Not backed up

- Authentication tokens and credential files
- Conversation/session history
- Logs, caches, temporary files, and SQLite runtime state
- Codex memories and cloud task state
- Installed plugin contents, OAuth state, and machine-generated plugin caches

Review changes before committing:

```bash
git status --short
git diff
```
