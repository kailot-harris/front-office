# NFL Analytics — Working Notes

## Environment
- Repo root: `<workspace>\front-office\NFL Analytics` (Bash path
  `/c/<workspace>/front-office/NFL Analytics`). Note the `front-office\` segment —
  this file omitted it until 2026-10-26, and the sibling sport repos sit alongside this one under
  that same parent. This is a git repo (initialized during Phase 0),
  unlike the WNBA sibling repo's own early history.
- R invocation path and the "write R to a temp `.R` file, don't inline `Rscript -e`" caution from
  the WNBA sibling repo have not yet been independently re-verified against this machine/repo — a
  future agent running R here for the first time should confirm the Rscript.exe path and inline-`-e`
  behavior itself rather than assuming the WNBA repo's exact findings carry over unchanged, and
- Confirmed live (2026-09-30): `C:\Program Files\R\R-4.5.2\bin\Rscript.exe` **segfaults (exit
  139) instead of erroring cleanly** when pointed at a relative path that doesn't resolve to an
  existing file — e.g. running `.claude/skills/<name>/scripts/foo.R` from this repo's root
  crashes, because repo-local `.claude/` has no `skills/` subfolder; user-level skills actually
  live under `C:\Users\<user>\.claude\skills\`. Always use the absolute path when invoking a
  user-level skill's `.R` scripts from this repo, and treat a bare "Segmentation fault" from
  Rscript here as a signal to check the path first, not a script-logic bug.
  should update this section with what it actually finds.
- `config.R` and `tools/derive_nfl_constants.R` were built and run against **real**
  `nflreadr::load_schedules()` / `nflreadr::load_teams(current = TRUE)` data on 2026-09-16 — see
  `config.R`'s header comment and `tools/derive_nfl_constants.R` for full derivation methodology.
  Re-run the derivation script and re-verify structural facts (roster limits, team list, playoff
  format) at the start of each new season before trusting downstream modeling — nflverse data,
  franchise names/locations, and league rules (season length, playoff field) have all changed
  before and are exactly the class of fact this repo re-verifies rather than assumes.

## Data quirks that will silently corrupt results if missed
- **ESPN's NFL injuries JSON feed has no top-level `athlete.id` field** — confirmed live against
  `site.web.api.espn.com/apis/site/v2/sports/football/nfl/injuries` on 2026-09-16 (see
  `docs/NFL_REPLICATION_PLAN.md` §2 for the verbatim example payload). The real ESPN athlete ID
  must be parsed out of the athlete's `links[].href` "Player Card" URL (e.g.
  `.../nfl/player/_/id/4430821/...` → `4430821`), not read from `athlete.id` (that field, when
  present at all, is the injury-report-entry ID, not a player ID). This is the **exact same
  quirk** the WNBA Analytics sibling repo's ESPN injuries feed has — `injury_scraper.R` in this
  repo must reuse that proven href-parsing approach rather than assuming `athlete$id` exists.
- **Use `nflreadr::load_*()` functions, not nflfastR's `fast_scraper_*()` functions.** Live
  verification of nflfastR's own changelog (2026-09-16) shows `fast_scraper_roster()` /
  `fast_scraper_schedules()` are deprecated in favor of nflreadr's `load_rosters()` /
  `load_schedules()`, and nflfastR now re-exports nflreadr's `load_pbp()` /
  `load_player_stats()` / `load_team_stats()` rather than maintaining independent versions.
  nflfastR's older dependency, the `nflfastR-raw` GitHub repo, is frozen and will not receive
  2026+ seasons — any code path that pins to it directly is broken for current data. Call
  `nflreadr::load_*()` directly (see `docs/NFL_REPLICATION_PLAN.md` §2 for the full verified
  function/coverage-window table: `load_pbp()` 1999+, `load_snap_counts()` 2012+,
  `load_participation()`/`load_nextgen_stats()` 2016+, with 2023+ `load_participation()` data
  FTN-sourced and released only after the postseason completes — do not assume in-season
  participation features are live-usable for the current season).
- **Four competing NFL player-ID schemes exist** (ESPN athlete IDs, GSIS IDs — nflverse's own
  primary key, PFR IDs, NFL.com/NGS-style IDs) — a materially larger join-mismatch risk than the
  WNBA repo ever had, since that repo mostly dealt with one ID space (ESPN) plus name-based
  fallbacks. Use `nflreadr::load_ff_playerids()` as the canonical cross-source crosswalk at every
  join point that mixes ID schemes, and add a post-join match-rate assertion (fail loudly below a
  threshold) rather than trusting a join to "just work" silently at zero/near-zero matches.

## Constants convention — single source of truth, never duplicate a constant at a call site
Every sport-specific structural or modeling constant lives in `config.R` and only in `config.R`
(`NFL_TEAMS`, `NFL_TEAM_COUNT`, `NFL_ROSTER_MAX`, `NFL_GAMEDAY_ACTIVE_MAX`,
`NFL_PRACTICE_SQUAD_SIZE`, `NFL_SEASON_GAMES`, `NFL_MARGIN_SIGMA`, `NFL_HCA`,
`NFL_PLAYOFF_FIELD` and its related seed/bye constants, `ROLLING_WINDOW_SIZE`, the `CACHE_*`
filepaths, etc. — see `config.R` itself for the current authoritative list, not a copy of it
restated here, since these get re-benchmarked over time and a second list would itself drift).
Every other script in this repo must `source("config.R")` and reference these symbols directly —
treat a script that re-types a numeric literal or re-derives a constant locally instead of
sourcing `config.R` as a bug, not a style nit.

This is a **ported-bug lesson**, not a hypothetical concern: the WNBA Analytics sibling repo's own
remediation history (Finding C-1) is a documented case where a modeling constant (home-court
advantage) was hardcoded a second time at a live call site instead of being read from `config.R`,
silently drifted out of sync with the config value, and implied a materially wrong
win-probability curve until caught. NFL's config surface is larger than WNBA's (more structural
constants, more data-source options, more ID schemes to reconcile — see the quirks above), which
makes this exact failure mode *more* likely to recur here, not less, absent explicit discipline
from Phase 0 onward. The `.claude/skills/config-constant-drift-audit` skill in this repo exists
specifically to mechanically check for this class of drift — run it before merging any change
that touches a modeling/structural constant.

## Process / conventions
- No secrets are ever hardcoded in this repo. `config.R`'s `DISCORD_WEBHOOK` is read via
  `Sys.getenv("DISCORD_WEBHOOK", "")`; any future API key (e.g. an Odds API key) must follow the
  same pattern — empty-string default, never a literal credential committed to a file.
- The ops alert (`notify_pipeline_ops.R`, last pipeline stage) needs one of two environment variables, which only
  the owner sets. Without them its output in `logs/pipeline_execution.log` says:
  "Nothing was sent: neither DISCORD_OPS_WEBHOOK_URL nor NFL_DISCORD_OPS_WEBHOOK_URL is set."
  It reads the run's `log_warn()` and `log_error()` lines, so a
  stage that wants the owner to see a problem logs it that way (`cat()`, `message()` and `warning()` are not picked up).
- Every empirically-derived constant in `config.R` documents its derivation inline (script used,
  date run, data window, comparison figures considered and rejected) — see `NFL_MARGIN_SIGMA` and
  `NFL_HCA`'s comments for the pattern. Follow the same documentation density for any new derived
  constant rather than just dropping in a bare number.
- Multi-agent build work is tracked in dated `docs/task_assignments_phaseN.md` files (Task
  Tracker table + wave dependency graph + interface contracts + append-only Handoff Notes),
  scaffolded via the `.claude/skills/remediation-phase-scaffold` skill. Read the current phase
  file's Handoff Notes before touching any script another agent already built — real filenames
  and schemas sometimes diverge from what an earlier plan document proposed.
- `docs/NFL_REPLICATION_PLAN.md` documents Phase 0's live-verified research (data-source
  decisions, coverage windows, playoff-bracket structure, ID-crosswalk strategy) — treat it as a
  historical design reference and factual foundation for later phases, not as a substitute for
  re-verifying a fact that may have changed (nflverse coverage windows, vendor market-key names,
  and league rules all shift over time).
- Stage scripts in `run_full_pipeline.R`'s eventual DAG must expose a callable function that the
  orchestrator invokes explicitly, never rely on a `sys.nframe() == 0`-style top-level-only guard
  to decide whether to execute — `source()`ing a stage from an orchestrator changes frame depth,
  so a frame-depth guard silently no-ops under `source()` while still reporting success. This is a
  documented WNBA-repo failure mode (see `docs/NFL_REPLICATION_PLAN.md` §1) to avoid from the
  start here, not fix after the fact.

## Betting-term policy (owner, 2026-12-03/04; issue #269)
The canonical list lives in the front-office aggregator `CLAUDE.md` "Betting-term policy"
("price forms only"); this is the NFL copy. If they differ, the aggregator wins.
- Banned (words for actual bets and bet prices): bet-price forms of odds (`betting odds`,
  `odds-on`, `american_odds`, `decimal_odds`, `fractional_odds`, `market_odds`,
  `implied_probability`), wager, stake (as a bet), moneyline, parlay, sportsbook, bookmaker,
  vig/vigorish, spread(s), over/under, bet/bets/betting, gambling.
- Allowed: bare "odds", `log_odds`, "playoff odds", "favorite"/"favorites", "upset"/"upsets",
  "juice", and other ordinary sports words that overlap ("total", "line", "covered", "picks",
  "edge", "props"). "Playoff odds"-style phrasing is still avoided in new UI text; prefer
  "playoff probability".
- Term guards live in `web/tests/**` (component and contract tests) and `tests/test_*.R`. Ban
  only the forms above (plus identifiers of the removed betting schema such as `sharp_book`,
  `key_number_flag`, `over_under`, `point_spread`, `kelly`, `closing line`). Never add
  ordinary sports words to a guard.

## Shared-checkout safety (front-office issue #105)
The repo root (`<workspace>\front-office\NFL Analytics`) is the **primary
checkout** — the same directory Windows Task Scheduler's `NFL_analytics_task_01` (05:15
pipeline, `schedule_daily.bat`) and `NFL_analytics_publish_01` (09:00 publish gate,
`schedule_publish.bat`) run in, and the same directory interactive sessions and subagents
land in by default.

**The rule: feature work happens in a worktree; the primary checkout stays on `main` and
clean.** Do not leave the primary checkout on a feature branch, and do not leave it dirty.
If you need to branch, `git worktree add` a sibling directory (see the existing
`.nfl-worktrees\<name>` / `_worktrees\<name>` siblings for the pattern already in use in
this project) and do the work there instead of switching the primary checkout's branch.

This is not a hypothetical: on 2026-11-10 a subagent left the primary checkout on
`chore/nfl-week9-visual-media` with uncommitted changes. The 08:00 publish gate correctly
refused (`assertion E FAILED ... HEAD=chore/nfl-week9-visual-media expected=main`), but at
08:03 a different agent ran `git checkout -- .` to force the tree clean before merging,
which **silently discarded 8 regenerated JSON files and a cache file** — not a merge, a
checkout, so git gave no conflict warning at all. Published data stayed ~30 hours stale
until a manual re-run. The same day, two more collisions hit this project from the same
root cause (one working directory, several writers): a second session switching branches
twice mid-merge, and two test/build runs colliding in one `web/.next` directory.

Rules that follow from this, in order of how often they matter:
1. **Never run two builds/test suites against one checkout at the same time.** If a build
   or test run is already in flight in a directory, use a worktree for the second one
   rather than sharing the tree.
2. **Never clear a dirty tree with `git checkout -- .` (or `git reset --hard`) without
   stashing first.** `git stash -u` preserves tracked and untracked changes and is
   trivially reversible (`git stash pop`); `git checkout -- .` is not — it throws the
   changes away with no prompt, no conflict marker, and no record other than the stash you
   didn't take.
3. **Scheduled tasks enforce this themselves, in code, not just by convention.**
   `schedule_daily.bat` and `schedule_publish.bat` each run a checkout-safety guard
   immediately after `cd`-ing into the project directory and before touching R or the
   publish gate: if the tree is dirty, the guard `git stash push -u`s it (never discards
   it), then `git checkout main`s; if the stash, the checkout, the resulting branch, or the
   resulting tree isn't exactly "clean HEAD on `main`", the guard fails loudly — a clear
   `[ERROR] Checkout guard: ...` line in `logs\pipeline_execution.log` plus a non-zero exit
   — instead of silently running the pipeline/gate from the wrong branch or discarding
   whatever was there. See the comment block at the top of each guard (right after the
   `:inseason` `cd /d "%PROJECT_DIR%"` line) for the exact steps, and
   `docs/SCHEDULING.md` for the operator-facing summary.
4. `NFL_PROJECT_DIR` (both wrappers) only redirects *which* directory a wrapper run targets
   (e.g. for exercising a wrapper from a worktree without touching the primary checkout's
   logs) — it does not by itself prevent a shared-checkout collision in whichever directory
   ends up set, which is why the guard in point 3 exists independently of it.
5. Both wrappers also fast-forward `main` to `origin/main` right after the guard (#148,
   `tools/ff_main.bat`): a failed fetch is a `[WARN]` and the run goes on; a `main` that
   cannot fast-forward is an `[ERROR]` and nothing runs. It never resets. Do not commit
   directly on the primary's `main`: a local-only commit makes every scheduled run stop.

## History rows are committed apart from the publish (after NBA_analytics#472)
- `data/history/*.csv` rows can only be written on their own date, so they must not wait for the
  publish gate. After the publish step of every live run, `schedule_publish.bat` runs `tools/commit_history.R`, which
  commits only `data/history` on top of `origin/main` and pushes it, blocked publish or not. It
  refuses (and commits nothing) if a row already on `main` was changed, other than the newest date's
  rows or pruned old ones.
- `tools/backup_accumulated_cache.ps1` also copies `data/history` to the daily backup folder.
- If you change a history writer or add a history file, update `HISTORY_FILES` in
  `tools/commit_history.R` and run `tests/test_commit_history.R`.

## Atomic writes; a corrupt prediction log is restored, never deleted (NFL_analytics#416)
- New writers of `cache/`, `data/history/` and `web/public/data/` files use `R/atomic_write.R` (loaded by
  `config.R`): `write_rds_atomic()`, `write_json_atomic()`, `write_lines_atomic()`, `write_csv_atomic()`,
  `append_csv_rows_atomic()` (append-only CSV logs), or `write_atomic(path, writer)`. Never
  `saveRDS()`/`write_json()`/`writeLines()`/`write.csv()`/`write.table(append = TRUE)` onto the target.
- The prediction log is read only with `read_prediction_log()` and written only with
  `write_prediction_log_atomic()`: a log that exists but cannot be read stops the stage, and a write that
  loses rows or any `LOGGED_PREGAME` row is refused. A 0-byte or unreadable log (or `accuracy_history.rds`)
  is restored from the newest good copy in `%USERPROFILE%\front-office-backups\nfl\YYYY-MM-DD\`; never
  delete it: a missing log is refilled with `BACKTEST_PREWEEK` rows made after the games.

## Worktrees: never link to another checkout (incident 2026-11-16)
- Never junction, symlink or hardlink anything (`cache/`, `web/node_modules`, `renv/library`, ...) from a worktree
  into the primary checkout or any other checkout. `git worktree remove` follows the link and deletes the
  target's files silently; a `cache/` junction emptied the NBA primary checkout's cache this way
  (NBA_analytics#163), and three worktrees of this repo held `web/node_modules` junctions into the primary (#151).
- Instead: copy only the cache files the task needs, or point code at the primary's cache read-only via an env
  var, and run `npm ci` in the worktree's own `web/`.
- Before removing ANY worktree by ANY means, run
  `python ~/.claude/skills/subagent-brief/scripts/cleanup_worktrees.py check --path <worktree>`
  (read-only; exit 1 = links found). Delete each reported link on its own (`cmd /c rmdir <link>`), re-check, then
  use `cleanup_worktrees.py remove-merged --path <worktree> --confirmed-by-user` rather than raw `git worktree remove`.
- After the FIRST removal incident, stop all removals and audit every worktree
  (`cleanup_worktrees.py incident --note "..."`); do not repair and continue.
- In this repo, `powershell -NoProfile -ExecutionPolicy Bypass -File tools/remove_worktree.ps1 -Path <worktree> [-WhatIf]`
  enforces this (#151): it refuses the primary checkout, unregistered paths and any worktree that still holds a link
  (listing each, with its target), and only then runs `git worktree remove`. `-WhatIf` is the read-only check
  (exit 1 = links found, exit 7 = a live process is running out of the worktree).
- A worktree with a live process in it is the other way a removal half-succeeds: on 2026-12-07 a `vitest run`
  started four hours earlier still held `.nfl-worktrees/livewall-resort-flake/web/node_modules`, so
  `git worktree remove` deregistered the worktree and deleted most of its files before failing with
  "Invalid argument" — a half-deleted tree that `git worktree list` no longer mentioned. `remove_worktree.ps1`
  now refuses up front when a process is running out of the target (exit 7, listing each pid and command line),
  and if a removal fails anyway it re-reads the actual state and reports a half-removed tree as such (exit 8)
  rather than saying nothing happened. Stop the processes; never kill a process you did not start without asking.
- The append-only files (`cache/prediction_accuracy_log.rds`, `cache/accuracy_history.rds`, `logs/logs.duckdb`)
  are copied after each scheduled pipeline run to `%USERPROFILE%\front-office-backups\nfl\YYYY-MM-DD\` by
  `tools/backup_accumulated_cache.ps1` (#152; 30 daily folders kept). Restore from there, never from a worktree.

## Folder layout
Repo root holds the pipeline `.R` scripts, deliberately flat: every script `source()`s its
siblings by bare filename (e.g. `source("config.R")`), and `run_full_pipeline.R`'s `run_stage()`
will source each stage script the same way once it exists. Do not move these into a subfolder:
- `agents/` — per-subagent task briefs. Pure documentation, not sourced by any code.
- `docs/` — planning/report/tracking markdown (`NFL_REPLICATION_PLAN.md`,
  `task_assignments_phaseN.md`, etc.).
- `data/` — loose data artifacts, separate from `cache/` (runtime-generated caches).
- `cache/` — runtime-generated cache files (`config.R`'s `CACHE_PBP`, `CACHE_SCHEDULES`,
  `CACHE_ROSTERS`, `CACHE_INJURY_DATA`, `CACHE_PARTICIPATION`, `CACHE_NEXTGEN_STATS`,
  `CACHE_PLAYER_PROPS`, etc. all point here). `cache/participation_cache.rds` and
  `cache/player_id_crosswalk.rds` are fetched third-party tables and are not committed
  (NFL_analytics#450): each checkout builds its own on first use. Do not `git add` them or any
  other fetched table; `tests/test_player_id_crosswalk.R` fails if either is tracked.
- `tools/` — one-off utility/derivation scripts not part of `run_full_pipeline.R`'s DAG (e.g.
  `tools/derive_nfl_constants.R`). Each should `setwd()` to the project root before
  `source()`-ing dependencies by bare filename, so it runs correctly regardless of invocation
  location. Resolve that root at run time (`NFL_PROJECT_DIR`, else the script's own
  `--file=` location, else a working directory holding `config.R`); never hard-code an
  absolute local path.
- `.claude/skills/` — repo-specific agent tooling conventions (deep-review-to-manuscript,
  render-and-inspect-quarto, remediation-phase-scaffold, config-constant-drift-audit,
  pipeline-freshness-audit), adapted from the WNBA Analytics sibling repo.

## Before every push: `npm run prepush` (front-office#442)

CI runs on one shared desktop behind a one-slot host lock, so a push that fails
CI costs a full run for everyone queued behind it. Catch the cheap failures
locally first.

- **Run it in the worktree before every push:** `cd web && npm run prepush`.
  It always runs `npm run test:fast` (TypeScript, ESLint, vitest). When the
  change can affect R (CI's own rule, `.github/scripts/ci-changes.sh`, against
  `origin/main`), it adds the R parse check, the chart-script authenticity
  check and only the `tests/test_*.R` files that changed or name a changed R file (several at a time; `--all` runs every one). When anything under `web/public/data/` changed, it adds
  the front-office contract checks exactly as CI runs them (gate 5 forecast ledger, gate 6 Win Probability Added and gate 7 standard scores).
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
