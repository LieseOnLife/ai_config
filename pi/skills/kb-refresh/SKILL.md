---
name: kb-refresh
description: "Re-verify pages of Saje's KB (~/Obsidian/KB) whose cited code changed since they were written. Use when your brief's title starts with `KB refresh:`, or Saje asks to check the KB for stale pages."
---

# KB refresh

KB pages pin each code citation to a commit (`` `dd-source:path:88` @ `a1b2c3d` ``). `scripts/kb-stale.py` maps every cited line range through the diff from its pin to its repo's default branch. A **stale** citation is one whose cited lines changed, whose file is gone, or whose pin no longer resolves; a **moved** one only shifted and is re-pinned mechanically. A refresh re-verifies each stale citation against the new code and rewrites the page so it still states current truth. The KB's `AGENTS.md` holds the page rules and the conflict rule this follows.

Asked directly by Saje, with no brief: `KB` is `~/Obsidian/KB`, the ledger is `~/Obsidian/Tech-2/Datadog/Projects/🧠 KB.md`, and the slug is `kb-refresh-<YYYYMMDD>-<4 hex>`. First check that no refresh is running (a `~/.local/state/split/kb-refresh-*.status.md` with neither a `done:` nor a `blocked:` line); if one is, tell her its slug and stop. Then write the status lines below to `~/.local/state/split/<slug>.status.md` (`mkdir -p` it), so `/weekly` sees yours running.

## 1. Status and clone
1. Follow the brief's Report section first. Resuming with a `clone:` line in the status file: reuse the last one as `$C`. If `git -C "$C" fetch -q origin main && git -C "$C" merge-base --is-ancestor HEAD origin/main` succeeds and `HEAD` is your refresh commit, the push already landed: go to step 5. Otherwise go to the first step whose output (`$C.stale`, `$C.refresh.md`, the commit) is missing.
2. `KB` is the brief's `KB checkout:` path. Make the clone, start it from the remote's `main` (never the checkout's local commits), and install the privacy hook, as one command so nothing runs on a failed clone:
   ```sh
   C=$(~/.pi/agent/skills/kb-capture/scripts/capture.sh clone "$KB" <slug>) && [ -n "$C" ] && [ -d "$C/.git" ] && [ "$(cd "$C" && pwd -P)" != "$(cd "$KB" && pwd -P)" ] &&
     git -C "$C" fetch -q origin main && git -C "$C" checkout -q -B main origin/main && cp "$C/scripts/pre-push" "$C/.git/hooks/pre-push"
   ```
   It fails (for example `$KB` has local commits that diverge from `origin/main`, which are someone's unpushed work): status `blocked:` with its message, and stop. Never run `git -C "$C"` with an empty or unchecked `$C`: git then works in the current directory, which can be `$KB` itself. Append `<ISO time> clone: $C` to the status file. Read `$C/AGENTS.md`.

Done when `$C` is on `origin/main` with the hook installed.

## 2. Find stale citations
`python3 "$C/scripts/kb-stale.py" --fetch > "$C.stale"`. It fetches each cited repo's default branch and prints one row per citation that isn't ok, changing no page; `$C.stale` is the record of every original row, so it is written before anything is edited. Then, in this order:
- **Pages a running KB build owns:** a path listed in some `~/.local/state/kb-clones/<slice>/.git/kb-owned-paths` whose `~/.local/state/split/kb-<slice>.status.md` has neither a `done:` nor a `blocked:` line. Restore those pages (`git -C "$C" checkout -- <page>`), skip their rows here and in step 4, and name them in the report as skipped, owned by that build.
- **Fixed points, moved rows included:** a citation tied to one commit on purpose (the module release a caller uses, an old-vs-new comparison) never moves to the tip. Decide per citation, for every row except `broken` ones: it is a fixed point when its own commit carries the cited module's release tag (`git -C <checkout> tag --points-at <sha>` lists `<module>_v<version>`), or its bullet, that bullet's section, or the footnote ties that very citation to a version or tag (`In 0.3.1`, `at release 1.2.0`). "At the pin" and similar wording mean the snapshot the page was written from, not a fixed point; a caller or default-branch citation in the same footnote stays refreshable. For a fixed point, add `(release <version>)`, ``(tag `<tag>`)`` or `(pinned: <why>)` right after the citation, which `kb-stale.py` leaves alone from then on; record it in `$C.refresh.md` as `→ pinned` and leave it out of step 3.
- **Re-pin the moves:** `python3 "$C/scripts/kb-stale.py" --repin <every page except the skipped ones>` rewrites the remaining moved citations to their new lines (labelled ones are now pinned and stay put).
- **Check each re-pinned row:** a moved row's file changed, and a diff aligns identical lines, so its re-pin can land in a different function or block that holds the same text, even at the same line number. Open the new lines at the tip and check that the function, block or key the claim names still encloses them. When it doesn't, put that citation back as `$C.stale` shows it and handle the row as `changed` in step 3.
Start `$C.refresh.md` with one line: `repinned <n> moved citations` (the moved rows you kept).

Then go by the rows as they now stand, not by the exit code: any `changed`, `file-changed`, `gone` or `broken` row (moved rows you sent back included) → step 3 for each; otherwise → step 4. `unchecked` rows go in the report and don't block the rest; when they are the only rows and nothing was re-pinned, status `blocked:` with them, and stop.

## 3. Re-verify each stale row
A row reads `<page>:<line> [^<label>]: <kind> <repo>:<path>[:a[-b]] @ <sha>`. Track it by page, footnote label and citation: line numbers shift as you edit. The repo's checkout is in `REPOS` of `scripts/kb-lint.py`; its tip is on the first lines of `$C.stale`.
1. Read every claim on that page that uses `[^<label>]`.
2. Find what changed and when:
   - `git -C <checkout> log --format='%h %cs %s' <sha>..<tip> -- <path>` (the commits and their dates) and `git -C <checkout> diff <sha> <tip> -- <path>`.
   - `gone`: find the commit that removed the path, `git -C <checkout> log -1 --format=%h --full-history --diff-filter=D <sha>..<tip> -- <path>` (without `--full-history` a deletion on a merged branch can be hidden), then `git -C <checkout> show -M --name-status --format= <commit> | grep -F -- '<path>'`. Don't put the path in that `show` as a pathspec, or a rename shows as a delete. An `R` line names the new path; a `D` line alone means it was deleted. Check the new path exists at the tip (`git -C <checkout> cat-file -e <tip>:<new path>`); when it doesn't, it was renamed again, so repeat the lookup for the new path from that commit.
   - `broken` (the pin doesn't resolve, e.g. a force-pushed branch): look for the same lines at the tip.
3. A fixed point (step 2's test) is never re-pinned, rewritten from the tip or removed here: label it and record `→ pinned`. Still true at the tip: re-pin the citation to the tip lines that show it, `` `<repo>:<path>:<line>` @ `<tip as printed>` ``.
4. No longer true:
   - **Backed by Saje** (a claim using the footnote also cites `[[🧠 Corrections#cNNN]]`): apply the `AGENTS.md` conflict rule before any rewrite or removal. The tip settles it only when the claim says what the code does and the commits that changed it (step 2) are dated after her correction's **When:** in `raw/🧠 Corrections.md`. Then handle it as below and drop her footnote from any claim it no longer supports. Otherwise keep her claim, drop the contradicting citation from it, add a bullet under `## Open conflicts` saying what the tip code does (cited at the tip), and note it for step 5.
   - **Otherwise:** rewrite the claim to the current behavior, cited at the tip; or, when the thing it describes was removed, delete the claim or say what replaced it, citing the new location or the deleting commit.
5. Set the page's `updated:` to today whenever a claim's text changed; a re-pin alone leaves it.
6. Append one line to `$C.refresh.md`: `<page> [^<label>] <citation> <kind> → repinned | pinned | rewritten | conflict | removed: <why, one clause>`.

Done when every stale row in `$C.stale` has its line in `$C.refresh.md`.

## 4. Check and push
1. `python3 "$C/scripts/kb-stale.py" <every page except the ones step 2 skipped>` exits 0 (or 2 with only the `unchecked` rows step 2 found), and `python3 "$C/scripts/kb-lint.py"` exits 0. A stale row left goes back to step 3. A lint error you can't fix from here (it names a repo checkout this machine lacks): commit your page changes in `$C`, status `blocked:` with the lint error and `$C`, and stop without pushing; the KB's rule is that lint passes before every push.
2. `git -C "$C" status --porcelain` is empty (nothing moved or stale): status `done: KB current`, `rm -rf "$C" "$C".*`, `git -C "$KB" pull -q --ff-only || true`, and stop.
3. Commit the pages: `git -C "$C" add pages && git -C "$C" commit -q -m "🧠 refresh: re-verify <n> citations against <repo tips>"`.
4. Push, up to three tries:
   1. `git -C "$C" fetch -q origin main && git -C "$C" rebase -q origin/main`. A conflict means another writer changed your lines: `git -C "$C" rebase --abort`, copy `$C.refresh.md` aside, and redo steps 1–4 on a fresh clone (this counts as a try).
   2. Append to `$C/log.md`: `## [<YYYY-MM-DD>] fix | staleness refresh`, then one line with the counts (repinned, rewritten, conflicts, removed) and each repo's tip; `git -C "$C" add log.md && git -C "$C" commit -q -m "🧠 log: staleness refresh"`. It is its own commit so a concurrent `log.md` append never conflicts with your pages.
   3. `git -C "$C" log --oneline origin/main..HEAD` shows exactly your two commits; run step 4.1's checks again on this tree (same skipped pages). A stale or moved row the rebase brought in: `git -C "$C" reset -q --hard HEAD~1` (drops the log commit), rerun step 2 into `$C.stale`, handle the rows `$C.refresh.md` doesn't list yet (step 3), `git -C "$C" add pages && git -C "$C" commit -q --amend --no-edit`, and go back to 4.4.2.
   4. `git -C "$C" push -q origin HEAD:main`; the hook scans each commit. Rejected as non-fast-forward: `git -C "$C" reset -q --hard HEAD~1` (drops only the log commit) and try again. Blocked by the privacy scan: first `git -C "$C" reset -q --hard HEAD~1`, then take the value out of the page, `git -C "$C" add pages && git -C "$C" commit -q --amend --no-edit`, and try again.
   5. After three failed tries: status `blocked:` with `$C` and the last error; keep the clone.
The KB repo has no PR or CI, so the post-push protocol doesn't apply.

Done when your commits are on `origin/main`.

## 5. Conflicts and report
1. For each conflict, unless the brief's `Ledger:` is `none`, add a ❓ flag of 250 characters at most: `~/.pi/agent/skills/decision-ledger/scripts/ledger.sh add "<Ledger>" flag "$(~/.pi/agent/skills/decision-ledger/scripts/ledger.sh whoami --model <your model> --role kb-refresh)" "❓ <Saje's version> vs tip code <what it does> · page keeps hers ([[🧠 Page]])"`.
2. `mkdir -p ~/.local/state/split && cp "$C.refresh.md" ~/.local/state/split/<slug>.refresh.md`, then `rm -rf "$C" "$C".*` and `git -C "$KB" pull -q --ff-only || true`.
3. Status `done: <sha> · <n> repinned, <n> rewritten, <n> conflicts, <n> removed`, plus any unchecked repos.

Done when the status file has its `done:` line.
