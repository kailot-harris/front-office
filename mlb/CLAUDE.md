# MLB Analytics — Working Notes

Agent-facing operating rules for this repo. This file did not exist before
front-office issue #105; it was created specifically to hold the
shared-checkout rule below, and is the place to add future repo-wide
operating rules (mirroring the sibling NFL/WNBA Analytics repos' own
`CLAUDE.md` files).

## Shared-checkout discipline (front-office issue #105)

This repo's primary checkout (`MLB Analytics`) is shared between unattended
scheduled tasks and interactive/agent sessions. On 2026-11-10, that sharing
caused a real incident in a sibling sport repo with the identical setup:

1. A scheduled pipeline run succeeded, but a subagent had left the shared
   checkout on a feature branch (`chore/nfl-week9-visual-media`) with dirty,
   regenerated output instead of on `main`.
2. The next scheduled publish gate correctly refused to publish
   (`assertion E FAILED ... HEAD=chore/nfl-week9-visual-media expected=main`).
3. A *different* session then cleared the dirty tree with `git checkout -- .`
   before merging, rather than stashing it — permanently discarding 8
   regenerated JSON files and a cache file. Published data stayed ~30 hours
   stale until a manual re-run.
4. Two more same-day collisions in that repo had the same root cause: one
   working directory, several concurrent writers (a session switching
   branches twice mid-merge; two test/build runs colliding in one `.next`
   build directory).

The exposure is identical here: `scripts/run_pipeline_task.ps1` (the
Task-Scheduler-registered pipeline/publish run, `scripts/mlb_pipeline_task.xml`)
and `schedule_weekly_offseason.bat` (the daily offseason-monitor publish run)
both execute, unattended, in this same checkout that agents and interactive
sessions also use.

**Rules, going forward:**

- **Feature work happens in a worktree** (e.g. `.mlb-worktrees/<issue>`,
  matching the layout under `front-office/.mlb-worktrees/`), never directly
  in the primary `MLB Analytics` checkout. The primary checkout is treated as
  shared infrastructure, not a scratch workspace.
- **The primary checkout stays on `main` and clean.** If you must switch it
  to another branch for a one-off reason, switch it back to `main` and leave
  it with a clean working tree before you finish — do not leave it parked on
  a feature branch, and do not leave uncommitted output sitting in it.
- **Never run two builds, test suites, or pipeline invocations in one
  checkout at the same time.** Concurrent writers against one working
  directory is the root cause of all three 2026-11-10 collisions, not just
  the branch one.
- **Never clear a dirty tree with `git checkout -- .` (or `git reset --hard`,
  `git clean -fd`) without stashing first.** Always `git stash -u` (the `-u`
  matters — untracked regenerated artifacts are exactly what got discarded
  on 2026-11-10) before doing anything that could discard working-tree state
  you did not create and cannot reconstruct. If you don't need the stash
  afterward, drop it explicitly once you've confirmed you don't — don't rely
  on a destructive command to do that pruning for you.
- **Both scheduled entrypoints enforce this mechanically**, not just by
  convention: `scripts/run_pipeline_task.ps1`'s `Invoke-CheckoutSafetyGuard`
  and `schedule_weekly_offseason.bat`'s equivalent inline guard each
  `git stash -u` any dirty state, check out `main`, then re-verify (not just
  assume) that HEAD landed on `main` with a clean tree — and exit non-zero
  with a `[Checkout Guard]`-tagged log line in `logs/scheduled_runs.log`
  *before running anything else* if that verification fails. Neither guard
  silently discards work or silently runs from the wrong branch; both either
  land clean or refuse to proceed.

## History rows are committed apart from the publish (after NBA_analytics#472)
- `data/history/*.csv` rows can only be written on their own date, so they must not wait for the
  publish gate. After the publish step of every live run, `scripts/run_pipeline_task.ps1` runs `tools/commit_history.R`, which
  commits only `data/history` on top of `origin/main` and pushes it, blocked publish or not. It
  refuses (and commits nothing) if a row already on `main` was changed, other than the newest date's
  rows or pruned old ones.
- `tools/backup_accumulated_cache.ps1` also copies `data/history` to the daily backup folder.
- If you change a history writer or add a history file, update `HISTORY_FILES` in
  `tools/commit_history.R` and run `tests/test_commit_history.R`.

## Atomic writes; a broken history file is restored, never deleted (MLB-Analytics#292)
- New writers of `cache/`, `data/history/` and `web/public/data/` files use `R/atomic_write.R` (loaded by
  `config.R`): `write_rds_atomic()`, `write_json_atomic()`, `write_lines_atomic()`, `write_csv_atomic()`, or
  `write_atomic(path, writer)`. Never `saveRDS()`/`write_json()`/`writeLines()`/`write.csv()` onto the target,
  and never fall back to `file.copy()` over it.
- The forecast ledger and `data/history/ratings_history.csv` are written append-only (a write that removes rows
  on purpose passes `min_rows`; a file that drops old rows by design passes `count_old_rows`). A new ledger
  season replaces the old file only when `data/forecast_ledger_archive/forecast_ledger_<old season>.json` already
  holds all of its rows.
- A 0-byte or unparseable `forecast_ledger.json`, `ratings_history.csv`, `offseason_monitor.json` or
  `archive/offseason_2026_editions.json` is restored from git or the newest good copy in
  `<BackupRoot>/mlb/<date>/`; never delete it (deleting it starts the history over or backfills it from
  today's model). `logs/logs.duckdb` and `logs/logs_pending_*.tsv` exist only on disk and in that backup.

## Worktrees: never link to another checkout (incident 2026-11-16, MLB-Analytics#102)
- Never junction, symlink or hardlink anything (`cache/`, `cache/<subfolder>`, `web/node_modules`,
  `renv/library`, ...) from a worktree into the primary checkout or any other checkout. `git worktree remove`
  follows the link and deletes the target's files silently; a `cache/` junction emptied a sibling sport's
  primary `cache/` this way (NBA_analytics#163). Here, `logs/logs.duckdb` holds run history nothing can rebuild,
  and `cache/` takes a long refetch (see `tools/backup_accumulated_cache.ps1`).
- Instead: copy only the cache files the task needs, or point code at the primary's cache read-only via an env
  var, and run `npm ci` in the worktree's own `web/`.
- Before removing ANY worktree by ANY means, run the read-only check
  `powershell -NoProfile -ExecutionPolicy Bypass -File tools/remove_worktree.ps1 -Path <worktree> -WhatIf`
  (exit 1 = links found, each listed with its target). Delete each reported link on its own, never
  recursively (`cmd /c rmdir "<link>"` or `[System.IO.Directory]::Delete("<link>", $false)`), re-check, then
  run the same command without `-WhatIf`. It refuses the primary checkout, unregistered paths and any worktree
  that still holds a link, and only then runs `git worktree remove` (never `--force`).
- Never use plain `git worktree remove`, `Remove-Item -Recurse` or `rm -r` on a worktree that may hold a link.
  `python ~/.claude/skills/subagent-brief/scripts/cleanup_worktrees.py check --path <worktree>` is an
  equivalent read-only check.
- After the FIRST removal incident, stop all removals and audit every worktree; do not repair and continue.

## Before every push: `npm run prepush` (front-office#442)

CI runs on one shared desktop behind a one-slot host lock, so a push that fails
CI costs a full run for everyone queued behind it. Catch the cheap failures
locally first.

- **Run it in the worktree before every push:** `cd web && npm run prepush`.
  It always runs `npm run test:fast` (TypeScript, ESLint, vitest). When the
  change can affect R (CI's own rule, `.github/scripts/ci-changes.sh`, against
  `origin/main`), it adds the R parse check, the chart-script authenticity
  check and the full R test runner `.github/scripts/run-tests.R` (testthat). When anything under `web/public/data/` changed, it adds
  the front-office contract checks exactly as CI runs them (gate 5 forecast ledger and gate 6 Win Probability Added).
  `npm run prepush -- --all` runs every check whatever changed. It never runs
  the production build or the Playwright suite. Details:
  `web/scripts/prepush.mjs`.
- **Do not push when it fails.** If the same failure is on `origin/main`, fix
  main in its own PR first (see "Merging pull requests" below).
- **Say in the PR body that it passed**, with its time, under `## Checks`.
- It needs `npm ci` in the worktree's own `web/` and local R with the packages
  in `.github/r-dependencies.txt`. It does not run the front-office fabrication
  guard; CI still does.

## Merging pull requests (required checks are not enforced by GitHub)

GitHub cannot require passing checks on this private repository on the
current plan, so nothing stops a merge while CI is still running or red.
On 2026-11-25 NBA_analytics#263 was merged 14 seconds after its CI started;
both jobs then failed and that repo's main stayed red until a follow-up fix.

- Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`. It
  waits for every check, refuses on any failed or cancelled check, on a PR
  with no checks, or if the head moved, and then squash-merges with
  `--match-head-commit`. `--dry-run` shows what it would do.
- It also waits for every name in `.github/expected-checks.txt`
  (NBA_analytics#660) and refuses if that list cannot be read or a name never
  appears. Change the list in the same PR as a job is added, renamed or removed.
- Never merge with a bare `gh pr merge`, with `--admin`, or from the GitHub
  web UI while a check is pending or failing.
- A failing check that looks unrelated to the PR still blocks the merge. Fix
  main (or the check) in its own PR first, then update this PR from main.
- Pass the full 40-character head SHA you reviewed. If the head moves, review
  the new commits before merging.

## Live win probability (front-office#419)

MLB live win probability comes from the site's own win-expectancy model
(inning, half, outs, bases, score), fitted in R. Never ESPN's, MLB's own
feed, or Statcast win-expectancy columns. The 2026 flow archives are made
with a fit that holds 2026 out; don't regenerate them with a model that
includes 2026.
Records:
`gh api repos/kailot-harris/front-office/contents/docs/adr/0002-mlb-uses-its-own-live-win-probability-model.md -H "Accept: application/vnd.github.raw"`
`gh api repos/kailot-harris/front-office/contents/docs/adr/0003-mlb-2026-held-out-of-the-model-fit.md -H "Accept: application/vnd.github.raw"`
