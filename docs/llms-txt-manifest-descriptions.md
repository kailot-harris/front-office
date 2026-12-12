# llms.txt: data descriptions come from the sport manifests

`tools/build_llms_txt.mjs` (v2) no longer keeps a hand-written list of data
file descriptions. Each data line in `llms.txt` reads the `description` field
of that file's entry in `<sport>/web/public/data/data_manifest.json`. Pages
are described from each built page's own `<title>` and
`<meta name="description">`, so new pages and sub-pages need no change here.

Until the sport repos emit `description`, data lines show only their dates,
and the deploy log shows one `::warning title=llms.txt::` per file with no
description. Warnings never block a deploy.

`coverage_note` is not used as a fallback. It explains the manifest's own date
checks ("extractor found no game date"), not what the file is.

## Rule for every sport repo

- Every manifest entry gets a `description`: one plain sentence saying what
  the file is for (and which page reads it), not what it holds this week.
- Keep it next to where the dataset is registered, so adding a dataset and
  describing it happen in the same change.
- The aggregator's betting-term check runs on the output. Keep descriptions
  inside the #250 policy.
- `description` is a new optional field. Readers that ignore unknown fields
  are unaffected. Check each repo's manifest contract test before landing.

These changes go in the sport repos, not in the `mlb/`, `nba/`, `nfl/` or
`wnba/` subtrees here (those are synced copies).

## kailot-harris/NBA_analytics — `tools/write_data_manifest.R`

1. Add `description = "..."` to each `DM_SPEC` row, for example:

   ```r
   "cba_cap_sheet.json" = list(builder = "build_cba_cap_dataset.R", max_lag_days = 2L,
     description = "Team payroll and salary cap sheet (Payroll & Cap page).",
     coverage_note = "Cap/payroll snapshot; content carries no game date."),
   ```

2. Add one to `DM_SUBDIR_SPEC$rotations`:
   `description = "Per-team rotation files (Rotations pages); start from index.json."`
   The aggregator collapses the 122 `rotations/*` entries into one line and
   uses the first description it finds.

3. In `.dm_entry()`, emit it in the entry list beside `coverage_note`:
   `description = spec$description %||% NULL,`

## kailot-harris/MLB-Analytics — `tools/write_data_manifest.R`

MLB lists files from the data folder and has no per-file spec, so add a named
vector next to `DM_NOT_GAME_DATED`:

```r
DM_DESCRIPTIONS <- c(
  "player_leaders.json" = "Player leaderboards.",
  ...
)
```

and in the entry list (beside `coverage_note = note`, around line 270):

```r
description = if (f %in% names(DM_DESCRIPTIONS)) unname(DM_DESCRIPTIONS[[f]]) else NULL,
```

## NFL repo — `tools/write_data_manifest.R`

Add `description = "..."` to each `DATA_MANIFEST_SPECS` row and, after
`entry <- list(builder = spec$builder, ...)` (around line 258):

```r
if (!is.null(spec$description)) entry$description <- spec$description
```

## WNBA repo — `tools/write_data_manifest.R`

Same shape as MLB: a `DM_DESCRIPTIONS` named vector next to
`DM_UNDATED_NOTES`, and in the entry list (around line 240):

```r
description = .dm_or(unname(DM_DESCRIPTIONS[f]), NULL),
```

(`.dm_or` returns the fallback for `NA`/`NULL`; check that it treats a missing
name, which gives `NA`, the same way.)

## Starting text (from the v1 hand-written list)

Use only where the file exists in that sport.

| File | Description |
|---|---|
| landing_digest.json | Summary feed behind the landing page for this league. |
| player_leaders.json | Player leaderboards. |
| leader_methodology.json | How the player leaderboards are calculated. |
| projections_season_teams.json | Team season projections from the season simulation. |
| projections_season_players.json | Player season projections. |
| projections_diagnostics.json / model_diagnostics.json | Forecast accuracy grading (Diagnostics page). |
| projections_models_metadata.json | Descriptions and settings of the forecast models. |
| variant_comparison.json | Side-by-side results of alternative model variants (Model Variants page). |
| player_dna_profiles.json | Player skill percentiles and most similar players (Play Style & Similar Players page). |
| clutch_leverage_metrics.json | High-pressure performance metrics (True Clutch Index page). |
| cba_cap_sheet.json | Team payroll and salary cap sheet (Payroll & Cap page). |
| cbt_payroll_sheet.json | Team payroll and luxury-tax sheet (Payroll & Cap page). |
| salary_cap_profiles.json | Team salary cap profiles (Payroll & Cap page). |
| coaching_metrics.json / coaching_profiles.json | Coaching staff records and profiles (Coaching Staffs page). |
| defensive_metrics.json | Defensive ratings and versatility (Defense page). |
| momentum_board.json | Momentum Board data. |
| momentum_methodology.json | How the Momentum Board is calculated. |
| playoff_series_matchups.json | Playoff series matchups (Playoff Simulator page). |
| matchups_slates.json | Game matchups with win probabilities (Matchups page). |
| matchups_current_week.json | This week's game matchups with win probabilities (Matchups page). |
| matchups_index.json | Index of game matchup files (Matchups page). |
| offseason_transactions.json | Offseason transactions (Offseason Moves page). |
| offseason_teams.json | Offseason roster state by team (Offseason Moves page). |
| offseason_draft.json | Draft data (Offseason Moves page). |
| offseason_monitor.json | Weekly offseason report (Offseason Moves page). |
| team_epa_profiles.json | Team expected points added (EPA) profiles (Team Ratings & EPA page). |
| standings_projections.json | Projected standings from the season simulation. |
| playoff_picture.json | Current playoff picture. |
| visual_media_index.json | Index of charts and animations (Visual Gallery page). |

Files not in this table (about 60 of the 90 warned today) need a sentence from
whoever owns the builder. The deploy warnings list them.
