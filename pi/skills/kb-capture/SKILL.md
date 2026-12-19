---
name: kb-capture
description: "Saje's KB (~/Obsidian/KB) of how her systems really work. Use when Saje states a fact about CAVM, COVM, T-REX, pools, org transfer, cloud-inventory or team processes (check it, push back if the KB disagrees), when she corrects you about them, or when your brief's title starts with `KB capture:`."
---

# KB capture

The **KB** is Saje's knowledge base of how her systems work and why, so she never has to explain the same thing twice. `KB=${KB_DIR:-$HOME/Obsidian/KB}`; its `AGENTS.md` holds the page rules. Run `git -C "$KB" pull -q --ff-only` before you read it; skip the KB when `$KB` doesn't exist on this machine.

**In scope:** durable facts (system behavior, design rules, environment facts) in the KB's areas (`cavm`, `cavm-pools`, `covm`, `trex`, `org-transfer`, `cloud-inventory`, `processes`, `oci`). **Elsewhere:** a term's meaning goes to the glossary (`wait-what`); a working preference or tooling rule goes to AGENTS.md or a skill; a detail of one task, ticket or in-flight PR stays in that work.

A capture run choosing the KB follows fork steps 2–8 in section 3. Otherwise you are the agent Saje is talking to: steps 1 and 2.

## 1. Check
When Saje states a fact or corrects you on something in scope, search before you answer: `rg -n -i '<two or three key words>' "$KB/pages"`, then read the page that matches.

- **KB agrees with her:** cite the page in one line (`per [[🧠 CAVM account lifecycle]]`). If she corrected you, use step 2 to record it; the capture run will not write the fact twice.
- **KB disagrees with her:** push back before you go along: "Nope: the KB says <claim> ([[🧠 Page]]), from <its footnoted sources>." She then decides. She keeps her version, or says the page is stale → step 2. She accepts the KB → carry on.
- **KB is silent:** step 2.

The same check applies to a fact you are about to state or act on: search first, and use what the page says.

Done when one of the three cases is chosen.

## 2. Hand off
Write her exact words to a file and the work context, including what was wrong, relevant files, harness and cwd, to another. Run `~/.pi/agent/skills/capture/scripts/capture.sh add --words <words file> --session <session id> --context <context file>` and keep working with her corrected fact. Use `session://$PI_SESSION_ID` for omp/pi or the Claude/Codex session file, prefixed with the machine on a workspace. The command queues workspace captures for the laptop; it does not wait for the capture run.

Done when the command has accepted the correction and your task has moved on.

## 3. Fork
The `capture` run turns one correction into a KB write immediately, without a form. It works in its own clone, so other captures never touch its files. `CAP=${CAPTURE_SKILLS_DIR:-$HOME/.pi/agent/skills}/kb-capture/scripts/capture.sh`; `KB_CAPTURE_ROOT` overrides the clone root for scratch runs.

1. **Status:** use `$CAPTURE_STATE_DIR/<slug>.status.md`. Resuming with a `clone:` line in the status file: reuse the last one. Uncommitted changes there mean the write was under way: compare the `### cNEW` entry, the page change and the `log.md` line with what you drafted, finish whatever is missing (step 7), then go to step 8. No `### cNEW` left but a `$C.draft`: the push already numbered it, so look for your entry on `origin/main` before pushing again.
2. **Clone:** `KB=$KB_DIR` from the capture environment. `C=$("$CAP" clone "$KB" <slug>)`, then append `<ISO time> clone: $C` to the status file. Read `$C/AGENTS.md`, `$C/index.md`, and the last entry of `$C/raw/🧠 Corrections.md` for the entry format.
3. **Find its home:** the page whose topic the fact belongs to, by `rg` and the index. Out of scope (see above) → status `done: out of scope, belongs in <place>`. The page on `origin/main` already states it (`git -C "$C" show origin/main:<page>`) → status `done: already in [[🧠 Page]]`. Either way `rm -rf "$C"` and stop.
4. **Check sources:** read the code, doc or note the page cites near the fact. When they disagree with Saje, apply the conflict rule in `AGENTS.md` (her version on the page, the other source under `## Open conflicts`).
5. **Draft** with the placeholder id `cNEW`: the raw entry (fields copied from the brief, **Saje:** verbatim) and the page change. A fact that changes an existing claim rewrites that claim in place (current truth only); a new fact is a new bullet; no page fits → a new page. Footnote it to `[[🧠 Corrections#cNEW]]` plus any source that agrees; her word alone is enough.
6. **Proceed:** the `capture` skill journals first and applies ordinary corrections without a form. An authority change, an override of Saje's earlier rule, or an ambiguous correction conflict is `🚩 staged` until she keeps it; only then proceed to step 7.
7. **Write in `$C`, uncommitted** (`capture.sh` commits): append the entry as `### cNEW` at the end of `raw/🧠 Corrections.md`, its **When:** from the brief; edit the page (footnote label `[^cNEW]`) and set its `updated:`; add a new page's line to `index.md` and its hub's `## Related`; append `## [<date>] ingest | <title>` with one line to the end of `log.md`. `python3 "$C/scripts/kb-lint.py" <touched pages>` (add `--index` for a new page) reaches 0 errors.
8. **Push:** `"$CAP" push "$C" "<fact>"`. It numbers `cNEW` with the next free id on the latest `main`, replays your change there, lints, commits `🧠 Capture c<NNN>: <fact>`, pushes, and prints `c<NNN> <sha>`; another capture pushing first just moves you to the next number. The KB repo has no PR or CI, so the post-push protocol doesn't apply.
   - Exit 3 (another capture changed lines next to or under yours): `rm -rf "$C" "$C.draft"`, clone again (step 2), and find the claim you are changing.
     - It now states a different version of **your** fact, from a correction whose **When:** is later than yours: status `done: superseded by c<NNN>`, `rm -rf "$C"`, and stop.
     - It still says what it said before (other captures only added or changed nearby lines), or the competing correction is older than yours: redo steps 7 and 8, up to three times in all.
     - Same minute, or the competing change has no correction **When:** to compare: do not apply this capture. Record both versions as `🚩 staged` in its journal and capture note, and notify the capturing agent for **Needs you**.
   - Exit 2, 4 or 5: status `blocked:` with its message; the draft stays in `$C.draft`.
   - Success: `rm -rf "$C"`, then `git -C "$KB" pull -q --ff-only || true`.
9. **Open conflict:** tell the capture run about any open conflict so it can flag it in the note. If `$KB_DIR` is the real KB, also add a ❓ flag to `~/Obsidian/Tech-2/Datadog/Projects/🧠 KB.md` with the `decision-ledger` skill; scratch KBs have no ledger.
10. **Report:** status `done: c<NNN> <sha> [[🧠 Page]]`.

Done when the commit is on `origin/main` (or already present, superseded or out of scope is recorded) and the status file has its `done:` line. Return the SHA to the capture run for its undo line.
