# MLB forecast ledger (`web/public/data/forecast_ledger.json`)

Issue: MLB-Analytics#217 (brief SB-5). Contract: front-office#297 (epic) and
front-office#298 (SB-1, the schema owner: aggregator `docs/forecast-ledger.md`,
`schemas/forecast_ledger.schema.json`, checked by `scripts/forecast_ledger_check.mjs`
as predeploy gate 5). The ledger records the site's pre-game home-win forecast
for each game, two baselines and the result, for the Four-Model Scoreboard.

Builder: `tools/build_forecast_ledger.R`. Tests: `tests/testthat/test-forecast-ledger.R`
(R) and `web/tests/contracts/forecast_ledger.contract.test.ts` (vitest).

## Shape (contract v1)

```json
{ "schema_version": 1, "sport": "mlb", "season": "2026", "generated_at": "2026-12-08T15:39:14Z",
  "rows": [
    {"game_id":"823244","game_date":"2026-03-25","game_start":"2026-03-26T00:05:00Z","home_team":"SF",
     "away_team":"NYY","kind":"backtest","forecast_generated_at":"2026-12-08T15:39:14Z",
     "home_win_probability":0.5324,"baseline_coin_flip":0.5,"baseline_home_record":0.5428,"home_won":false}
  ] }
```

| Field | MLB source |
|---|---|
| `game_id` | MLB Stats API `gamePk`, as a string. The app's game id; each game of a doubleheader has its own. |
| `game_date` | `game_date` from the published matchup files (the league's calendar date). |
| `game_start` | First pitch, UTC: `game_date` (an ISO UTC time) in the cached schedule `cache/ingest/mlb_schedule_<season>.rds`. |
| `home_team`, `away_team` | Team abbreviation from the matchup files (`NYY`, `SF`, `AZ`). |
| `forecast_generated_at` | `genuine`: `generated_at` of `matchups_index.json`, the time the matchup files were written. `backtest`: the backfill run time. |
| `home_win_probability` | `home_win_prob` from the matchup files, 4 dp, clamped to [0.001, 0.999]. |
| `baseline_coin_flip` | Always 0.5. |
| `baseline_home_record` | See below. |
| `home_won` | `null` until the matchup files mark the game completed, then `home_score > away_score`. |

The file is written one row per line, so a git diff shows exactly which rows
were added or had a result filled in.

## Where the inputs come from

- `web/public/data/matchups/week-NN.json`, `matchups_index.json`: written by
  `tools/export_web_data.R` (`build_matchup_slates()` / `write_matchup_slate_files()` /
  `export_matchup_slates()`), Stage 14 of `run_full_pipeline.R`. Completed regular-season
  games carry the walk-forward Elo probability (`projection_source: "walk_forward"`,
  the rating before that game); unplayed and postseason games carry the current Elo
  forecast (`"current_elo"`).
- `projections_diagnostics.json` is also written by `tools/export_web_data.R`
  (`export_projections_diagnostics()`). The ledger does not read it.
- The schedule cache is read only for first-pitch times. Nothing in `cache/` is written.

## Rows

- **genuine**: written by the normal update run (pipeline Stage 14e and off-season
  Step 2b) from the matchup files the exporter has just written. A game is logged
  only if it has not started or finished, both teams are known, the forecast stamp is
  strictly before first pitch, the run itself is before first pitch, and first pitch
  is within `LEDGER_GENUINE_HORIZON_HOURS` (36) of the stamp. Without the horizon,
  the season's first run would log every game from opening-day ratings and
  "keep the first forecast" would pin them all there.
- **backtest**: written only by `--backfill-season`. Completed games of that
  season: regular season with the walk-forward probability, postseason with the
  `current_elo` forecast. The Elo engine stops updating at the end of the regular
  season (`cache/ratings/mlb_team_ratings.rds` equals the last regular-season Elo),
  so the postseason forecasts use no postseason result. Stamped with the backfill
  run time, which is after every first pitch, so none can pass as genuine.

## Append-only rules

1. A row is keyed by `(game_id, kind)`. A key that exists is never re-added, so a
   rerun before the game keeps the first forecast.
2. Only `home_won` may change, from `null` to `true`/`false`, once.
3. Postponed game: while `home_won` is `null`, `game_start`/`game_date` follow the
   schedule if `forecast_generated_at` is still before the new start; otherwise the
   row is left unchanged and the run logs a `[WARN] forecast ledger: game ... row left
   as is` line (flag it in the PR).
4. `fl_assert_append_only()` and `validate_forecast_ledger()` stop the run before
   anything is written if a rule is broken.
5. One season per file (SB-1 rule 5). When the published matchups move to a new
   season, the run first copies the finished season to
   `data/forecast_ledger_archive/forecast_ledger_<season>.json` (commit it), then
   starts the published file over. The season may never go backwards.

The file is in `WEB_DATA_FILES` and `WEB_DATA_FILES_OFFSEASON` (always live, restamped
every run, so publish gates A and F see it as fresh) and is excluded from
`WEB_DATA_SEASON_FILES` through `WEB_DATA_CROSS_SEASON_FILES`, so `tools/freeze_season.R`
never hash-pins it.

## `baseline_home_record`

Owner proposal (front-office#297, SB-1 section "baseline_home_record"), same in all sports:

1. Each team's record this season before the game, plus 5 wins and 5 losses:
   `(W + 5) / (W + L + 10)`.
2. log5 of the two: `pH(1 - pA) / (pH(1 - pA) + pA(1 - pH))`.
3. Shift in log-odds by `logit(previous regular season's league home win share)`.

MLB details:

- "Before the game": a result counts only if its first pitch is at least
  `LEDGER_RESULT_BUFFER_HOURS` (4) before the cutoff. The data has no end times, so
  this is how "final before" is approximated. The cutoff is `min(forecast_generated_at,
  game_start)` for genuine rows and `game_start` for backtest rows.
- Postseason games count the regular-season record plus the postseason games so far.
- League home win shares are pinned in `config.R` `MLB_LEAGUE_HOME_WIN_RATE`
  (MLB Stats API, regular-season games with a winner): 2024 1267/2429, 2025 1319/2430,
  2026 1284/2429. Before the first 2027 genuine row, check 2026 with
  `Rscript --vanilla tools/build_forecast_ledger.R --derive-home-rate 2026`. A missing
  season stops the run with that instruction.

## Regenerating the backfill (for SB-8, MLB-Analytics#218)

The committed backfill was produced from `main` at d8b88f4 (the frozen, season_final
2026 matchup files) and the schedule cache `cache/ingest/mlb_schedule_2026.rds`
(read from the primary checkout). Rerunning the command below with the same inputs was
checked to reproduce the committed file byte for byte:

```sh
# from the repo root (or a worktree; point --schedule at the primary checkout's cache, read-only)
Rscript --vanilla tools/build_forecast_ledger.R --backfill-season 2026 \
  --ledger none.json \
  --schedule "<primary>/cache/ingest/mlb_schedule_2026.rds" \
  --now 2026-12-08T15:39:14Z
```

- `--ledger none.json` (a path that does not exist) starts from an empty ledger; drop
  it to add backtest rows to the existing file instead (existing rows are kept).
- `--now` is the run time, which stamps `generated_at` and every backtest
  `forecast_generated_at`. Passing the stamp above reproduces the committed file byte
  for byte. Leave it out for a fresh run, and never pass a future time.
- `--dry-run [--out f.json]` writes to a temp file instead of the published one.
- `--report` prints Brier, log loss and accuracy per kind for the model and both baselines.
- Then refresh the manifest (`Rscript --vanilla tools/write_data_manifest.R`) and check
  the file against SB-1: `node <aggregator>/scripts/forecast_ledger_check.mjs --file
  web/public/data/forecast_ledger.json`.

A model upgrade (SB-8) that wants its own backtest numbers should not rewrite these
rows (append-only). Grade the new model in its own output, or agree a schema change
with SB-1 first.

### Skill of the 2026 backfill (2,469 completed games: 2,429 regular season, 40 postseason)

| Forecast | Brier | Log loss | Accuracy |
|---|---|---|---|
| Model (walk-forward Elo) | 0.2450 | 0.6831 | 0.5678 |
| Coin flip (0.5) | 0.2500 | 0.6931 | 0.4714 |
| Home + record baseline | 0.2495 | 0.6928 | 0.5520 |

(Accuracy for the coin flip counts 0.5 as an away pick.)

## Open questions (for SB-1 / the owner)

- The 36 h genuine horizon and the 4 h "final" buffer are MLB choices; SB-1 does
  not specify them.
- Backtest rows are stamped with the backfill run time (as in the NBA ledger), not
  with the time the walk-forward rating existed.
- Genuine rows depend on the matchup files being regenerated before each day's
  games; the off-season run has no upcoming games and only restamps the file.
