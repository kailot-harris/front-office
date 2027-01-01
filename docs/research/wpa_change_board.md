# Win probability added on the Change board: does it list real changes? (NBA_analytics#676)

Skill: stat-study v1.3. Source commit of the results: `322c07de5c915bf3f6f8a6f7797720d9ecb8d57d`; the nights were computed at `6e8fcd3ab9c123a652735f3edcd83be5d0ce3fce` (2025-26) and `43f1c3ffc8e4b3ccbfaecff64ee6490270d8c1b9` (2026-27). Rules commit: `3f42af2fc1a6afab822adac79dbc3c71bd43fe2c`. Scripts: `tools/wpa_change_board_study.R` and `tools/wpa_change_board_results.R`.
Rules: `docs/research/wpa_change_board_rules.md` and `.json`, with Amendments 1 to 10. Amendments 1 to 8 came before any 2025-26 listing existed; Amendments 9 and 10 came after the results: they change the label of two 2026-27 views that never tested anyone and one descriptive figure (the swing per 36 minutes), and no rule or 2025-26 result.
Research only: nothing here changes the pipeline or the site.

## Answer

**Do not rank: win probability added should not be listed on the Change board. In 2025-26 all ten views fail the showing rule, and none is borderline.** No view meets both parts of the rule: at least 4 times the listings that chance gives, and enough listings for the number of nights. The plain figure over the last 9 games had the most real listings, 50, and chance alone gave 34, so the ratio is 1.5. The neutral figure had no view with more real listings than the deciding chance draw.

One view shows why the scaled floor matters. Plain, last 18, had 11 real listings against 2 by chance. It would pass with a flat minimum of 10 and fails the scaled minimum of 20.4. Those 11 listings are 2 players on neighboring nights, and the pass would rest on one lucky draw: against each of the other four (19, 14, 5, 52) the view fails.

These are figures for a season rebuilt with hindsight, not what a nightly board would have shown (Limits).

## Question

If the Change board tracked win probability added per 36 minutes, would it list players whose level really moved, or mostly chance?

- **Plain:** win probability added. **Neutral:** the same, with each play divided by how much the moment mattered (its importance: how far one play can usually move the win probability at that point, next to an average moment), and never by less than 0.1.
- **A listing** is one player in one view on one night. **A view** is a figure and a window of recent games.
- Windows of 5, 9 and 18 games are the board's own. Windows of 25 and 30 are exploratory.

## Data

| | 2025-26 (the study) | 2026-27 (in progress, sets nothing) |
|---|---|---|
| Games with win probability added | 1,227 of 1,230 | 490 of 490 |
| Player-games used | 26,483 | 10,766 |
| Players | 582 | 506 |
| Nights | 144, 2025-11-10 to 2026-04-12 | 47, 2026-11-09 to 2026-12-29 |
| Pregame margins | rebuilt from earlier games only | logged by the pipeline before each game |
| Average importance and seconds a play | whole season | season to 2026-12-29 |

**The two seasons do not use the same method**, so their figures are not a like-for-like comparison. The NBA Cup finals are left out. Minutes come from the box scores through `hp_clean_box()`.

## Method

The board's own test, unchanged: at least window + 10 games, 15 minutes a game in both stretches, a game in the last 14 days, a shuffle test, and a limit on false alarms: of the players listed in a view on a night, about 10% at most should be chance. It is run on every night from the first date by which 150 games had been played.

**Chance baseline.** Each player's level is held constant for the season. Games, dates and minutes keep their real order; only what is left of each game after taking out the player's level is shuffled, scaled for minutes. Draw 1 decides. Draws 2 to 5 are printed.

**Showing rule (owner).** Real listings at least 4 times the chance listings, and at least 10 x nights tested / 53. A flat 10 is printed too but cannot pass a view. With no chance listings the ratio counts as met.

**How the minimum was read.** The owner's answer was "about 27". The study applied it as a floor scaled to each view's own nights: 26.0, 24.5, 20.4, 18.1 and 16.0 listings for windows of 5, 9, 18, 25 and 30 games. The owner has been asked to confirm this reading. It changes no verdict: with a flat 27 every view fails too.

## Verification

- **Second derivation.** `tools/wpa_change_board_rederive.py` repeats the 40th tested night, 2025-12-28, in Python with its own joins, eligibility, rates, shuffle and false-alarm limit. The only shared function is the box-score loader, `hp_clean_box()`. Every view matches, players tested and players listed. Only the 5, 9 and 18 game views had anyone to test that night; the 25 and 30 game views were not exercised. The largest gap in a change is 5.6e-16; the largest gap in a p value is 3.7 standard errors, over all players and views of that night, a usual size for that many tests (the review simulated it).
- **Second derivation of the pregame margins.** `tools/wpa_pregame_margins_rederive.py` rebuilds all 1,230 margins with a plain loop in Python, as the rules asked. 0 differ; the largest gap is 5e-14 points. Letting same-day games in, as a planted error, changes 1,228 of them. Both sides use the same team-game rows (points and possessions from `qf_team_games()`) and the same frozen constants, so those two are not checked by this.
- **Recount.** `tools/wpa_change_board_rederive.py` recounts 980 figures of both seasons from the committed CSVs; 0 differ. This checks the counting, not the tests behind it.
- **Same answers as the board's code.** The study counts the shuffles faster. On three seeded real nights (2026-02-19, 2026-03-05, 2026-03-15), for the real order, the chance baseline and a shuffle, the unchanged `cb_test_view()` gives the same p value on 22,906 and the same listing on 22,906 of 22,906 tests (`tools/wpa_change_board_same_code.R`). The same comparison on a made-up season, in `tests/test_wpa_change_board.R`, catches a planted wrong game order.
- **Hand-check.** All 32 real first listings of 2025-26 were read against the raw box-score rows and the per-game figures: 0 of 32 wrong, 0 unclear. The reader was the agent that ran the study, not the owner and not an independent reader. No 2026-27 listing was hand-checked. It checks that each listing follows from the games, not that the player really changed.
- **Pregame margins** (run on 2026-12-30, before any listing). Look-ahead: changing all later results moved 0 earlier margins on 164 dates; a planted leak was caught on 164. Calibration over 1,230 games: slope 1.07 (1.01 to 1.13, 30 team blocks). Home result minus margin averages -1.0 points, a tilt the rules expected. One fifth is flagged: games with a margin near zero to slightly against the home team, -2.2 points (-3.2 to -1.3). The usual miss is 11.4 points, against 12.0 for the old hindsight margins, which differ from these by 3.7 points on average.
- **Independent review:** `docs/research/wpa_change_board_review.md`, by an agent that wrote none of the study. It found no wrong figure and two wrong sentences; both are corrected here, and its other points are fixed or listed under Limits and Not checked.
- **Fabrication guard:** the study did not run it before its first review. CI ran it on the pull request and it passed. It was then run by hand on this revision, with the result in the pull request.

## Data quality

- **Three games are missing** because their plays are wrong or incomplete: 401810087, 401810102 and 401810469. That drops 64 of 26,547 player-games with minutes. Nothing was filled in.
- 96 player-games have a figure but no minutes and are left out.
- In 2026-27, 1 of 10,767 player-games with minutes has no figure.
- Win probability change that could not be given to a player, points credited to a teammate and similar faults are listed in Amendments 2 and 3.

## Findings

### 2025-26, all views

| View | Nights tested | Players a night | Real listings (players; first listings) | Chance, draw 1 (players; first listings) | Draws 2 to 5 | Real / chance | At least 10? | Scaled floor (listings needed) | Scaled floor met? | Result |
|---|---|---|---|---|---|---|---|---|---|---|
| Plain, last 5 | 138 | 246 | 25 (6; 7) | 12 (4; 4) | 37, 14, 11, 14 | 2.1 | yes | 26.0 (27) | no | fail |
| Plain, last 9 | 130 | 240 | 50 (7; 8) | 34 (10; 10) | 24, 37, 15, 28 | 1.5 | yes | 24.5 (25) | yes | fail |
| Plain, last 18 | 108 | 225 | 11 (2; 2) | 2 (1; 1) | 19, 14, 5, 52 | 5.5 | yes | 20.4 (21) | no | fail |
| Plain, last 25 (exploratory) | 96 | 204 | 0 (0; 0) | 14 (4; 4) | 11, 4, 4, 37 | 0.0 | no | 18.1 (19) | no | fail |
| Plain, last 30 (exploratory) | 85 | 194 | 0 (0; 0) | 8 (4; 4) | 15, 7, 4, 23 | 0.0 | no | 16.0 (17) | no | fail |
| Neutral, last 5 | 138 | 246 | 35 (6; 6) | 35 (13; 13) | 43, 9, 20, 21 | 1.0 | yes | 26.0 (27) | yes | fail |
| Neutral, last 9 | 130 | 240 | 27 (5; 5) | 31 (11; 11) | 15, 14, 51, 12 | 0.9 | yes | 24.5 (25) | yes | fail |
| Neutral, last 18 | 108 | 225 | 2 (1; 1) | 26 (4; 4) | 0, 3, 44, 4 | 0.1 | no | 20.4 (21) | no | fail |
| Neutral, last 25 (exploratory) | 96 | 204 | 0 (0; 0) | 37 (4; 4) | 8, 2, 7, 7 | 0.0 | no | 18.1 (19) | no | fail |
| Neutral, last 30 (exploratory) | 85 | 194 | 4 (3; 3) | 28 (5; 5) | 15, 15, 2, 7 | 0.1 | no | 16.0 (17) | no | fail |

- **Chance alone varies a lot.** Across the five draws, plain last 18 runs from 2 to 52 listings. A listing usually repeats on the following nights, so one or two players can move a view a lot.
- **Few players are behind the counts.** The 50 listings of plain last 9 are 7 players, and 22 of the 35 listings of neutral last 5 are one player, Mark Williams. One game weighs heavily there (-0.32 plain, -2.18 neutral). Without it the p value on 2026-02-24, the one night checked, goes from 0.0001 to 0.019, and the player would not have been listed that night.
- **At 25 and 30 games almost nothing is listed:** 0, 0, 0 and 4 real listings.
- **No neutral view has more real listings than chance draw 1.** Neutral last 5 and last 9 do have more than three of their other four draws, and are still far short of 4 times. See the 0.1 floor under Limits.

95% intervals, from 2,000 resamples of players:

| View | Real, 95% interval | Chance draw 1, 95% interval | Chance draws 2 to 5 (no interval) | Players tested |
|---|---|---|---|---|
| Plain, last 5 | 25 (6 to 51) | 12 (1 to 27) | 37, 14, 11, 14 | 362 |
| Plain, last 9 | 50 (9 to 108) | 34 (11 to 63) | 24, 37, 15, 28 | 346 |
| Plain, last 18 | 11 (0 to 29) | 2 (0 to 6) | 19, 14, 5, 52 | 322 |
| Neutral, last 5 | 35 (4 to 86) | 35 (16 to 57) | 43, 9, 20, 21 | 362 |
| Neutral, last 9 | 27 (5 to 55) | 31 (13 to 53) | 15, 14, 51, 12 | 346 |
| Neutral, last 18 | 2 (0 to 6) | 26 (2 to 60) | 0, 3, 44, 4 | 322 |

**The chance interval covers draw 1 only.** It shows how draw 1 changes with the players sampled, not how much one draw differs from the next, which can be much more: plain last 18 has 0 to 6 for draw 1, and the other draws gave 19, 14, 5, 52. No interval was computed for the ratio of real to chance.

### Named checks, 2025-26

| View | Every 28 days: real / chance (nights) | Shuffle chance | Shuffle of 3-game runs | Unscaled chance | Fixed home margins: real / chance | From game 20: real / chance (floor) |
|---|---|---|---|---|---|---|
| Plain, last 5 | 1 / 0 (5) | 13.7 | 28 | 14 | 25 / 14 | 16 / 9 (17.7) |
| Plain, last 9 | 1 / 0 (5) | 10.3 | 17 | 23 | 50 / 29 | 8 / 8 (16.4) |
| Plain, last 18 | 0 / 0 (4) | 18.3 | 0 | 8 | 11 / 2 | 11 / 25 (13.0) |
| Plain, last 25 (exploratory) | 0 / 0 (4) | 15.3 | 0 | 15 | 0 / 14 | 15 / 25 (10.2) |
| Plain, last 30 (exploratory) | 0 / 0 (3) | 7.0 | 0 | 11 | 0 / 7 | 11 / 21 (8.5) |
| Neutral, last 5 | 2 / 2 (5) | 11.7 | 32 | 42 | 37 / 45 | 29 / 16 (17.7) |
| Neutral, last 9 | 2 / 1 (5) | 8.3 | 23 | 33 | 26 / 30 | 9 / 25 (16.4) |
| Neutral, last 18 | 0 / 2 (4) | 11.0 | 14 | 29 | 2 / 25 | 14 / 14 (13.0) |
| Neutral, last 25 (exploratory) | 0 / 1 (4) | 6.3 | 30 | 40 | 0 / 38 | 8 / 3 (10.2) |
| Neutral, last 30 (exploratory) | 0 / 1 (3) | 5.0 | 5 | 36 | 4 / 28 | 0 / 0 (8.5) |

No check can turn a fail into a pass. Neither the fixed home margins nor leaving out games before both teams had played 20 gives a passing view. The chance counts after a slash and the unscaled chance are one draw each. "Shuffle chance" is the mean of three plain shuffles.

### Did listings hold up?

For each first listing with at least 5 later games: was the player's level over the next 5 games still on the listed side of the earlier level? Windows of 5, 9 and 18 games together, 2025-26. The no-change column pools three plain shuffles, not the chance baseline of the main table. Every interval is optimistic (under 30 players).

| Figure | Real first listings that held | No-change first listings that held | Real, too few later games |
|---|---|---|---|
| Plain, all | 13 of 17 (76.5%; 46.1% to 95.2%; 11 players) | 21 of 26 (80.8%; 64.0% to 93.4%; 22 players) | 0 |
| Plain, up | 7 of 9 (77.8%; 42.9% to 100.0%; 6 players) | 10 of 12 (83.3%; 54.5% to 100.0%; 9 players) | 0 |
| Plain, down | 6 of 8 (75.0%; 33.3% to 100.0%; 6 players) | 11 of 14 (78.6%; 60.0% to 100.0%; 13 players) | 0 |
| Neutral, all | 8 of 10 (80.0%; 55.6% to 100.0%; 7 players) | 19 of 26 (73.1%; 52.2% to 89.3%; 20 players) | 2 |
| Neutral, up | 2 of 2 (100.0%; 100.0% to 100.0%; 2 players) | 7 of 10 (70.0%; 28.6% to 93.3%; 7 players) | 1 |
| Neutral, down | 6 of 8 (75.0%; 44.4% to 100.0%; 6 players) | 12 of 16 (75.0%; 53.3% to 93.8%; 13 players) | 1 |

By view:

| View | Real | No change |
|---|---|---|
| Plain, last 5 | 5 of 7 | 10 of 13 |
| Plain, last 9 | 6 of 8 | 3 of 5 |
| Plain, last 18 | 2 of 2 | 8 of 8 |
| Plain, last 25 (exploratory) | 0 of 0 | 5 of 6 |
| Plain, last 30 (exploratory) | 0 of 0 | 3 of 4 |
| Neutral, last 5 | 3 of 5 | 8 of 13 |
| Neutral, last 9 | 4 of 4 | 8 of 9 |
| Neutral, last 18 | 1 of 1 | 3 of 4 |
| Neutral, last 25 (exploratory) | 0 of 0 | 5 of 6 |
| Neutral, last 30 (exploratory) | 2 of 2 | 1 of 1 |

**This gives no sign that real listings hold up more often than no-change ones.** The two intervals overlap in every row. No interval was computed for the difference, so there is no verdict on it. Holding up about three times in four sounds good, but listings made by shuffling alone do the same. A listing after an unusually low earlier stretch often "holds" without any change.

### How much the figure moves from game to game

"Swing" is the usual game-to-game variation of a regular player. "Change needed" is the smallest change that would be listed on its own on an average night, for a player with the usual swing.

| Season | Figure | Regulars | Unit | Game-to-game swing | Players' averages differ by | Change needed, last 5 | last 9 | last 18 |
|---|---|---|---|---|---|---|---|---|
| 2025-26 | Plain | 349 | per 36 minutes | 0.185 | 0.058 | 0.31 | 0.25 | 0.20 |
| 2025-26 | Plain | 349 | per game | 0.123 | 0.042 | | | 0.13 |
| 2025-26 | Neutral | 349 | per 36 minutes | 0.165 | 0.059 | 0.28 | 0.22 | 0.18 |
| 2025-26 | Neutral | 349 | per game | 0.110 | 0.042 | | | 0.12 |
| 2026-27 | Plain | 266 | per 36 minutes | 0.181 | 0.064 | 0.32 | 0.27 | 0.22 |
| 2026-27 | Plain | 266 | per game | 0.123 | 0.048 | | | 0.15 |
| 2026-27 | Neutral | 266 | per 36 minutes | 0.143 | 0.074 | 0.26 | 0.21 | 0.17 |
| 2026-27 | Neutral | 266 | per game | 0.095 | 0.058 | | | 0.12 |

In 2025-26 a regular with the usual swing would need the plain figure to move by about 0.25 per 36 minutes over 9 games to be listed on its own. The averages of regular players differ by only 0.058. Steadier players need less: the smallest change listed in any plain view was 0.173. One game can also carry a listing: in 7 of the 32 first listings a single game makes up more than half of all the recent movement.

### 2026-27 so far (sets nothing)

| View | Nights tested | Players a night | Real listings (players; first listings) | Chance, draw 1 (players; first listings) | Draws 2 to 5 | Real / chance | At least 10? | Scaled floor (listings needed) | Scaled floor met? | Result |
|---|---|---|---|---|---|---|---|---|---|---|
| Plain, last 5 | 40 | 205 | 4 (1; 1) | 0 (0; 0) | 7, 11, 5, 0 | n/a | no | 7.5 (8) | no | fail |
| Plain, last 9 | 33 | 178 | 9 (4; 4) | 0 (0; 0) | 10, 13, 3, 8 | n/a | no | 6.2 (7) | yes | pass, checks disagree |
| Plain, last 18 | 13 | 90 | 1 (1; 1) | 0 (0; 0) | 3, 0, 0, 4 | n/a | no | 2.5 (3) | no | fail |
| Plain, last 25 (exploratory) | 1 | 3 | 0 (0; 0) | 0 (0; 0) | 0, 1, 0, 0 | n/a | no | 0.2 (1) | no | fail |
| Plain, last 30 (exploratory) | 0 | 0 | 0 (0; 0) | 0 (0; 0) | 0, 0, 0, 0 | n/a | no | 0.0 (0) | n/a | not tested |
| Neutral, last 5 | 40 | 205 | 8 (3; 3) | 4 (2; 2) | 6, 12, 3, 0 | 2.0 | no | 7.5 (8) | yes | fail |
| Neutral, last 9 | 33 | 178 | 4 (1; 1) | 1 (1; 1) | 7, 0, 2, 3 | 4.0 | no | 6.2 (7) | no | fail |
| Neutral, last 18 | 13 | 90 | 2 (1; 1) | 9 (1; 1) | 0, 2, 1, 2 | 0.2 | no | 2.5 (3) | no | fail |
| Neutral, last 25 (exploratory) | 1 | 3 | 0 (0; 0) | 0 (0; 0) | 0, 0, 0, 0 | n/a | no | 0.2 (1) | no | fail |
| Neutral, last 30 (exploratory) | 0 | 0 | 0 (0; 0) | 0 (0; 0) | 0, 0, 0, 0 | n/a | no | 0.0 (0) | n/a | not tested |

- **Plain, last 9** meets the rule with 9 real listings and 0 by chance in draw 1, but the 28-day check overturns it and the other draws gave 10, 13, 3, 8. It is "pass, checks disagree", borderline, and decides nothing.
- Borderline as well: neutral last 5, and both views at last 25, which had one night tested.
- **Not tested:** the views at last 30. No player has enough games yet.
- The first measurement of this season, before this study, gave different counts (`known_scores` in the rules file). It also counted the Cup final. The difference was not traced to a cause.

## What could be shown

Nothing from this study. No view passed, so win probability added stays off the Change board under the owner's rule. The published per-game and season figures are not judged here.

## Limits

- **Hindsight reconstruction.** The 2025-26 figures use that whole season's average importance and seconds a play, and possession constants derived from 2025-26 itself. A nightly board would have had only the averages to date. This study does not test that.
- **The 0.1 floor, beside the neutral results.** 133,700 of 595,787 plays (22.4%) had an importance below 0.1 and were divided by 0.1. They carry 7.5% of all neutral change and 0.6% of all plain change; the median game has 3.0% and the highest 72.1%. Which plays fall there depends on the season average, so neutral p values can move slightly. Early and late games got the same treatment. This count is reported and decides nothing.
- **The neutral figure can count one late shot as about ten wins.** Near the end of a game that looks decided, importance is close to zero, so a shot that swings the game is divided by 0.1. The largest game is 9.99 neutral against 1.00 plain. 170 of 26,579 player-games are beyond 1 in size in the neutral figure, and 10 in the plain one. That works against the figure's purpose. Another floor was not tested.
- **One season decides.** Nights next to each other share almost all their games, so 138 nights are far fewer than that many separate looks. On nights 28 days apart there are only 3 to 5.
- **The chance baseline is one draw by rule.** The other draws are printed, and none changes a 2025-26 result.
- **A fail means "not shown to beat chance", not "nobody changed".** Real changes smaller than the size in the table above would often be missed.
- **The results cannot be rebuilt from this repo alone.** Three inputs are only in the study's scratch folder:
  - the rebuilt 2025-26 game archives and win probability files. The archive scripts are committed (`tools/wpa_backfill_export.R`, `tools/wpa_backfill_archives.mjs`), but the cached plays they read are not, and neither is the script that started the win probability build;
  - the count of plays at the 0.1 floor (`floor.json`), whose script is not committed;
  - the pregame margins. Their script is committed (`tools/wpa_pregame_margins.R`), but the margins and the cached files they come from are not.

  The box-score and test exports read by the Python checks also come from an uncommitted script. The rules file gives sizes and md5s for the source files.
- **Defense is shared, not measured.** Part of each change on defense goes to the players named in the play. The rest, or all of it when no defender is named, is split equally among the five players on the floor, so the figure cannot tell who defended well.

## Not checked

- A nightly board with constants to date.
- The plays of every built game but one against the provider (Amendment 6).
- The study's listings against the unchanged board code beyond the three nights, and the second derivation beyond one night.
- No first listing of 2026-27 was hand-checked. The owner has not read the 2025-26 hand-check. No one judged whether a listed player really changed.
- Why the 2026-27 counts differ from the first measurement.
- The fixed home margins and "from game 20" runs have no committed listings, only totals.
- **No planted-change recovery run.** No made-up change was put into the season to see whether the test would find it, so how large a change this board would catch is not measured. The rules file said from the start that this would not be run.

## Reproduce

Run under the shared compute lock, from a clean checkout of the branch. `<S>` is the study's scratch folder.

1. `Rscript tools/wpa_change_board_study.R` for each group (usage in the file header)
2. `Rscript tools/wpa_change_board_results.R <S> docs/research`
3. `python tools/wpa_change_board_rederive.py --box=<S>/box_clean_2026.csv --wpa=<S>/backfill/season/wpa_games --skip=401809839 --dir=docs/research --tests=<S>/real_tests_2026.csv`
4. `Rscript tools/wpa_change_board_same_code.R <S>`, `python tools/wpa_change_board_extra.py <S>` and `python tools/wpa_pregame_margins_rederive.py <S>/margins`
5. `Rscript tools/wpa_change_board_render.R`, then the same with `--check` and `--selftest`

The rebuilt plays and margins are in the scratch folder and are not published.
