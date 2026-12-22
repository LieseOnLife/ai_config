---
name: gpt-upgrade
description: "Move Saje's whole agent setup to a new GPT release on the Datadog AI Gateway in one pass: models.json on the laptop and every workspace, agent pins, omp/pi/Zed/Codex defaults, then one ai_config PR. Use when the gateway serves a newer GPT than the pins (the morning routine checks daily), or when Saje says \"give me the new models\", \"move to GPT-6.x\", or \"bump the GPT pins\"."
---

# GPT upgrade

The Datadog AI Gateway adds OpenAI's releases days or weeks after OpenAI ships them. When one lands, move everything at once, so no agent stays on an old or retired model.

**Never gated models** (Saje, 2026-12-15). Never select, add or pin an `openai-cyber` or `anthropic-cyber` model, and never run `refresh-models` with `cyber` or `all`. `refresh-models` checks those accounts on its own, but a plain refresh keeps only the saved selection, so it never adds them. After every refresh, `jq -r '.providers | keys[]' ~/.pi/agent/models.json | grep -i cyber` must print nothing.

## 1. Work out each pin's target

- **Served:** `~/.pi/agent/skills/gpt-upgrade/scripts/gateway-gpt.sh` prints `<version> <variant> <id>`, newest first (`6.2 sol openai/gpt-6.2-sol`), from the **public** AI Gateway's `oai-codex` catalog, the route `ai-gw-openai` uses (`~/.pi/agent/public-gateway.json`). It lists only plain release variants, which is all a pin ever uses. On exit 1, read its stderr: `no AI Gateway key` means a login problem (park with `ddtool auth login` as the fix); an HTTP error or an empty, unreadable or GPT-less catalog is a gateway problem (park it and retry on the next run).
- **Pinned:** on the laptop, `rg -n 'gpt-[0-9]' ~/.omp/agent/config.yml ~/.omp/agent/agents ~/.omp/agent/AGENTS.md ~/.pi/agent/agents ~/.pi/agent/AGENTS.md ~/.pi/agent/skills/swarm ~/.pi/agent/skills/delegation ~/.claude/CLAUDE.md ~/.claude/skills/swarm ~/.codex/AGENTS.md ~/.config/zed/settings.json`; on a workspace, the same minus the `.claude`, `.codex` and `.config/zed` paths. Codex's `model` in `~/.codex/config.toml` is a bare OpenAI id that Codex sends to OpenAI directly, so it isn't compared with the gateway list; step 4 handles it.

For every pin, pick its target:
1. **Its variant's newest served version** (`gpt-6.1-sol` → `gpt-6.2-sol`; a later 6.2 Terra moves `gpt-6.1-terra` even though Sol is already on 6.2). Keep the thinking suffix (`:high`, `:max`) and the provider prefix.
2. **Its variant is gone from the gateway**: the newest served Sol. Record it under **Decisions I made**.

Pins are `ai-gw-openai/<bare id>` (`ai-gw-openai/gpt-6.2-sol`, no `openai/`): on the public route the model ids are bare.

Work is due when any pin's target differs from the pin, **on any machine that's up**: the laptop plus each workspace `workspaces list` shows as anything but `PAUSED` (a running one shows `PROVISIONED`); reach one with `ssh workspace-<name>`. A workspace that was paused during the last pass still has the old pins, so always run the `rg` on each one. Nothing due anywhere: report `GPT pins current (newest on gateway: <id>)` and stop. Otherwise check that no open ai_config PR already does this (`gh pr list -R LieseOnLife/ai_config --state open`), then go on.

## 2. Models list on every machine

On the laptop and each workspace that is up, for each target id not yet in its `models.json` (use the full id from `gateway-gpt.sh`, such as `openai/gpt-6.2-sol`):

```bash
M=~/.pi/agent/models.json; B=~/dd/datadog-pi-packages/packages/refresh-models/bin/refresh-models.mjs
cp "$M" "$M.bak-$(date +%Y%m%d%H%M)"
jq --arg id 'openai/gpt-6.2-sol' '.providers["ai-gw-openai"].models |= (if any(.id == $id or .id == ($id | ltrimstr("openai/"))) then . else . + [{id: $id}] end)' "$M" > "$M.tmp" && mv "$M.tmp" "$M"
r=$("$B" --json); printf '%s\n' "$r" | jq -c '{exitCode, added, removed}'
```

The plain `refresh-models.mjs` run fills in the curated fields (name, context window, token limits), renames the id to its bare public-route form (`gpt-6.2-sol`) and drops models the gateway stopped serving. omp reads the same file through its `pi-models.ts` extension. Don't use `all` or a preset: they rewrite the whole selection. **Run it only with `PI_PUBLIC_GATEWAY_CONFIG` set** (`~/.zshenv` exports it; check with `echo "$PI_PUBLIC_GATEWAY_CONFIG"`): without it the refresh moves every provider back to the internal gateway and the bare-id pins stop resolving. **If `exitCode` isn't `0`** run it once more (a failed public catalog fetch exits 1 without writing); still not `0`, or the new id has no `name` afterwards (`jq '.providers["ai-gw-openai"].models[] | select(.id == "gpt-6.2-sol") | .name' "$M"`), put the backup back and stop on that machine.

Then check that each new model answers there: `omp -p --no-session --model ai-gw-openai/<bare id> "Reply with exactly: OK"` prints `OK`. A model that doesn't answer is not a target: put the backup back and redo step 1 without it.

## 3. Move the pins and defaults

Make the edits in an ai_config worktree (`saje/gpt-<version>-pins`). Find them all with `rg -n 'gpt-[0-9]' pi omp claude codex zed`. Leave out the examples in this skill. They live in:

| Where | What |
|---|---|
| `omp/agent/config.yml` | `modelRoles`, `task.agentModelOverrides` |
| `omp/agent/agents/*.md`, `pi/agents/*.md` | `model:` frontmatter |
| `pi/AGENTS.md`, `omp/agent/AGENTS.md`, `claude/CLAUDE.md`, `codex/AGENTS.md` | the direction-check model |
| `pi/skills/swarm/SKILL.md`, `claude/skills/swarm/SKILL.md` | the auto lane's `--model` |
| `pi/skills/delegation/SKILL.md` | the example model name |
| `zed/settings.json` | the `DD_AI_GATEWAY` GPT entries: one per variant, on its newest served version, with `display_name` to match. Zed knows a model by its `name`, so when a retired variant would become a second Sol entry, delete it instead |

Then apply the same edits to the live files: only the files step 1's `rg` listed on that machine, never this skill's own folder. Replace the exact strings in place; never copy the worktree file over, because live files can hold other agents' unmerged changes:
- **Laptop:** `sd -F 'gpt-6.1-sol' 'gpt-6.2-sol' <file>`, one file per call (`-F` matches literally, so the dots aren't wildcards).
- **Each workspace that is up:** GNU sed, with every dot escaped and each file quoted on its own, because its login shell is zsh, which doesn't split an unquoted `$list`: `sed -i 's/gpt-6\.1-sol/gpt-6.2-sol/g' '/home/bits/.omp/agent/config.yml' '/home/bits/.pi/agent/AGENTS.md' …`.

Finish with the step-1 `rg` on every machine: no old pin left. Then check omp still starts with the edited config, on each machine: `omp -p --no-session "Reply with exactly: OK"`.

## 4. Codex

Codex talks to OpenAI directly, not the gateway, and its `model` is a bare id (`gpt-6.2-sol`). The candidate is the newest served Sol, without its `openai/` prefix. Move Codex to it only when its version is higher than Codex's current one (never move it down to catch up with the gateway) and `codex exec --skip-git-repo-check -m <bare id> "Reply with exactly: OK"` prints `OK`. Then edit `codex/config.toml` in the worktree and `~/.codex/config.toml` the same way. If the check fails (Codex logged out, or the model isn't on OpenAI), leave it and say so under **Needs you**.

## 5. One PR, then report

Open one PR with the `ai-config-pr` skill. It holds a table of each pin (before → after), **Decisions I made** for every step-1 rule 2 call, the models added and dropped, and the per-machine checks. Say that running agents keep the old models until they `/restart`.

Report one line: the PR link with each move (`coder: gpt-6.1-terra → gpt-6.2-terra`, …), or `GPT pins current (newest on gateway: <id>)`.
