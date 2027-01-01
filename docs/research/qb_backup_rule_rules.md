# Live and backtested quarterback-backup rules on 2026 forecasts: rules fixed before any forecast is scored (NFL_analytics#490)

Skill: stat-study v1.3. Research only: nothing here changes the pipeline, the site or the ledger.
Script: `tools/qb_backup_rule_study.R` (functions in `R/qb_backup_rule.R`). Machine-readable copy:
`qb_backup_rule_rules.json`. The commit that adds this note is the point after which any change is a dated amendment.
Seed: 490.

## Question
On this season's games, did the forecasts made with the live quarterback-backup rule score differently from the
same forecasts under the rule that was backtested?

Unit: a game. Population: 2026 regular-season games with a logged pre-game forecast
(`log_source == "LOGGED_PREGAME"` and `refreshed_at < kickoff_time` in `cache/prediction_accuracy_log.rds`)
and a final score. Ties are left out of scoring, as in the logger, and counted. Backfilled rows
(`BACKTEST_PREWEEK`) are left out. The log keeps the last forecast before kickoff.

## The two rules, from the code at 9939f5bd
- **Live** (`get_live_qb_backup_flags()`, `team_ratings_engine.R`). Established starter: the player with the most
  `pos_abb == "QB"`, `pos_rank == 1` rows across every snapshot of last season's depth-chart file. Current starter:
  the same row in the newest snapshot (`dt`) of this season's file. Flag: the two differ. Not known (treated as no
  adjustment) when either file fails to load or a team has no row. The comparison is the same all season.
- **Backtest** (`compute_qb_backup_flags()`, `tools/qb_injury_features.R`). Primary starter as of week w: the most
  common weekly starter in the team's earlier weeks of the same season; all of last season only if there are no
  earlier weeks. Flag: this week's starter differs. Ties in the count go to the first id in `table()` order.
- **Use**: 1.6 x (away flag - home flag) points are added to the projected home margin (ridge and Elo halves alike);
  home win probability = pnorm(margin / margin_sigma).

## Forecast versions
From each log row, with its own `margin_sigma`:
- **as made**: `home_win_prob` as logged.
- **removed**: pnorm((projected_margin - step_qb_adjustment) / margin_sigma).
- **backtest rule**: the same, plus 1.6 x (away flag - home flag) under the backtest rule.

## Weekly starters without a download
`get_qb_starter_table()` reads columns that the 2025 and 2026 depth-chart files no longer have, and the 2026 file is
not on disk. It is not downloaded: its source and size are reported instead. Stand-in, uniform for all games: the
starting quarterback listed in the schedules cache (`home_qb_id`, `away_qb_id`), for earlier weeks and for the game
itself. Earlier weeks' starters were known before the game. The game's own starter became certain only at kickoff,
so the backtest-rule version is labelled **upper bound**.
Check `pregame_starter`: the game's own starter comes instead from the last `live_qb_rosters.json` published before
kickoff (git history, from 2026-12-04; the newest depth-chart snapshot's first quarterback), where one exists.
How closely the stand-in follows a depth-chart version is measured on 2025, where the file is on disk.

## Comparisons
- **Primary**: mean Brier, as made minus backtest rule. Negative favours the live rule.
- **Secondary**: Brier, as made minus removed, and backtest rule minus removed; log loss for the same three pairs;
  Brier and log loss of games with a team that was flagged in every one of its logged games after an offseason
  quarterback change against all other games (descriptive).
- **Also shown, descriptive**: calibration (mean forecast against home win share, and by fifths of the scale); in games with a
  net adjustment, the wins of the side it lowered against what each version expected.
- "Offseason quarterback change": the live rule's established 2025 starter did not start the team's first game of 2026.

## Intervals, checks, smallest difference
95% percentile intervals, 2,000 resamples, two block choices: NFL week; and team (the 32 teams resampled, each game
weighted by the product of its two teams' draws, which keeps all of a team's games together).
Checks: `all`; `pregame_starter`; `each_week_out` (each week dropped in turn; all must agree).
Smallest difference that matters: 0.0002 Brier, as in NFL_analytics#484: about half the gain of the 2026-11-30
sigma change. The adjustment itself was worth about 0.0002 Brier in its 2003-2025 derivation.

## What each result will be called
- **The rules differ in accuracy** ("better" or "worse"): the primary interval excludes zero on the same side for both block choices
  in every check. With the near end inside 0.0002: "better, by less than the difference that matters".
- **Cannot be told apart**: the interval contains or touches zero in every check. In some but not all:
  "cannot be told apart (checks disagree)".
- **Too few games**: said in addition when the detectable size (half-width of the widest interval) is above 0.0002.
  The number of games that would be needed is then estimated from the per-game differences.
- Under 30 blocks every interval is labelled "optimistic"; the week blocks will number about 7.

## Seen before this commit
- No outcome or score of any game in the population. Structure only: 77 of 123 logged pre-game rows have a score
  (weeks 10 to 16). Published margins and probabilities of unplayed week 16 to 18 games.
- Published week 1 forecasts and results for three games (NE at SEA, SF at LA, CHI at CAR); outside the population.
- From `config.R`: Brier 0.245644 without and 0.245437 with the adjustment, 2003-2025, the backtest rule.
- From `live_qb_rosters.json`: log loss 0.4950 and 0.4958 of a different, in-game model, 30 games of 2026.

## Not applicable
Nothing is tuned or fitted, so there is no holdout stage and no look-ahead tuning gate. A test checks that the backtest-rule
flags for a week do not change when later weeks' starters change. Rehearsal: synthetic games only.

## Amendment 1 (2026-12-26, 00:46): before any score
The first run of the study script stopped before writing or printing any score: a list held two entries named `week`
(the dropped week and the week-block interval). The dropped week is now named `dropped`. No rule changed.

## Amendment 2 (2026-12-26, 00:50): after the first full run
All results of commit-stage one had been printed (primary difference +0.001249 Brier, "cannot be told apart"). Added, all labelled exploratory:
overlap of the two rules' flags by team side; the 2025 flag counts restricted to the same weeks as this season's logged games; and a comparison of
ledger probabilities with the logged ones. No earlier figure, population, comparison or interval was changed; the resamples are drawn before the added code.

## Amendment 3 (2026-12-26): after all results had been seen
The second derivation compared the schedules cache's listed starters with play-by-play and snap counts. In some team-games
the listed quarterback did not play (for example Seattle, weeks 3 to 6: Drew Lock is listed, Sam Darnold took every snap). The stand-in fixed
above is therefore wrong for a few rows. The primary comparison keeps it, as registered. Added, labelled exploratory: the same comparison with the
first quarterback to drop back in each game's play-by-play (rosters cache for the position), falling back to the listed
starter. This version had already been scored in the second derivation: Brier 0.20781 for the backtest rule, against 0.207523 as made
and 0.206274 with listed starters, so the sign of the primary difference depends on the stand-in.

## Amendment 4 (2026-12-26): after all results had been seen
The second derivation, once extended to per-team counts, found that the backtest rule's flag count per team left out the
tied game (2026_15_BAL_PIT) while the live count included it. The per-team count now covers all final games. It changes only two
cells of `qb_backup_rule_teams.csv`: BAL 4 to 5 and PIT 3 to 4. No score, interval or verdict uses that column.

## Amendment 5 (2026-12-26, 01:04): after all results and the independent review had been seen
- **Correction to "Seen before this commit".** The sigma comment in `config.R`, read before the rules were written, gives scores of
  all 177 completed 2026 games before 2026-11-30: Brier 0.21911 and 0.21858, log loss 0.62640 and 0.62393. 29 of those games are
  scored here. The statement that no score of any game in the population had been seen was therefore wrong. The figures are totals
  under two sigma settings and say nothing about the two quarterback rules.
- **Games with a different forecast.** The count included floating-point noise. Now a difference above 1e-9 counts: 16 becomes 15
  (primary); 17 becomes 15 (its log loss); 18 and 19 become 17 (play-by-play version). No score or interval changes.
- **Verdict label.** The play-by-play version has the opposite sign, so the primary is now labelled "cannot be told apart (versions
  disagree)" instead of "cannot be told apart".
- **Group comparison.** Its verdict now also needs each week left out in turn, as pre-set; before, only the two block choices were read.
  This changed it from "cannot be told apart" to "cannot be told apart (checks disagree)".
- Added, exploratory: the primary difference with ties for most common starter broken the other way.
- Times of earlier amendments: the commits are the record (Amendment 2 was stamped a few minutes late; 3 and 4 had no time).

## Amendment 6 (2026-12-26, 09:12): after all earlier results had been seen, before the 2026 depth charts were read
The owner approved downloading the 2026 depth-chart file. It has been saved, not opened: 14,116,750 bytes (14,081,380 when approved;
the file is refreshed daily), hash in the JSON. Added, all labelled exploratory: the backtested rule on real charts.
- **Main version**: the game's own starter is the first quarterback in the last chart dated before the logged forecast was made, as the
  pipeline would have read it; earlier weeks' starters come from the last chart before each kickoff. Nothing in it is known only later.
- **Second version**: the game's own starter from the last chart before kickoff.
- The live flags are rebuilt from the same charts and compared with the logged ones.
- No earlier figure, population, comparison, verdict or interval changes: the resamples are drawn before the added code.
