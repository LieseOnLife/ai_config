---
name: gpt-upgrade
description: "Move Saje's whole agent setup to a new GPT release on the Datadog AI Gateway in one pass: models.json on the laptop and every workspace, agent pins, omp/pi/Zed/Codex defaults, then one ai_config PR. Use when the gateway serves a newer GPT than the pins (the morning routine checks daily), or when Saje says \"give me the new models\", \"move to GPT-6.x\", or \"bump the GPT pins\"."
---

# GPT upgrade

The Datadog AI Gateway adds OpenAI's releases days or weeks after OpenAI ships them. When one lands, move everything at once, so no agent stays on an old or retired model.

**Never gated models.** Only the gateway's normal OpenAI route counts. Never send `x-provider-account`, never add `openai-cyber` or `anthropic-cyber` models, never run `/refresh-models cyber` (Saje, 2026-12-15).

## 1. Is there a new release?

- **Served:** `~/.pi/agent/skills/gpt-upgrade/scripts/gateway-gpt.sh` prints `<version> <variant> <id>`, newest first (`6.2 sol openai/gpt-6.2-sol`). Exit 1 means no token or no gateway: that's a login, so park this with `ddtool auth login` as the fix.
- **Pinned:** `grep -rn 'gpt-[0-9]' ~/.omp/agent/config.yml ~/.omp/agent/agents ~/.pi/agent/agents ~/.config/zed/settings.json`. Codex's `model` in `~/.codex/config.toml` is a bare OpenAI id that Codex sends to OpenAI directly, so it isn't compared with the gateway list; step 4 handles it.
- **New release** when the newest served version is higher than every pin's. The version is the number after `gpt-`: `gpt-6.2-sol` is 6.2, `gpt-6-luna` is 6.
- **Retired pin** when a pinned model is no longer in the served list. That also needs this pass, even without a new release.

None of either: report `GPT pins current (newest on gateway: <id>)` and stop. Otherwise check that no open ai_config PR already does this (`gh pr list -R LieseOnLife/ai_config --state open`), then go on.

## 2. Pick each pin's target

For every pin, in order:
1. **Same variant, newest served version** (`gpt-6.1-sol` → `gpt-6.2-sol`). Keep the thinking suffix (`:high`, `:max`) and the provider prefix.
2. **The new release has no such variant** (GPT-6.2 has no Terra): leave the pin on its variant's newest served version.
3. **Its variant is gone from the gateway** (GPT-6 Astra was retired): move it to the newest served Sol. Record it under **Decisions I made**.

## 3. Models list on every machine

The machines are the laptop plus every running workspace in `workspaces list` (`ssh workspace-<name>`; a paused one gets the change when an agent next wakes it, so list it under **Next**). On each:

```bash
M=~/.pi/agent/models.json; B=~/dd/datadog-pi-packages/packages/refresh-models/bin/refresh-models.mjs
cp "$M" "$M.bak-$(date +%Y%m%d%H%M)"
jq --arg id openai/<new id> '.providers["ai-gw-openai"].models |= (if any(.id == $id) then . else . + [{id: $id}] end)' "$M" > "$M.tmp" && mv "$M.tmp" "$M"
"$B" --json | jq -c '{exitCode, added, removed}'
```

Repeat the `jq` line for each new id. The plain `refresh-models.mjs` run fills in the curated fields (name, context window, token limits) and drops models the gateway stopped serving. omp reads the same file through its `pi-models.ts` extension. Don't use `all` or a preset: they rewrite the whole selection.

Then check that each new model answers, on the laptop and each workspace: `omp -p --no-session --model ai-gw-openai/<id> "Reply with exactly: OK"` prints `OK`. A model that doesn't answer is not a target; drop it from step 2.

## 4. Move the pins and defaults

Make the edits in an ai_config worktree (`saje/gpt-<version>-pins`). Find them all with `rg -n 'gpt-[0-9]' pi omp claude codex zed`. Leave out the examples in this skill. They live in:

| Where | What |
|---|---|
| `omp/agent/config.yml` | `modelRoles`, `task.agentModelOverrides` |
| `omp/agent/agents/*.md`, `pi/agents/*.md` | `model:` frontmatter |
| `pi/AGENTS.md`, `omp/agent/AGENTS.md`, `claude/CLAUDE.md`, `codex/AGENTS.md` | the direction-check model |
| `pi/skills/swarm/SKILL.md`, `claude/skills/swarm/SKILL.md` | the auto lane's `--model` |
| `pi/skills/delegation/SKILL.md` | the example model name |
| `zed/settings.json` | the `DD_AI_GATEWAY` GPT entries: one per variant, on its newest served version, with `display_name` to match |
| `codex/config.toml` | `model`. Codex talks to OpenAI directly, not the gateway: check first with `codex exec --skip-git-repo-check -m <bare id> "Reply with exactly: OK"`. If that fails (Codex logged out, or the model isn't on OpenAI), leave it and say so under **Needs you** |

Apply the same edits to the live files with an exact-string replace (`sd`, or `sed -i`), not by copying the worktree file over: live files can hold other agents' unmerged changes. Live paths: `~/.omp/agent/`, `~/.pi/agent/` (agents, AGENTS.md, skills), `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.codex/config.toml`, `~/.config/zed/settings.json`. On each workspace, do the same in `~/.omp/agent/` and `~/.pi/agent/`. Its login shell is zsh, which doesn't split an unquoted `$list`, so loop over the files one at a time. Finish with a grep on every machine: no old pin left.

Then check omp still starts with the edited config: `omp -p --no-session "Reply with exactly: OK"`.

## 5. One PR, then report

Open one PR with the `ai-config-pr` skill: a table of each pin (before → after), **Decisions I made** for every step-2 rule 2 or 3 call, the models added and dropped, and the per-machine checks. Say that running agents keep the old models until they `/restart`.

Report one line: the PR link with each move (`coder: gpt-6.1-terra → gpt-6.2-terra`, …), or `GPT pins current (newest on gateway: <id>)`.
