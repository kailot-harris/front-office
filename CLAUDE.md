# front-office (aggregator) — Working Notes

## Keep the main checkout on `main`

Scheduled refresh tasks (`tools/run_refresh_slot.ps1`) run from this repo's
primary checkout, so:

- Do feature work in a `git worktree`, not in the primary checkout.
- Leave the primary checkout on `main` with a clean tree.
- Never run two builds or test suites in the same checkout at once.
- Never clear a dirty tree with `git checkout -- .` or `git clean`. Stash it
  (`git stash -u`) instead.

`run_refresh_slot.ps1` enforces this with `Assert-ScheduledCheckoutSafety`,
which stashes (never discards) and fails loudly if it can't restore `main`.
Background and follow-ups: issue #105.

## Sport nav changes: the subtree-pull nav gate (#410)

A sport that adds, removes or renames a page needs a matching aggregator
change: `nav/switcher.json`, the page counts
(`node tools/fill_page_counts.mjs --write .`), or the same `navOrder.ts` edit
in the other sports. `.github/workflows/sync-sports.yml` runs
`tools/check_sport_nav_sync.mjs` and `tools/test_switcher_table.mjs` after
each sport's subtree pull. If that pull makes them fail in a new way, it is
not pushed to `main`. It goes to a `sync/nav-hold-<sport>` branch with a pull
request instead, and the other sports keep syncing and deploying.

- **To release a held sport:** push the aggregator change to that PR's branch,
  check that both scripts pass, and merge. Don't edit `nav/switcher.json` for
  a sport change on `main` before its pull lands, because that breaks `main`
  the other way. The PR is opened with the workflow token, so its CI starts
  only after the first push from a person or an agent.
- **Never force-push a `sync/nav-hold-*` or `sync/drift-hold-*` branch.** The
  workflow doesn't either. Newer sport commits wait on the sport repo and are
  pulled by the first sync after the PR merges.
- **If `main` already fails the nav checks** in exactly the same way before a
  pull, the pull goes ahead as before, because holding it would not make
  `main` deployable.
- **Shared UI drift (#446).** The same gate runs
  `tools/check_shared_file_drift.mjs` and
  `tools/sync-fo-shared-ui.mjs --mirrors mlb/web nba/web nfl/web wnba/web`.
  A pull that breaks them goes to `sync/drift-hold-<sport>` (a pull that
  breaks both goes to `sync/nav-hold-<sport>`). Fix the copy in the sport
  repo, then close that PR and delete its branch; the next sync pulls the
  fixed sport. Pulls that only change `<sport>/web/public/data` or
  `<sport>/data` skip both gates.
- **Planned shared-UI release:** the sports land one at a time, so set the
  repository variable first (`gh variable set SHARED_UI_RELEASE --body
  "<issue>"`) and delete it once all four have landed. While it is set, each
  sport's copy is checked only against its own `lib/fo-shared.json`, both in
  the sync gate and in `check-shared-file-drift.yml` (pushes and PRs).
  Sync commits are pushed with the workflow token, so they start no
  workflow runs on `main`; the sync gate is their only drift check.
- **R import and design-token checks (#498).** After the nav and drift
  checks, the gate runs `tools/sync_sport_checks.mjs --sport <sport>`: the R
  offline-import scan of that sport's folder, and the design-token check
  (held only when the pull makes it fail in a new way). A pull it fails goes
  to `sync/checks-hold-<sport>`; fix it in the sport repo, then close that PR
  and delete its branch. If the gate, or a check inside it, cannot run, the
  sport is held, and the run's last step (after the push and the deploy
  dispatch) fails with "GATE CRASHED" or "A CHECK COULD NOT RUN". Tests:
  `node tools/test_sync_sport_checks.mjs`, `bash tools/test_sync_gate.sh`,
  `node tools/test_sync_workflow_glue.mjs`. The
  scanner `tools/check_r_offline_imports.mjs` is a shared file: each sport
  repo carries a byte-identical copy and runs it on its own pull requests, so
  change it here and in all four sport repos in one round.
- On pull requests, `check-drift` and `check-nav-sync` run only when the PR
  touches the files they compare; otherwise they show as skipped, which
  `merge_when_green.sh` accepts. Pushes to `main` always run them.

## Betting-term policy

Owner decisions 2026-12-03 and 2026-12-04 (issue #250). The site shows no
betting data. Banned words are only words for actual bets. Ordinary sports
words that overlap with betting talk are allowed. In new UI text, still avoid
"playoff odds" style phrasing; say "playoff chances" or "probability".

`scripts/predeploy_gate.mjs` gate 4 (hard gate, run by
`.github/workflows/deploy.yml`) checks every published JSON file under
`{mlb,nba,nfl,wnba}/web/public/data/**` (including per-game `flow/`) and
every JSON file under this repo's `schemas/` (#342), plus the site search
index (`search-index.json`, #317), built in memory from those published
files as `tools/build_search_index.mjs` builds it at deploy. It reads object keys
and string values (schema `description` text too, so never quote a banned
word as an example there), splits snake_case, camelCase, hyphens and
slashes, and matches whole words. Keep this list and the lists in the gate
in sync. Tests: `node tools/test_predeploy_betting_terms.mjs`.

Contract gates in the same script. Gates 5 and 6 hold back only the failing
sport at deploy (owner decision 2026-12-10, #357): `deploy.yml` sets
`PREDEPLOY_HOLD_BACK=1`, rebuilds that sport from its tag
`release-<sport>-latest` (its last good deploy) and publishes the others.
Every sport failing still blocks, and so does any failure in the pull-request
check or a local run (hold-back off). Gate 7 and gates 1-4 block the whole
deploy. Tests: `node tools/test_predeploy_hold_back.mjs`. Sport repos should
still run these checks before pushing:

- Gate 5, forecast ledger (#298): `scripts/forecast_ledger_check.mjs`,
  schema `schemas/forecast_ledger.schema.json`, doc `docs/forecast-ledger.md`.
  Append-only against the live site and against git history (#356; if
  neither can be read the gate fails). Owner corrections live in
  `<sport>/data/forecast_ledger_corrections.json` (schema
  `schemas/forecast_ledger_corrections.schema.json`, #355). **Only the
  owner adds correction entries; agents never do**, even to unblock a
  deploy: report the row instead.
- Gate 6, Win Probability Added (#342): `scripts/wpa_check.mjs`, schemas
  `schemas/player_wpa.schema.json` and `schemas/wpa_game.schema.json`, doc
  `docs/win-probability-added.md`.
- Gates 5 and 6 also run against one sport repo checkout (#357):
  `node scripts/forecast_ledger_check.mjs --sport <sport> --repo <dir>` and
  `node scripts/wpa_check.mjs --sport <sport> --repo <dir>`; see "For sport
  repos" in each doc for pinning.
- Gate 7, standard scores (#381): `scripts/standard_scores_check.mjs`,
  schema `schemas/standard_scores.schema.json`, convention
  `docs/zscore-convention.md` (section 3.6, #344). Checks every published
  JSON that carries a `standard_scores` block (files without one are
  skipped): block schema; new `<key>_percentile_<peer>` / `<key>_z_<peer>`
  fields (camelCase `<key>PercentileLeague`, nested `percentile_league`
  beside `value`) are null or a percentile in (0, 100) to 1 dp / a z to
  2 dp; null unless the stat's status is `ranked` (`wpa_total` alone may also
  be `early_read`, owner decision 2026-12-31) and its peer group has 10
  or more members; each field's stat is listed in `standard_scores.stats`;
  key names follow the pattern (legacy `*_zscore` keys are untouched).
  Tests: `node tools/test_standard_scores.mjs`.
  A file whose top level is an array gets its block from a sidecar
  `<name>.standard_scores.json` (`{"standard_scores": {...}}`) beside it.

**Banned:**

- Bet-price forms of odds: "betting odds", "odds-on", `american_odds`,
  `decimal_odds`, `fractional_odds`, `market_odds`, `implied_probability`
  (any case style).
- wager(s), stake(s) (as bets), moneyline, parlay, sportsbook, bookmaker,
  vig, vigorish, spread(s), over/under (`over_under`, `overUnder`),
  bet/bets/betting, gambling. The gate also catches close variants
  (wagered, wagering, staked, bettor(s), gamble, gambler(s)).

**Allowed (do not ban):** odds (bare), log_odds / log-odds, "playoff odds",
"postseason odds", favorite(s), upset(s), juice (a player is named Juice
Scruggs).

The sport repos keep their own scans (`mlb/tools/publish_web.R`,
`nba/rotation_file_checks.R`, NFL `config.R`); change those in their own
repos, not here.

## Live, Game flow and Replay parity (#419)

All four sports use one shared Game flow, Replay and live-view layer; a sport
supplies only its win-probability model and data adapter. Don't add
sport-specific copies. No sport's old flow code is removed until the shared
layer reproduces its archives and live win probability within rounding.
Record: `gh api repos/kailot-harris/front-office/contents/docs/adr/0001-one-shared-flow-and-live-layer.md -H "Accept: application/vnd.github.raw"`

## Disk space: worktrees are removed nightly (2026-12-11 incident)

On 2026-12-11, 134 new worktrees, 94 of them with their own `node_modules`,
took the drive from 61.5 GB to 3.3 GB free in about a day. Three guards follow:

- `tools/run_disk_alarm.ps1` (#458): Discord alert below 40 GB, again below 15 GB.
- Outside this repo, in the agents' shell guard on the owner's machine (not
  in git): new worktrees and npm/pnpm/yarn/npx installs are refused below
  25 GB free. Remove merged worktrees first.
- `tools/run_worktree_cleanup.ps1`, nightly: removes only worktrees under the
  workspace folder that are merged into `main`, clean, idle 24 h, not mid
  rebase or merge, and link-free, through each repo's
  `tools/remove_worktree.ps1` (this repo has one too now). `-SkipPattern`
  skips worktrees by folder name (none by default). Dry run unless `-Live`, and
  `-Live` is refused before 2026-12-17. Tests:
  `powershell -NoProfile -ExecutionPolicy Bypass -File tools\test_worktree_cleanup.ps1`.

What the nightly job deletes with a worktree, so keep anything you need
elsewhere:

- Ignored files: `.env*`, local caches, build output, `node_modules`. Only
  tracked changes and untracked files count as work.
- A worktree never committed to (HEAD still at `origin/main`) counts as
  merged and goes once it is idle 24 h.
- "Idle" is read from file times, so a session that only reads files looks
  idle. Keep a long read-only worktree locked (`git worktree lock`).

Remove your own worktree when its PR merges; don't leave it for the nightly job.
