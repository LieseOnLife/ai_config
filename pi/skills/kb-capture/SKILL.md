---
name: kb-capture
description: "Saje's KB (~/Obsidian/KB) of how her systems really work. Use when Saje states a fact about CAVM, COVM, T-REX, pools, org transfer, cloud-inventory or team processes (check it, push back if the KB disagrees), when she corrects you about them, or when your brief's title starts with `KB capture:`."
---

# KB capture

The **KB** is Saje's knowledge base of how her systems work and why, so she never has to explain the same thing twice. `KB=${KB_DIR:-$HOME/Obsidian/KB}`; its `AGENTS.md` holds the page rules. Run `git -C "$KB" pull -q --ff-only` before you read it.

**In scope:** system behavior, design rules and environment facts in the KB's areas (`cavm`, `cavm-pools`, `covm`, `trex`, `org-transfer`, `cloud-inventory`, `processes`). **Elsewhere:** a term's meaning goes to the glossary (`wait-what`); a working preference or tooling rule goes to AGENTS.md or a skill.

Your brief's title starts with `KB capture:` → you are the **fork**: go to step 3. Otherwise you are the agent Saje is talking to: steps 1 and 2.

## 1. Check
When Saje states a fact or corrects you on something in scope, search before you answer: `rg -n -i '<two or three key words>' "$KB/pages"`, then read the page that matches.

- **KB agrees:** carry on, citing the page in one line (`per [[🧠 CAVM account lifecycle]]`). No fork.
- **KB disagrees with her:** push back before you go along: "Nope: the KB says <claim> ([[🧠 Page]]), from <its footnoted sources>." She then decides. She keeps her version, or says the page is stale → it's a correction: step 2. She accepts the KB → carry on.
- **KB is silent, or she corrected something you said:** step 2.

The same check applies to a fact you are about to state or act on: search first, and use what the page says.

Done when one of the three cases is chosen.

## 2. Hand off
Fork the capture and keep working; never wait on it.

1. Write `~/.local/state/split/kb-<slug>.md`, slug a 2–4 word kebab of the fact, in the `split-agent` brief format (every section; "none" when empty):
   - Title `# KB capture: <the fact in one line>`.
   - **Goal:** "Capture Saje's correction into her KB: follow step 3 of `~/.pi/agent/skills/kb-capture/SKILL.md`."
   - **Current state:** `KB checkout: <absolute $KB>`; `Saje, verbatim:` her words in a quote block, exactly as she typed them; `What I had wrong:` one line; `Context:` 2–5 lines on the work, with files, PRs and pages involved; `Session:` `session://$PI_SESSION_ID` (omp, pi), the `claude:` or `codex:` session file path, prefixed `<machine>/` on a workspace; `When:` date, harness, cwd; `Ledger: $HOME/Obsidian/Tech-2/Datadog/Projects/🧠 KB.md`.
   - **Ownership:** the KB files this capture touches.
   - **Report:** split-agent's status-file lines for `~/.local/state/split/kb-<slug>.status.md`.
2. Open it in your own space and machine: `~/.pi/agent/skills/split-agent/scripts/open-tab.sh --agent <your cli> --brief <brief> --name kb-<slug> --folder "$KB"`. Exit 3 (no Herdr or tmux): give the brief to a background subagent as its whole task.
3. Tell Saje one line, `🧠 KB capture forked: kb-<slug> will ask you there`, and go back to your task using her corrected fact.

Done when the fork is launched and your task has moved on.

## 3. Fork
You turn one correction into a KB write, with Saje's go-ahead.

1. **Status:** follow the brief's Report section first.
2. **Read:** `git -C "$KB" pull -q --rebase origin main`, then `$KB/AGENTS.md` and `index.md`.
3. **Find its home:** the page whose topic the fact belongs to, by `rg` and the index. Out of scope (see above) → status `done: out of scope, belongs in <place>`, and stop. The page already states it → status `done: already in [[🧠 Page]]`, and stop.
4. **Check sources:** read the code, doc or note the page cites near the fact. When they disagree with Saje, apply the conflict rule in `AGENTS.md`.
5. **Draft,** in the form only (files change in step 7): the raw entry (fields copied from the brief, **Saje:** verbatim, number left as `cNNN`) and the page change: a claim rewritten in place (current truth only) or a new bullet, footnoted to `[[🧠 Corrections#cNNN]]` plus any source that agrees; a new page when no page fits.
6. **Ask once,** with your harness's question form: the fact, the entry and the page diff in a `<pre>`, a radio `decision` with `write` (checked) and `skip`, and a `note` textarea for changes. In omp the form auto-submits `write` after 10 minutes; Saje chose that (2026-12-14), so it counts as her go-ahead for this KB write only. A harness whose question tool can't time out: ask in text, and treat 10 minutes of silence as `write`.
   - `write`: go on, applying her note first (her note's words join **Saje:** in the entry).
   - `skip`: nothing is written, not even the raw entry. Status `done: skipped by Saje`, and stop.
7. **Write, holding the KB write lock.** Every fork on this machine shares `$KB`, so take the lock first and release it on every exit from this step:
   ```sh
   lock=~/.local/state/kb-write.lock
   until mkdir "$lock" 2>/dev/null; do [ -n "$(find "$lock" -maxdepth 0 -mmin +15)" ] && rmdir "$lock"; sleep 3; done
   ```
   Then `git -C "$KB" pull -q --rebase origin main`; number the entry with the next free `cNNN` in `raw/🧠 Corrections.md` and append it (existing entries never change); edit the page and set its `updated:`; add a new page's line to `index.md` and its hub's `## Related`; append `## [<date>] ingest | <title>` with one line to `log.md`. `python3 "$KB/scripts/kb-lint.py" <touched pages>` (add `--index` for a new page) reaches 0 errors.
8. **Push, still holding the lock:** commit `🧠 Capture cNNN: <fact>` and push. A rejected push means another machine pushed: `git pull --rebase origin main`; a clash in `raw/🧠 Corrections.md` means it took your number, so renumber yours to the next free one, fix its footnotes, re-run the lint, continue the rebase and push. Then `rmdir "$lock"`.
9. **Open conflict:** when step 4 found one, add a ❓ flag to the brief's `Ledger:` note (`none` skips this step): `~/.pi/agent/skills/decision-ledger/scripts/ledger.sh add "<Ledger>" flag "$(~/.pi/agent/skills/decision-ledger/scripts/ledger.sh whoami --model <your model> --role kb-capture)" "❓ <Saje's version> vs <the source's> · page keeps hers ([[🧠 Page]])"`.
10. **Report:** status `done: <sha> [[🧠 Page]]`.

Done when the commit is on `origin/main` (or skip or out of scope is recorded) and the status file has its `done:` line.
