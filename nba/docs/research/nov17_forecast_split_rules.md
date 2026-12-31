# What changed around 17 November 2026 in the NBA forecasts: rules

Written 2026-12-26, before any score below marked "to compute" was computed. A small diagnostic
check, not a ranking or a new model. Wording, blocks and verdict phrases follow Skill: stat-study
v1.3; its rendered write-up, handcheck and STUDIES.md steps are not planned, and an independent
review has not been arranged. Seed 515 (nearest existing issue; this check has no issue).

**The split has already been seen.** 17 November was noticed after looking at results. Nothing here
can confirm it on fresh data; the check only asks which explanations survive.

## Question
Logged forecasts scored much worse from 17 November. Was it (1) forecasts not truly made before the
game, (2) a code or input change, (3) ageing ratings, or (4) possibly chance?

## Population
Season 2026-27 rows of the prediction log, `LOGGED_PREGAME`, graded, 20 Oct to 23 Dec 2026 (448).
"Late" means logged at or after 2026-11-17 09:00 local (238); "early" is the rest (210).

## Scores already known (known_scores)
- Log-loss / Brier / calibration slope: all 448 0.6589 / 0.2326 / 0.68; late 0.7141 / 0.2550 / 0.45;
  early 0.5963 / 0.2072 / 1.00. Slope difference p = 0.012 (game level).
- Log-loss by period: Oct 0.598, 1-16 Nov 0.575, 17-30 Nov 0.731, Dec 0.708.
- Issue 515 replay (mid-December code held fixed, 364 games, 20 Oct to 12 Dec): A 0.650 and B 0.654
  log-loss; Brier by team games played 1-5 / 6-15 / 16+: A 0.199 / 0.219 / 0.262, B 0.204 / 0.221 / 0.262.
  So the direction of part 2 is partly known already.
- Shot-rating study: 0.7141 against 0.7135 on the late games.

## Code history (read from git before these rules; no scores)
- 17-25 Oct batches: old slate code, one rating source less half the shooting-luck figure, home
  advantage 2.4, fixed sigma 11.8.
- 27 Oct on: `tools/project_week_predictions.R`, four-source blend, 2.40, per-game sigma.
- 15 Nov (15decf54), first used 17 Nov: same blend, constant and sigma; adds the travel/rest term
  (`comp_schedule`) and logging columns. The only number-changing piece found in that script.
- 17-24 Nov: team-code fixes to the travel term; current-season results and shots refreshed (0ba0dd88);
  synthetic generators removed (52bd8edf).

## Part 1: timing
- Each stamp against the scheduled start. Not before the start = removed and counted.
- Two witnesses: (a) dated log backups: first backup holding the game, and whether its probability
  later changed; (b) the published `matchups_slates.json` in git: first commit showing the logged
  probability (to 3 decimals) as a logged forecast, against the start. Report games no witness covers.

## Part 2: code and inputs
Same games, logged forecast W against fixed-code replay B (rosters as of each date; A is the check).
- **Primary:** D = [LL(W) - LL(B)] late minus [LL(W) - LL(B)] early. Positive = the live version got
  worse relative to fixed code. Smallest difference 0.002 log-loss.
- **Drop on the same games:** late minus early log-loss for W and for B.
- Travel term: late forecasts with `comp_schedule` removed, against as logged.
- Largest and mean |W - B| in each logging batch.
- Code/input change "explains the split" only if D's interval is above zero in every check AND D is at
  least half of W's drop on those games. It is "not the main explanation" if B's drop is at least half
  of W's drop.

## Part 3: age (code held fixed, replay B; A as check)
- Trend in log-loss per 30 days across all replayed games.
- Does this season's own results add information the forecast lacks? Logistic model of home win on
  logit(B) and the difference in season-to-date average margin (games on earlier dates only, shrunk by
  games/(games + 10)), fitted separately early and late. Ageing predicts a positive added term, larger late.
- "Worse with age" needs the trend above zero in every check. Age and calendar time cannot be
  separated within one season, and the write-up must say so.

## Part 4: chance
The same drop in calibration slope, but scanning every split date with at least 60 games a side, against
2,000 shuffles of whole dates. Report the share of shuffles with a largest change at least as big.

## Blocks and checks
95% block bootstrap, 2,000 resamples: dates, and weeks (Tuesday to Monday; under 30, "optimistic").
Team clustering: leave each team out in turn, report the range. Checks: replay A in place of B;
without the 17-25 Oct batches; without the week of 23 Nov.

## What each result leads to
- Not before tip-off: drop those rows, recompute, treat overconfidence as present all along.
- Code change explains it: propose a repair, shelve the rebuild.
- Worse with age: rebuild, updating player ratings as the leading fix.
- None: treat as possibly chance; rebuild as planned.

Nothing is fetched, pushed or changed in production.

## Amendment 1 (2026-12-26, 18:46; first written as 18:48 by mistake)
Seen by now: part 1 only (times and probabilities matched, no scores). All 448 stamps are before the
start; 33 early games have no second witness from before the start. Added check for part 2: "without
the 33 unwitnessed games". For part 2 "late" is by logging time; for parts 3 and 4, which have no
logging batch, late means game date from 17 November.
