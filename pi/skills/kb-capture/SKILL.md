---
name: kb-capture
description: "Saje's KB (~/Obsidian/KB) of how her systems really work. Use when Saje states a fact about CAVM, COVM, T-REX, pools, org transfer, cloud-inventory or team processes (check it, push back if the KB disagrees), when she corrects you about them, or when your brief's title starts with `KB capture:`."
---

# KB capture

The **KB** is Saje's knowledge base of how her systems work and why, so she never has to explain the same thing twice. `KB=${KB_DIR:-$HOME/Obsidian/KB}`; its `AGENTS.md` holds the page rules. Run `git -C "$KB" pull -q --ff-only` before you read it; skip the KB when `$KB` doesn't exist on this machine.

**In scope:** durable facts (system behavior, design rules, environment facts) in the KB's areas (`cavm`, `cavm-pools`, `covm`, `trex`, `org-transfer`, `cloud-inventory`, `processes`, `oci`). **Elsewhere:** a term's meaning goes to the glossary (`wait-what`); a working preference or tooling rule goes to AGENTS.md or a skill; a detail of one task, ticket or in-flight PR stays in that work.

Your brief's title starts with `KB capture:` → you are the **fork**: go to step 3. Otherwise you are the agent Saje is talking to: steps 1 and 2.

## 1. Check
When Saje states a fact or corrects you on something in scope, search before you answer: `rg -n -i '<two or three key words>' "$KB/pages"`, then read the page that matches.

- **KB agrees with her:** carry on, citing the page in one line (`per [[🧠 CAVM account lifecycle]]`). No fork, even when she corrected you: the KB already has it.
- **KB disagrees with her:** push back before you go along: "Nope: the KB says <claim> ([[🧠 Page]]), from <its footnoted sources>." She then decides. She keeps her version, or says the page is stale → step 2. She accepts the KB → carry on.
- **KB is silent:** step 2.

The same check applies to a fact you are about to state or act on: search first, and use what the page says.

Done when one of the three cases is chosen.

## 2. Hand off
Fork the capture and keep working; never wait on it.

1. Pick `slug` = `kb-<2–4 word kebab of the fact>-<HHMMSS now>-<4 random hex>` (`od -An -N2 -tx1 /dev/urandom | tr -d '[:space:]'`), so no two captures share one. Write `$HOME/.local/state/split/<slug>.md` in the `split-agent` brief format (every section; "none" when empty):
   - Title `# KB capture: <the fact in one line>`.
   - **Goal:** "Capture Saje's correction into her KB: follow step 3 of `~/.pi/agent/skills/kb-capture/SKILL.md`."
   - **Current state**, each value absolute and expanded:
     - `KB checkout:` the absolute path of `$KB`.
     - `Ledger:` the absolute path of `~/Obsidian/Tech-2/Datadog/Projects/🧠 KB.md` when `$KB` is `~/Obsidian/KB`, else `none`.
     - `Saje, verbatim:` her words in a quote block, exactly as she typed them.
     - `What I had wrong:` one line, or "nothing, the KB was silent".
     - `Context:` 2–5 lines on the work, with files, PRs and pages involved.
     - `Session:` `session://$PI_SESSION_ID` (omp, pi), or the `claude:` / `codex:` session file path; prefix `<machine>/` on a workspace. The fork can read it for more context.
     - `When:` the time she said it as `YYYY-MM-DD HH:MM` UTC (`date -u '+%Y-%m-%d %H:%M'` when she just said it), harness, cwd.
     - `Review session:` `yes` when this session reviews code or a PR (a `wmux review` run, or Saje asked you to review), else `no`.
   - **Ownership:** the KB files this capture touches.
   - **Report:** split-agent's status-file lines for `$HOME/.local/state/split/<slug>.status.md`, without the workspace ping line.
2. Open it in your own space and machine: `~/.pi/agent/skills/split-agent/scripts/open-tab.sh --agent <your cli> --brief "$HOME/.local/state/split/<slug>.md" --name <slug> --folder "$KB"`. Exit 3 (no supported tab host): put the command it printed in your reply for Saje to run.
3. Tell Saje one line, `🧠 KB capture forked: <slug> will ask you there` (in a review session: `… will write it`), and go back to your task using her corrected fact.

Done when the fork is launched (or its command is in your reply) and your task has moved on.

## 3. Fork
You turn one correction into a KB write, with Saje's go-ahead. You work in your own clone, so other captures never touch your files. `CAP=~/.pi/agent/skills/kb-capture/scripts/capture.sh`.

1. **Status:** follow the brief's Report section first. Resuming with a `clone:` line in the status file: reuse the last one. Uncommitted changes there mean your approved write was under way: compare the `### cNEW` entry, the page change and the `log.md` line with what you drafted, finish whatever is missing (step 7), then go to step 8. No `### cNEW` left but a `$C.draft`: the push already numbered it, so look for your entry on `origin/main` before pushing again.
2. **Clone:** `KB` is the brief's `KB checkout:` path, never a default. `C=$("$CAP" clone "$KB" <slug>)`, then append `<ISO time> clone: $C` to the status file. Read `$C/AGENTS.md`, `$C/index.md`, and the last entry of `$C/raw/🧠 Corrections.md` for the entry format.
3. **Find its home:** the page whose topic the fact belongs to, by `rg` and the index. Out of scope (see above) → status `done: out of scope, belongs in <place>`. The page on `origin/main` already states it (`git -C "$C" show origin/main:<page>`) → status `done: already in [[🧠 Page]]`. Either way `rm -rf "$C"` and stop.
4. **Check sources:** read the code, doc or note the page cites near the fact. When they disagree with Saje, apply the conflict rule in `AGENTS.md` (her version on the page, the other source under `## Open conflicts`).
5. **Draft,** in the form only, with the placeholder id `cNEW`: the raw entry (fields copied from the brief, **Saje:** verbatim) and the page change. A fact that changes an existing claim rewrites that claim in place (current truth only); a new fact is a new bullet; no page fits → a new page. Footnote it to `[[🧠 Corrections#cNEW]]` plus any source that agrees; her word alone is enough.
6. **Ask once,** unless the brief says `Review session: yes`: then skip the form and go to step 7, because Saje's correction during a review is her go-ahead (2026-12-15). Otherwise, with your harness's question form: the fact, the entry and the page diff in a `<pre>`, a radio `decision` with `write` (checked) and `skip`, and a `note` textarea for changes. In omp the form auto-submits `write` after 10 minutes; Saje chose that (2026-12-14), so it counts as her go-ahead for this KB write only. A harness whose form can't time out: ask in text and wait for her reply.
   - `write`: go on, applying her note first (her note's words join **Saje:** in the entry).
   - `skip`: nothing is written, not even the raw entry. `rm -rf "$C"`, status `done: skipped by Saje`, and stop.
7. **Write in `$C`, uncommitted** (`capture.sh` commits): append the entry as `### cNEW` at the end of `raw/🧠 Corrections.md`, its **When:** from the brief; edit the page (footnote label `[^cNEW]`) and set its `updated:`; add a new page's line to `index.md` and its hub's `## Related`; append `## [<date>] ingest | <title>` with one line to the end of `log.md`. `python3 "$C/scripts/kb-lint.py" <touched pages>` (add `--index` for a new page) reaches 0 errors.
8. **Push:** `"$CAP" push "$C" "<fact>"`. It numbers `cNEW` with the next free id on the latest `main`, replays your change there, lints, commits `🧠 Capture c<NNN>: <fact>`, pushes, and prints `c<NNN> <sha>`; another capture pushing first just moves you to the next number. The KB repo has no PR or CI, so the post-push protocol doesn't apply.
   - Exit 3 (another capture changed lines next to or under yours): `rm -rf "$C" "$C.draft"`, clone again (step 2), and find the claim you are changing.
     - It now states a different version of **your** fact, from a correction whose **When:** is later than yours: status `done: superseded by c<NNN>`, `rm -rf "$C"`, and stop.
     - It still says what it said before (other captures only added or changed nearby lines), or the competing correction is older than yours: redo steps 7 and 8, up to three times in all.
     - Same minute, or the competing change has no correction **When:** to compare: ask Saje with the step 6 form, even in a review session, showing both versions.
   - Exit 2, 4 or 5: status `blocked:` with its message; the draft stays in `$C.draft`.
   - Success: `rm -rf "$C"`, then `git -C "$KB" pull -q --ff-only || true`.
9. **Open conflict:** when one is still open after her note, add a ❓ flag to the brief's `Ledger:` (`none` skips this step), 250 characters at most: `~/.pi/agent/skills/decision-ledger/scripts/ledger.sh add "<Ledger>" flag "$(~/.pi/agent/skills/decision-ledger/scripts/ledger.sh whoami --model <your model> --role kb-capture)" "❓ <Saje's version> vs <the source's> · page keeps hers ([[🧠 Page]])"`.
10. **Report:** status `done: c<NNN> <sha> [[🧠 Page]]`.

Done when the commit is on `origin/main` (or skip or out of scope is recorded) and the status file has its `done:` line.
