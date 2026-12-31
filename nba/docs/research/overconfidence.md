# Were past seasons' forecasts overconfident too?

Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#637. Seed 637, 2,000 resamples. Scored once at commit `02a59b31`. Research only; not pushed.

**Answer.** Yes. Today's method, rebuilt for past seasons, gave win chances that were too extreme: calibration slope **0.54** (0.49 to 0.59; 143 week blocks; 0.40 to 0.68; 180 team-season blocks), where 1 is right. Verdict: "below" 1. Gate: **go on**.

**This is not the size of the live forecast's fault.** The rebuild takes rosters from earlier games and has no injury news. The reviewer found that with the players who actually appeared, the slope is higher but still below 1 (see `overconfidence_review.md`).

## Does it get worse during a season?
- Slope, change per 30 days: 0.007 (-0.020 to 0.037; 143 week blocks; -0.047 to 0.065; 180 team-season blocks): cannot be told apart.
- Excess log-loss, change per 30 days: -0.0014 (-0.0077 to 0.0047; 143 week blocks; -0.0135 to 0.0105; 180 team-season blocks): cannot be told apart.
- That is not proof of no change. Changes larger than the ones that matter could be missed, and a sudden step was not tested.

## By season
| Part | Games | Home wins | Slope (by week; blocks) | By team-season; blocks | Log-loss | Brier |
|---|---|---|---|---|---|---|
| 2018-19 | 1,230 | 729 | 0.62 (0.51 to 0.73; 26) | 0.37 to 0.94; 30 | 0.648 | 0.227 |
| 2019-20 | 971 | 535 | 0.57 (0.46 to 0.70; 21) | 0.11 to 1.05; 30 | 0.671 | 0.236 |
| 2020-21 | 1,080 | 587 | 0.41 (0.31 to 0.52; 21) | 0.05 to 0.75; 30 | 0.704 | 0.252 |
| 2021-22 | 1,230 | 669 | 0.43 (0.32 to 0.55; 25) | 0.16 to 0.73; 30 | 0.702 | 0.250 |
| 2022-23 | 1,230 | 714 | 0.57 (0.47 to 0.68; 25) | 0.32 to 0.86; 30 | 0.661 | 0.231 |
| 2023-24 | 1,230 | 668 | 0.66 (0.53 to 0.80; 25) | 0.21 to 1.09; 30 | 0.664 | 0.235 |

Some seasons taken alone include 1 by team-season, so a single season is not proof.

## Parts of the season, and weekly forecasts
| Part | Games | Home wins | Slope (by week; blocks) | By team-season; blocks | Log-loss | Brier |
|---|---|---|---|---|---|---|
| all, daily | 6,971 | 3,902 | 0.54 (0.49 to 0.59; 143) | 0.40 to 0.68; 180 | 0.675 | 0.238 |
| all, weekly | 6,971 | 3,902 | 0.54 (0.49 to 0.59; 143) | 0.39 to 0.68; 180 | 0.675 | 0.238 |
| first third of season | 2,348 | 1,361 | 0.57 (0.49 to 0.66; 51) | 0.39 to 0.75; 180 | 0.661 | 0.233 |
| middle third | 2,314 | 1,281 | 0.48 (0.40 to 0.57; 52) | 0.28 to 0.70; 180 | 0.688 | 0.243 |
| last third | 2,309 | 1,260 | 0.56 (0.49 to 0.64; 51) | 0.37 to 0.76; 180 | 0.675 | 0.239 |
| a team's first 10 games | 935 | 530 | 0.49 (0.37 to 0.59; 24) | 0.23 to 0.76; 180 | 0.683 | 0.243 |
| before 27 October | 243 | 141 | 0.59 (0.41 to 0.82; 8) | 0.15 to 1.16; 150 | 0.659 | 0.232 |

## Checks
The slope stays below 1 in all 11 pre-set checks under both block choices; its estimate runs from 0.52 to 0.57 and the highest interval end is 0.73.
The main slope, its intervals, each season's slope and the log-loss were computed again in Python with no shared scoring function (`overconfidence/second.log`). An independent reviewer recomputed them a third time.

## Limits
- Reconstructions, not forecasts made at the time.
- Settings chosen with later seasons in view can flatter past seasons and hide overconfidence (`overconfidence_settings.md`).
- The matching check's repairs were partly fitted to this season, and it had no independent review.
- 2023-24 shot windows are partly out of date order, and possession ratings vary less than in this season's rebuild for a reason not found.
- The data gaps are listed in `overconfidence_rules.md`.
- 2024-25 and 2025-26 were not scored.

Data: SportsDataverse (sportsdataverse.org), CC BY 4.0.
