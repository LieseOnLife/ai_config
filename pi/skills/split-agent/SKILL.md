---
name: split-agent
description: "Split work off to a fresh agent in its own tab: \"split this off\", \"hand this to a new tab\", \"spin up an agent for X\". Writes a self-contained brief and opens the tab in Herdr, tmux, Ghostty or iTerm."
argument-hint: "What to split off, and optionally a tab name or \"new space\""
---

# Split agent

Hand one piece of work to a new agent in its own tab. This is a **full handoff**: the new agent owns the work from here on, and you drop it from your plan. The brief is the new agent's only context, so it must stand on its own.

Saje asked to outsource to the Datadog Workspace instead: follow "Outsourcing to the workspace" in `~/.config/herdr-app/AGENTS.local.md`, not the steps below. The `/tmp` files and `agent://` reporting below don't reach that machine.

## 1. Write the brief
Pick a short kebab-case slug for the work (`theme`, `pr7b-comments`). Delete any old `/tmp/split-<slug>.status.md`, then write `/tmp/split-<slug>.md` with every section below; a section with nothing to say gets "none", never silence.

```markdown
# <one-line title>

## Goal
<What Saje wants, in her words. Quote her where you can.>

## Current state
<Repos, worktrees, branches, open PRs, what's already applied or decided, files to read first.>

## Ownership
- You own: <the files, branch, or PR this agent may change>
- Don't touch: <paths or PRs, and who owns each: "the theme tab", "the caller agent", "Saje">

## Risks to check
<Gotchas, half-done work, things that look wrong but are intended.>

## Finish
<Repo and base branch; work in a new worktree; how to open the PR; ai_config backup for AI config changes; the post-push protocol; never merge. Name only skills the new agent's CLI has.>

## Report
- First action: append `<ISO time> started` to `/tmp/split-<slug>.status.md`.
- On finishing or getting blocked, append `<ISO time> done: <PR URL or result>` or `<ISO time> blocked: <question>`.
- <omp caller only> Also write that done or blocked line to `agent://<caller pid>`. If that fails, the status file is enough.
```

The caller pid for an omp caller is `$PI_TERMINAL_OWNER_PID`. For other callers, leave out the `<omp caller only>` line.

## 2. Open the tab
Run the launcher with the same agent CLI you are running in (`omp`, `pi`, `claude`, `codex`):

```sh
~/.pi/agent/skills/split-agent/scripts/open-tab.sh --agent <cli> --brief /tmp/split-<slug>.md --name <tab name> [--folder <repo dir>]
```

- It detects the host (Herdr, then tmux, then Ghostty or iTerm by `TERM_PROGRAM`), opens a tab in the caller's space or window, and prints `host=<host> target=<id>`. `--host` overrides the detection.
- `--folder` defaults to your working directory; pass the repo the work lives in.
- Tab name: the slug, or `<workstream>-<job>` inside a Herdr workstream space. Tabs need no permission to name.
- Saje asked for a new Herdr space: add `--new-space "Project: workstream"` (Herdr only).
- **Exit 3** (no supported host: a plain terminal, Zed): show Saje the printed command and ask whether she'll run it or wants it run as a background subagent of yours.
  - She runs it: tell her the brief path; steps 3 and 4 are hers.
  - Subagent: give it the brief as its whole task, tell Saje it's running, and skip steps 3 and 4. It is still a handoff.

## 3. Confirm it started
Wait for `started` in one command: `for i in $(seq 60); do grep -q started /tmp/split-<slug>.status.md 2>/dev/null && break; sleep 2; done`. Found: go to step 4. Not found after 2 minutes: look at the tab (`hc read <target> | tail` in Herdr, `tmux capture-pane -p -t <target> | tail` in tmux; ask Saje to look in Ghostty or iTerm), report what you see, and stop there. A claude or codex tab often waits on a folder-trust or approval prompt that only Saje can answer.

## 4. Hand off
Tell Saje in one line: the tab name and where it opened, and the brief path. From then on, a report from the new agent (a message, or a status line Saje asks about) gets relayed to Saje in one line; the work stays with the new agent.
