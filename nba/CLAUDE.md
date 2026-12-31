# CLAUDE.md — NBA Analytics agent-facing operating rules

This file holds operating rules for any agent (or human) working in this
repo's checkouts. It is the canonical place for rules like the one below;
add further agent-facing rules here rather than scattering them across
HANDOFF.md or script comments.

## Checkout isolation (front-office issue #105)

**The primary checkout (`front-office/NBA Analytics`) is shared with the
Windows Task Scheduler job that runs this repo's daily pipeline and publish
gate (`schedule_daily.bat`, registered as "NBA Analytics Daily Pipeline").**
Treat it accordingly:

1. **Feature work happens in a worktree, never in the primary checkout.**
   Create a `git worktree` under `.nba-worktrees/<slug>` (see this
   repository's existing worktrees for the pattern) for any branch work,
   subagent task, or exploratory change. Do not `git checkout` a feature
   branch in the primary checkout.
2. **The primary checkout stays on `main` and clean.** If you ever find
   yourself in the primary checkout (path ends in `...front-office\NBA
   Analytics`, no worktree suffix) on a non-`main` branch, or with
   uncommitted changes that aren't about to be committed immediately,
   that is a bug to fix before doing anything else — not a state to work
   around.
3. **Never run two builds or test suites in the same checkout at once.**
   `web/.next` and R's `cache/` are shared, mutable state; a second
   concurrent `npm run build` / test run in the same checkout will corrupt
   or race the first one's output. Use a worktree (or at minimum, confirm
   nothing else is running there) before starting a build or test run.
4. **Never clear a dirty tree with `git checkout -- .` (or `git reset
   --hard`, `git clean -fd`) without stashing first.** If a checkout is
   unexpectedly dirty, run `git stash -u` (never drop it) before doing
   anything else, and investigate why it was dirty rather than assuming
   it's safe to discard. This is literally the failure mode from issue
   #105: a dirty tree full of regenerated, uncommitted JSON output was
   wiped with a bare `git checkout -- .`, discarding real pipeline output
   with no way to recover it.

### Why this exists

On 2026-11-10, the NFL sibling repo's scheduled pipeline ran successfully
in its primary checkout while a subagent had left that same checkout on
branch `chore/nfl-week9-visual-media`. The 08:00 publish gate correctly
refused to publish (assertion E: `HEAD=chore/nfl-week9-visual-media
expected=main`) — but at 08:03 a different agent cleared the dirty tree
with `git checkout -- .` before merging, discarding 8 regenerated JSON
files and a cache file. Published data stayed ~30 hours stale until a
manual re-run. Two more same-day collisions in sibling repos traced to the
same root cause: one working directory, several concurrent writers (a
session switching branches twice mid-merge; two test/build runs colliding
in one `web/.next` directory). The exposure is identical for every
scheduled task in this family (NBA, NFL, WNBA, MLB, Front Office Refresh
Slot B/C) because every one of them runs in the same directory interactive
sessions and agents also use.

`schedule_daily.bat` now enforces rule 4 mechanically for the scheduled
pipeline itself: before running anything, it `git stash -u`s a dirty tree
and checks out `main`, then verifies HEAD is `main` and the tree is clean
— failing loudly (non-zero exit, `[ERROR]` lines in
`pipeline_execution.log`) and refusing to run the pipeline if it can't
land there cleanly. See the "Checkout-safety guard" block in
`schedule_daily.bat` (just after `cd /d "%PROJECT_DIR%"`) for the exact
implementation. That guard protects the scheduled task; rules 1-3 above
are what keep the primary checkout in a state the guard can actually
recover from, and what protects interactive/agent sessions from each
other and from the scheduled task.

## History rows are committed apart from the publish (after NBA_analytics#472)
- `data/history/*.csv` rows can only be written on their own date, so they must not wait for the
  publish gate. After the publish step of every live run, `schedule_daily.bat` runs `tools/commit_history.R`, which
  commits only `data/history` on top of `origin/main` and pushes it, blocked publish or not. It
  refuses (and commits nothing) if a row already on `main` was changed, other than the newest date's
  rows or pruned old ones.
- `tools/backup_accumulated_cache.ps1` also copies `data/history` to the daily backup folder.
- If you change a history writer or add a history file, update `HISTORY_FILES` in
  `tools/commit_history.R` and run `tests/test_commit_history.R`.

## Atomic writes; a corrupt prediction log is restored, never deleted (NBA_analytics#514)
- New writers of `cache/` and `web/public/data/` files use `R/atomic_write.R` (loaded by `config.R`):
  `write_rds_atomic()`, `write_json_atomic()`, `write_lines_atomic()`, `write_csv_atomic()`, or
  `write_atomic(path, writer)`. Never `saveRDS()`/`write_json()`/`writeLines()`/`write.csv()` onto the target.
- The prediction log is written only with `write_rds_csv_pair_atomic()` (append-only; a write that removes
  rows on purpose passes `min_rows`). A 0-byte or unreadable log is restored from the newest good copy in
  `<BackupRoot>/nba/<date>/`; never delete it or let it be reseeded.

## Worktrees: never link to another checkout (incident 2026-11-16)
- Never junction, symlink or hardlink anything (`cache/`, `web/node_modules`, `renv/library`, ...) from a worktree
  into the primary checkout or any other checkout. `git worktree remove` follows the link and deletes the
  target's files silently; a `cache/` junction emptied a primary checkout's cache this way.
- Instead: copy only the cache files the task needs, or point code at the primary's cache read-only via an env
  var, and run `npm ci` in the worktree's own `web/`.
- Before removing ANY worktree by ANY means, run
  `python ~/.claude/skills/subagent-brief/scripts/cleanup_worktrees.py check --path <worktree>`
  (read-only; exit 1 = links found). Delete each reported link on its own (`cmd /c rmdir <link>`), re-check, then
  use `cleanup_worktrees.py remove-merged --path <worktree> --confirmed-by-user` rather than raw `git worktree remove`.
- After the FIRST removal incident, stop all removals and audit every worktree
  (`cleanup_worktrees.py incident --note "..."`); do not repair and continue.
- In this repo, `powershell -NoProfile -ExecutionPolicy Bypass -File tools/remove_worktree.ps1 -Path <worktree> [-WhatIf]` enforces this (#163): it refuses the primary checkout, unregistered paths and any worktree that still holds a link (listing each), and only then runs `git worktree remove`.

## Before every push: `npm run prepush` (front-office#442)

CI runs on one shared desktop behind a one-slot host lock, so a push that fails
CI costs a full run for everyone queued behind it. Catch the cheap failures
locally first.

- **Run it in the worktree before every push:** `cd web && npm run prepush`.
  It always runs `npm run test:fast` (TypeScript, ESLint, vitest). When the
  change can affect R (CI's own rule, `.github/scripts/ci-changes.sh`, against
  `origin/main`), it adds the R parse check, the chart-script authenticity
  check and only the `tests/test_*.R` files that changed or name a changed R file (several at a time; `--all` runs every one). When anything under `web/public/data/` changed, it adds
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
- It also waits for every name in `.github/expected-checks.txt` (#660) and
  refuses if that list cannot be read or a name never appears. Change the list
  in the same PR as a job is added, renamed or removed. The aggregator runs
  this copy, so it needs its own list.
- Never merge with a bare `gh pr merge`, with `--admin`, or from the GitHub
  web UI while a check is pending or failing.
- A failing check that looks unrelated to the PR still blocks the merge. Fix
  main (or the check) in its own PR first, then update this PR from main.
- Pass the full 40-character head SHA you reviewed. If the head moves, review
  the new commits before merging.

## Betting-term policy (owner, 2026-12-03 and 2026-12-04; NBA_analytics#351)

The canonical list is the front-office aggregator CLAUDE.md "Betting-term
policy" ("price forms only"); keep this repo's term guards in sync with it.
Only words for actual bets are banned.

- Banned: bet-price forms of odds ("betting odds", "odds-on", `american_odds`,
  `decimal_odds`, `fractional_odds`, `market_odds`, `implied_probability`),
  wager(s), stake(s) (as bets), moneyline, parlay, sportsbook, bookmaker,
  vig/vigorish, spread(s), over/under, bet/bets/betting, gambling.
- Allowed (do not ban): bare "odds", log_odds, "playoff odds",
  favorite(s), upset(s), juice (a player name). Term-guard regexes (e.g.
  `FORBIDDEN_BETTING_RE` in `web/tests/contracts/game_detail.contract.test.ts`)
  must not ban them.
- Still avoid "playoff odds" style phrasing in new UI text; say "playoff
  chances" or "probability" instead.
- No odds API keys, odds endpoints, or market-alert webhooks. The old
  `live_game_listener.R` was removed for this reason.
