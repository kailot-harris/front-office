# WNBA in-game win probability: calibration refit check

Follow-up to front-office#401 (WNBA_analytics#351). The tables come from
`tools/live_wp_refit_check.R` and are in [live_wp_refit_check.tables.md](live_wp_refit_check.tables.md).

## Question

On held-out games the live model is off by 4.1 points on average, and it is overconfident in the outer
deciles. #351 proposed two fixes, fitted on 2019-2023 and scored on 2024-2025:
- shrink the pre-game margin (x0.65);
- apply a temperature to z (x0.85).

Its caveat was that the back-test rates teams by rolling margin, which is noisier than the site's
ratings, so the fix should be refit against the site's own pre-game numbers before it ships.

## What the refit found

1. **The site has almost no logged pre-game numbers to refit on.**
   - Of the 353 finished 2026 games, only 44 have a pre-game projection logged before tip-off
     (`projection_basis` `logged_model` or `logged_model_prob_only`).
   - The other 309 are a season-long rating difference from the standings cache. That is not a
     number the site had before each game (see `build_matchups_dataset.R`).
   - 44 games is too few to fit a factor: in-game gaps on them are 9 and 13 points, mostly noise.
   - So the refit the caveat asked for cannot be done yet.
2. **Raising the live sigma does nothing out of season.** This is the one fix that keeps the tip-off
   value equal to the published pre-game probability, because the shared `pregameMargin()` rule
   rescales the margin with sigma.
   - Leave-one-season-out over 2019-2025, the pooled Brier score is 0.1466 against 0.1465 as shipped.
   - The fitted sigma moves between 15.2 and 16.3 depending on which season is left out.
3. **Margin shrink and temperature help a little on the back-test's ratings (better in four or five of seven seasons).**
   - Pooled leave-one-season-out Brier is 0.1452 with margin shrink and 0.1457 with temperature,
     against 0.1465 as shipped.
   - The fitted shrink is stable at 0.60-0.70.
   - Both move the tip-off value away from the published pre-game probability. For example, 80%
     before the game would show 71% at tip-off with the x0.65 shrink.
   - Both are fitted to rolling-margin ratings, not the site's model.
   - On the 2026 games, using the site's numbers, the best shrink was 0.55 on the first half of the
     season and 0.95 on the second.

## Decision

**No change to the live model.**
- The fix that keeps tip-off consistent shows no gain.
- The fixes that do show a gain need two things first:
  - an owner decision to let the live figure start below the published pre-game probability;
  - pre-game numbers that the site actually logged, to fit on.

## What would make a real refit possible

- **Log the pre-game projection for every 2027 game before tip-off.** In 2026, only 44 of 353 games
  were logged. After about half a season, rerun this check with those games as the test set.
- **Calibrate the pre-game model itself.** The overconfidence starts there: on the back-test, the
  in-game shrink that works is a shrink of the pre-game margin. Fixing it in the pre-game model keeps
  the live figure and the pre-game page in step.
