---
name: split-agent
description: "Split work off to a fresh agent in its own tab: \"split this off\", \"hand this to a new tab\", \"spin up an agent for X\", \"outsource it to the workspace\". Writes a self-contained brief and opens the tab in Herdr (this laptop or the workspace `ws`), tmux, Ghostty or iTerm."
argument-hint: "What to split off, and optionally a tab name or \"new space\""
---

# Split agent

Hand one piece of work to a new agent in its own tab. This is a **full handoff**: the new agent owns the work from here on, and you drop it from your plan. The brief is the new agent's only context, so it must stand on its own.

**On a workspace** (Saje says to outsource it, or the laptop is busy): run it on one of her Datadog Workspaces, the Herdr machines `ws`, `ws2` and `ws3` (`hc machine ls`), with `--machine <name>` (step 2). Pick it with `~/.pi/agent/skills/split-agent/scripts/pick-workspace.sh --reserve <slug>`: it prints the workspace with the fewest agents (counting every swarm, orchestrator and remote subagent), wakes a paused one only when no running one has room, and holds a slot for you. Release it once the tab is open (`--release <slug>`). It fails with exit 2 (no workspace reachable), 3 (commit signing broke in a resume; the fix is printed) or 4 (all at the 4-agent cap): use the laptop, and put any printed fix under **Needs you**. Paths in the brief are paths on that machine (repos live under `/home/bits/dd/`), and so is the status file: read it with `hc exec --on <name> sh -c 'cat ~/.local/state/split/<slug>.status.md'`. `agent://` doesn't reach a workspace; the ping line in `~/.config/herdr-app/AGENTS.local.md` takes its place.

## 1. Write the brief
Pick a short kebab-case slug for the work (`theme`, `pr7b-comments`). Briefs and status files live in `~/.local/state/split/`, because a workspace pause wipes `/tmp`. Delete any old `~/.local/state/split/<slug>.status.md` (on a workspace, there too: `hc exec --on <name> sh -c 'rm -f ~/.local/state/split/<slug>.status.md'`), then write `~/.local/state/split/<slug>.md` with every section below; a section with nothing to say gets "none", never silence.

```markdown
# <one-line title>

## Goal
<What Saje wants, in her words. Quote her where you can.>

## Current state
<Repos, worktrees, branches, open PRs, what's already applied or decided, files to read first.>

## Depends on
<The upstream PR or branch this builds on, and the interface it relies on (names, signatures, file paths), or "none".>

## Ownership
- You own: <the files, branch, or PR this agent may change>
- Don't touch: <paths or PRs, and who owns each: "the theme tab", "the caller agent", "Saje">

## Done contract
<The criteria that seed its done contract (`done-contract` skill): every behavior asked for, each edge case named, and the checks that must pass. It writes the contract before its first edit and reports done only when its grader passes it.>

## Risks to check
<Gotchas, half-done work, things that look wrong but are intended.>

## Finish
<Repo and base branch; work in a new worktree; how to open the PR; ai_config backup for AI config changes; the post-push protocol; the done-contract grade, then the graded table in the PR description; never merge. Name only skills the new agent's CLI has.>

## Report
- First action, before anything else: read `~/.local/state/split/<slug>.status.md`. It has a `done:` line: this is a restart (a workspace pause re-runs every pane's command), so stop after one line saying it's already done. It has `started` but no `done:`: you're resuming after a restart, so read your done contract and the worktree's git state, append `<ISO time> resumed`, and carry on from there. Otherwise append `<ISO time> started`.
- On finishing or getting blocked, append `<ISO time> done: <PR URL or result>` or `<ISO time> blocked: <question>`.
- <omp caller only> Also write that done or blocked line to `agent://<caller pid>`. If that fails, the status file is enough.
- <workspace only> The ping line from `~/.config/herdr-app/AGENTS.local.md`, word for word.
```

The caller pid for an omp caller is `$PI_TERMINAL_OWNER_PID`. For other callers, leave out the `<omp caller only>` line, and leave it out on a workspace too.

## 2. Open the tab
Run the launcher with the same agent CLI you are running in (`omp`, `pi`, `claude`, `codex`):

```sh
~/.pi/agent/skills/split-agent/scripts/open-tab.sh --agent <cli> --brief "$HOME/.local/state/split/<slug>.md" --name <tab name> [--folder <repo dir>] [--new-space "Project: workstream"] [--machine ws|ws2|ws3] [--model <provider/model[:thinking]>] [--config <overlay>]
```

- It detects the host (Herdr, then tmux, then Ghostty or iTerm by `TERM_PROGRAM`), opens a tab in the caller's space or window, and prints `host=<host> target=<id>`. `--host` overrides the detection.
- `--folder` defaults to your working directory; pass the repo the work lives in.
- Tab name: the slug, or `<workstream>-<job>` inside a Herdr workstream space. Tabs need no permission to name.
- Saje asked for a new Herdr space: add `--new-space "Project: workstream"` (Herdr only).
- `--model` (omp and pi only) starts the agent on that model instead of the machine's default role, and `--config` (omp only) loads a settings overlay for that agent alone, a path on the target machine (`~/` works). Leave both out unless your caller names them; the `swarm` skill sets them per slice.
- On a workspace: make the worktree there first, so the space opens in it and its PR shows under the workstream: `hc exec --on <name> --timeout 300 sh -c 'cd /home/bits/dd/<repo> && git fetch -q origin && git worktree add -q ../<repo>-worktrees/<branch name> -b saje/<branch name> origin/<base>'` (`<base>` is `main`, or the upstream slice's branch). Then pass `--machine <name> --new-space "Project: workstream" --folder /home/bits/dd/<repo>-worktrees/<branch name>`, and say in the brief that the worktree exists. The launcher copies the brief to `~/.local/state/split/` there and prints the target as `<name>/<terminal>`.
- **Exit 3** (no supported host: a plain terminal, Zed): show Saje the printed command and ask whether she'll run it or wants it run as a background subagent of yours.
  - She runs it: tell her the brief path; steps 3 and 4 are hers.
  - Subagent: give it the brief as its whole task, tell Saje it's running, and skip steps 3 and 4. It is still a handoff.

## 3. Confirm it started
Wait for `started` in one command: `for i in $(seq 60); do grep -q started ~/.local/state/split/<slug>.status.md 2>/dev/null && break; sleep 2; done`. On a workspace, run the same loop there: `hc exec --on <name> --timeout 130 sh -c 'for i in $(seq 60); do grep -q started ~/.local/state/split/<slug>.status.md 2>/dev/null && exit 0; sleep 2; done; exit 1'`. Found: go to step 4. Not found after 2 minutes: look at the tab (`hc read <target> | tail` in Herdr, `tmux capture-pane -p -t <target> | tail` in tmux; ask Saje to look in Ghostty or iTerm), report what you see, and stop there. A claude or codex tab often waits on a folder-trust or approval prompt that only Saje can answer.

## 4. Hand off
Tell Saje in one line: the tab name and where it opened, and the brief path. From then on, a report from the new agent (a message, or a status line Saje asks about) gets relayed to Saje in one line; the work stays with the new agent.
