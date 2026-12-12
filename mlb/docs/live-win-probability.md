# How MLB live win probability is computed

Issue: kailot-harris/front-office#433 (PAR-5), part of the parity epic #419.
Records: front-office `docs/adr/0002-mlb-uses-its-own-live-win-probability-model.md`
(our own model) and `docs/adr/0003-mlb-2026-held-out-of-the-model-fit.md` (2026 held out).

The number is the site's own. It does not use ESPN's, MLB's or Statcast's
win-expectancy figures; the play-by-play request asks only for plate-appearance
results, runners and the score.

## In one paragraph

We take every plate appearance from three past seasons and count, for each
situation (outs and which bases are occupied), how many runs the batting team
went on to score before the third out. From those counts we work out, inning by
inning, how often the home team wins from any inning, half, outs, runners and
score. That gives a table for an average home team against an average road
team. We then tilt it by the site's own pre-game prediction for the game: fully
at the first pitch, and less and less as the game runs out of outs.

## Steps

1. **Play-by-play.** MLB Stats API play-by-play for every regular-season game of
   2023, 2024 and 2025 (7,277 games; 12 games that ended before the 9th or tied
   are left out). The state before each plate appearance is the state after the
   previous one, or the start of the half-inning.
2. **Runs to the end of the half-inning.** For each of the 24 base-out states and
   each half (top: road team batting; bottom: home team batting), the share of
   times 0, 1, 2, ... 9 and 10 or more runs scored from there to the third out
   (530,652 plate appearances). Bottoms of the 9th and later are left out of this
   count, because a walk-off ends them early.
3. **Win expectancy table.** Working backwards from the end of the game with
   those shares, following the rules: the home team does not bat in the 9th or
   later when ahead; it wins the moment it leads in the bottom of the 9th or
   later; a tie after nine goes to extra innings. Extra innings start with a
   runner on second in the regular season and with the bases empty in the
   postseason, so there are two tables. Extra innings repeat, so their value is
   solved exactly rather than cut off after some number of innings.
4. **Pre-game tilt.** With WE the table value now, WE0 the table value at the
   first pitch, p the site's pre-game home win probability and f the share of
   the 54 regulation outs still to come:

   P(home wins) = Phi( Phi^-1(WE) + (Phi^-1(p) - Phi^-1(WE0)) * sqrt(f) )

   At the first pitch this is p exactly. It is the formula the NBA and NFL
   models use, Phi((lead + m f) / (sigma sqrt f)), with the score-and-time part
   replaced by the baseball table. Nothing in this step is fitted, so nothing
   was tuned on 2026.

## Seasons and the 2026 hold-out

2023-2025 are the seasons with today's rules (pitch clock, larger bases, limits
on defensive shifts, the extra-inning runner made permanent). 2026 is held out
of the fit (ADR 0003) so the 2026 game-flow backfill is a fair test. Before
opening day 2027 the model is refitted with 2026 in (front-office#436); the 2026
archives keep the version that made them (`model_version`).

## 2026 held-out check

Every plate appearance of the 2026 regular season (2,428 games, 184,277 plate
appearances), scored against who won. Lower is better for both scores.

| | Brier | Log loss |
| --- | --- | --- |
| Pre-game prediction alone | 0.2458 | 0.6847 |
| Table alone (average teams) | 0.1585 | 0.4715 |
| Table tilted by the pre-game prediction (what the site shows) | 0.1572 | 0.4684 |

Calibration of what the site shows, ten equal-width bins: average gap between
predicted and observed 0.0075 (largest single bin 0.0203). The pre-game
probabilities are this repo's forecast ledger (`kind: backtest`). Full detail,
by inning group and for the 40 postseason games: `docs/live_wp_holdout_2026.json`.

Known limits: the table treats each half-inning as independent of the teams
playing it, so a team that falls behind is, on average, a little weaker than
the table assumes; the pre-game tilt corrects part of this. Only 35 postseason
extra-inning plate appearances were available to check the postseason table.

## Files

- `mlb_live_wp_model.R`: fetch, fit, table, tilt and the hold-out check.
  `Rscript mlb_live_wp_model.R` (add `--no-fetch` to use the cached play-by-play).
- `web/public/data/live/live_wp_model.json`: the exported model the web reads
  (tables, run shares, encoding, a sample of R values for the JS check).
- `docs/live_wp_holdout_2026.json`: the hold-out check in full.
- front-office `shared-ui/live/wp/mlbLiveWp.js`: the same calculation in the
  browser, checked against the R values.
