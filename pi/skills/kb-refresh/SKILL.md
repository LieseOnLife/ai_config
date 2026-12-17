---
name: kb-refresh
description: "Re-verify pages of Saje's KB (~/Obsidian/KB) whose cited code changed since they were written. Use when your brief's title starts with `KB refresh:`, or Saje asks to check the KB for stale pages."
---

# KB refresh

KB pages pin each code citation to a commit (`` `dd-source:path:88` @ `a1b2c3d` ``). `scripts/kb-stale.py` maps every cited line range through the diff from its pin to its repo's default branch. A **stale** citation is one whose cited lines changed, whose file is gone, or whose pin no longer resolves; a **moved** one only shifted and is re-pinned mechanically. A refresh re-verifies each stale citation against the new code and rewrites the page so it still states current truth. The KB's `AGENTS.md` holds the page rules and the conflict rule this follows.

Asked directly by Saje, with no brief: `KB` is `~/Obsidian/KB`, the ledger is `~/Obsidian/Tech-2/Datadog/Projects/🧠 KB.md`, and the slug is `kb-refresh-<YYYYMMDD>-<4 hex>`. First check that no refresh is running (a `~/.local/state/split/kb-refresh-*.status.md` with neither a `done:` nor a `blocked:` line); if one is, tell her its slug and stop. Then write the status lines below to `~/.local/state/split/<slug>.status.md` (`mkdir -p` it), so `/weekly` sees yours running.

## 1. Status and clone
1. Follow the brief's Report section first. Resuming with a `clone:` line in the status file: reuse the last one as `$C`. If `git -C "$C" fetch -q origin main && git -C "$C" merge-base --is-ancestor HEAD origin/main` succeeds and `HEAD` is your refresh commit, the push already landed: go to step 5. Otherwise go to the first step whose output (`$C.stale`, `$C.refresh.md`, the commit) is missing.
2. `KB` is the brief's `KB checkout:` path. Make the clone, start it from the remote's `main` (never the checkout's local commits), and install the privacy hook:
   ```sh
   C=$(~/.pi/agent/skills/kb-capture/scripts/capture.sh clone "$KB" <slug>)
   git -C "$C" fetch -q origin main && git -C "$C" checkout -q -B main origin/main
   cp "$C/scripts/pre-push" "$C/.git/hooks/pre-push"
   ```
   Append `<ISO time> clone: $C` to the status file. Read `$C/AGENTS.md`. When `capture.sh clone` fails because `$KB` has local commits that diverge from `origin/main`, status `blocked:` with that message; those commits are someone's unpushed work.

Done when `$C` is on `origin/main` with the hook installed.

## 2. Find stale citations
`python3 "$C/scripts/kb-stale.py" --fetch --repin > "$C.stale"`. It fetches each cited repo's default branch, rewrites the moved citations to their new lines, and prints one row per citation that isn't ok.
- **Pages a running KB build owns:** a path listed in some `~/.local/state/kb-clones/<slice>/.git/kb-owned-paths` whose `~/.local/state/split/kb-<slice>.status.md` has no `done:` line. Restore those pages (`git -C "$C" checkout -- <page>`) and skip their rows; name them in the report as skipped, owned by that build.
- **Check each moved row:** a diff aligns identical lines, so a re-pin can land in a different function or block that holds the same text. Open the new lines at the tip and check that the function, block or key the claim names still encloses them. When it doesn't, put that citation back as it was and handle the row as `changed` in step 3.
Start `$C.refresh.md` with one line: `repinned <n> moved citations` (the moved rows you kept).
- Exit 0: go to step 4.
- Exit 1: step 3 for every row whose kind is `changed`, `file-changed`, `gone` or `broken`.
- Exit 2 (only `unchecked` rows, beside any re-pins): note those repos for the report, then step 4 when something was re-pinned; otherwise status `blocked:` with the `unchecked` lines, and stop.
Any `unchecked` rows alongside exit 1 also go in the report; they don't block the rest.

## 3. Re-verify each stale row
A row reads `<page>:<line> [^<label>]: <kind> <repo>:<path>[:a[-b]] @ <sha>`. Track it by page, footnote label and citation: line numbers shift as you edit. The repo's checkout is in `REPOS` of `scripts/kb-lint.py`; its tip is on the first lines of `$C.stale`.
1. Read every claim on that page that uses `[^<label>]`.
2. Find what changed and when:
   - `git -C <checkout> log --format='%h %cs %s' <sha>..<tip> -- <path>` (the commits and their dates) and `git -C <checkout> diff <sha> <tip> -- <path>`.
   - `gone`: find the commit that removed the path, `git -C <checkout> log -1 --format=%h --full-history --diff-filter=D <sha>..<tip> -- <path>` (without `--full-history` a deletion on a merged branch can be hidden), then `git -C <checkout> show -M --name-status --format= <commit> | grep -F -- '<path>'`. Don't put the path in that `show` as a pathspec, or a rename shows as a delete. An `R` line names the new path; a `D` line alone means it was deleted. Check the new path exists at the tip (`git -C <checkout> cat-file -e <tip>:<new path>`); when it doesn't, it was renamed again, so repeat the lookup for the new path from that commit.
   - `broken` (the pin doesn't resolve, e.g. a force-pushed branch): look for the same lines at the tip.
3. Still true at the tip: re-pin the citation to the tip lines that show it, `` `<repo>:<path>:<line>` @ `<tip as printed>` ``.
4. No longer true:
   - **Backed by Saje** (a claim using the footnote also cites `[[🧠 Corrections#cNNN]]`): apply the `AGENTS.md` conflict rule before any rewrite or removal. The tip settles it only when the claim says what the code does and the commits that changed it (step 2) are dated after her correction's **When:** in `raw/🧠 Corrections.md`. Then handle it as below and drop her footnote from any claim it no longer supports. Otherwise keep her claim, drop the contradicting citation from it, add a bullet under `## Open conflicts` saying what the tip code does (cited at the tip), and note it for step 5.
   - **Otherwise:** rewrite the claim to the current behavior, cited at the tip; or, when the thing it describes was removed, delete the claim or say what replaced it, citing the new location or the deleting commit.
5. Set the page's `updated:` to today whenever a claim's text changed; a re-pin alone leaves it.
6. Append one line to `$C.refresh.md`: `<page> [^<label>] <citation> <kind> → repinned | rewritten | conflict | removed: <why, one clause>`.

Done when every stale row in `$C.stale` has its line in `$C.refresh.md`.

## 4. Check and push
1. `python3 "$C/scripts/kb-stale.py"` exits 0 (or 2 with only the `unchecked` rows step 2 found), and `python3 "$C/scripts/kb-lint.py"` exits 0. A stale row left goes back to step 3. A lint error you can't fix from here (it names a repo checkout this machine lacks): commit your page changes in `$C`, status `blocked:` with the lint error and `$C`, and stop without pushing; the KB's rule is that lint passes before every push.
2. `git -C "$C" status --porcelain` is empty (nothing moved or stale): status `done: KB current`, `rm -rf "$C" "$C".*`, `git -C "$KB" pull -q --ff-only || true`, and stop.
3. Commit the pages: `git -C "$C" add pages && git -C "$C" commit -q -m "🧠 refresh: re-verify <n> citations against <repo tips>"`.
4. Push, up to three tries:
   1. `git -C "$C" fetch -q origin main && git -C "$C" rebase -q origin/main`. A conflict means another writer changed your lines: `git -C "$C" rebase --abort`, copy `$C.refresh.md` aside, and redo steps 1–4 on a fresh clone (this counts as a try).
   2. Append to `$C/log.md`: `## [<YYYY-MM-DD>] fix | staleness refresh`, then one line with the counts (repinned, rewritten, conflicts, removed) and each repo's tip; `git -C "$C" add log.md && git -C "$C" commit -q -m "🧠 log: staleness refresh"`. It is its own commit so a concurrent `log.md` append never conflicts with your pages.
   3. `git -C "$C" log --oneline origin/main..HEAD` shows exactly your two commits; run step 4.1's checks again on this tree. A stale or moved row the rebase brought in: `git -C "$C" reset -q --hard HEAD~1` (drops the log commit), rerun step 2 into `$C.stale`, handle the rows `$C.refresh.md` doesn't list yet (step 3), `git -C "$C" add pages && git -C "$C" commit -q --amend --no-edit`, and go back to 4.4.2.
   4. `git -C "$C" push -q origin HEAD:main`; the hook scans each commit. Rejected as non-fast-forward: `git -C "$C" reset -q --hard HEAD~1` (drops only the log commit) and try again. Blocked by the privacy scan: first `git -C "$C" reset -q --hard HEAD~1`, then take the value out of the page, `git -C "$C" add pages && git -C "$C" commit -q --amend --no-edit`, and try again.
   5. After three failed tries: status `blocked:` with `$C` and the last error; keep the clone.
The KB repo has no PR or CI, so the post-push protocol doesn't apply.

Done when your commits are on `origin/main`.

## 5. Conflicts and report
1. For each conflict, unless the brief's `Ledger:` is `none`, add a ❓ flag of 250 characters at most: `~/.pi/agent/skills/decision-ledger/scripts/ledger.sh add "<Ledger>" flag "$(~/.pi/agent/skills/decision-ledger/scripts/ledger.sh whoami --model <your model> --role kb-refresh)" "❓ <Saje's version> vs tip code <what it does> · page keeps hers ([[🧠 Page]])"`.
2. `mkdir -p ~/.local/state/split && cp "$C.refresh.md" ~/.local/state/split/<slug>.refresh.md`, then `rm -rf "$C" "$C".*` and `git -C "$KB" pull -q --ff-only || true`.
3. Status `done: <sha> · <n> repinned, <n> rewritten, <n> conflicts, <n> removed`, plus any unchecked repos.

Done when the status file has its `done:` line.
