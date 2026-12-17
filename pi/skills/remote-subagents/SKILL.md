---
name: remote-subagents
description: "Run subagents and fan-outs on Saje's Datadog Workspaces instead of the laptop: the default for every subagent a laptop orchestrator starts. Use before any task-tool spawn, workpool, or parallel research, review, or implementation."
---

# Remote subagents

Saje's orchestrators run on the laptop; their subagents run on her Datadog Workspaces (Herdr machines `ws`, `ws2`, `ws3`). Same models, skills and config there, 16 cores each, and the laptop stays free. Each **remote subagent** is a Herdr child of your terminal: it works in its own worktree on a workspace, its final reply is kept as the result, and when it ends Herdr types a note into your terminal (`<hc>… exited …</hc>`), which wakes you.

This is the default. Use the local `task` tool only when the spawn's branch below says so.

## 1. Pick where each spawn runs
| The subagent needs | Runs |
|---|---|
| Code that's pushed, or nothing from the laptop at all (research, review, implement, test, CI) | **remote** |
| Saje's Obsidian vaults (`~/Obsidian/…`: `slack-scribe`, notes, rituals) | local |
| Uncommitted laptop edits it can't get any other way | push a WIP branch first, then **remote**; local only if pushing would be wrong |
| Prod, a laptop-only login, or a laptop-only tool | local |
| Your `agent://` or `local://` URLs, or files it writes for you to read | **remote**: copy inputs with `--input`, take files back from `out/` |

**Backup:** when `spawn` exits 1, 2 or 4, nothing is left running (it undoes its own worktree and reservation). Exit 2 (no workspace reachable), 4 (every workspace at its cap) or 1 (that workspace couldn't set the run up: its message says why): use the local `task` tool for that spawn and say so in your report. That's the backup, not a second default. A message about broken commit signing goes under **Needs you** for Saje. **Exit 6 is different:** the run started but couldn't be recorded on the laptop, so don't start it anywhere else; tell Saje its target from the message.

## 2. Spawn
Write each brief like a `task` brief: self-contained, since the subagent sees only the brief, its worktree and its inputs. Then, from a laptop Herdr terminal:

```sh
~/.pi/agent/skills/remote-subagents/scripts/remote-task.sh spawn --slug <kebab> --brief <file> \
  [--repo '~/dd/<repo>' --ref <sha | origin/<branch>> [--write saje/<branch>]] [--agent <name>] \
  [--model <provider/model[:level]>] [--input <laptop file>]... [--machines ws,ws2] [--cap 4]
```

- **`--ref` pins the exact commit.** Pass the SHA you mean, or `origin/<branch>` right after pushing. The subagent works at the SHA the spawn prints, never at a moving branch. Leave out `--repo` and `--ref` for work that needs no checkout (web or Datadog research); the run then works in an empty folder.
- **`--write`** gives a writer its own new branch in its own worktree; it commits and pushes there. Readers get a detached worktree. Two writers never share one.
- **`--agent`** applies an agent's prompt, model and tools as the local task tool would (`coder`, `reviewer`, `scout`, `bzl`, …); without it the run is omp's `task` worker, the local task tool's default. A model the workspace lacks falls back to omp's default; the spawn prints a `note:` when that happens.
- **Fan-out:** one spawn per item, all started before you wait. Repos on the workspaces: `~/dd/dd-source`, `~/dd/cloud-inventory`, `~/dd/consul-config` (`~/dd` links to `~/go/src/github.com/DataDog`).
- A spawn takes 1-2 minutes (fetch plus a fresh worktree), so batch the spawns, then end your turn.

## 3. Collect
Each `<hc>… exited …</hc>` note names a run. Then:

```sh
remote-task.sh collect <id>   # prints the result; out/ files land in ~/.local/state/remote-task/<id>/out/
```

Collect exits 3 while it's still running or its workspace doesn't answer, 5 when its terminal ended before omp did, and 1 when omp exited with an error or a copy failed (the terminal is kept; collect again). `resume <id>` restarts a lost or failed run in the same worktree; a writer's `started` file makes it carry on. Treat the note as a wake-up only: the result counts once `collect` exits 0. Check a writer's claims the way you'd check a local subagent's: read the branch it pushed.

When you're done with a run: `remote-task.sh rm <id>` ends it and, once Herdr confirms it stopped, removes its worktree, run folder and laptop `out/` copy (save what you need first); pushed branches stay. If the workspace doesn't answer, `rm` keeps the record so you can run it again.
