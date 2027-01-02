# Clutch and matchup-defence reliability: rules

Skill: stat-study v1.3. Issue: kailot-harris/front-office#383. Seed: 383. Written 2027-01-01, before any outcome was scored.
Base: `origin/main` 507ae73e. The same content in machine form, with every file's size and md5: `clutch_reliability_rules.json`.

**Question.** Are a player's clutch and matchup-defence figures steady enough within a season to rank him on them?

**Unit and population.** A player-season. NBA regular season, 2017-18 to 2025-26 without 2019-20 (interrupted season); 2019-20 is added back in one check. The season in progress is not read.

**Halves.** Every game the player played (box-score minutes above 0), in date then game id order; odd = half A, even = half B. Each half is walked in whole games until its cumulative units reach n. Every figure, including the player's own season baseline in tsDelta and tovFragility, is computed from that half's games only. Games are numbered over all his games, not only those with clutch minutes, so the two halves interleave through the season.

**Statistics.** Fifteen curves for the sixteen pending statistics (`cDwpa` is the hybrid lens, so it takes that curve).

| Statistic | Counted in | Figure in each half |
|---|---|---|
| `clutchTsPct` | clutch_fga | points / (2 x (FGA + 0.44 FTA)) x 100, clutch plays |
| `tsDelta` | clutch_fga | clutchTsPct minus box-score true shooting in the same half's games |
| `clutchPpp` | clutch_fga | points / (FGA + 0.44 FTA); twice clutchTsPct / 100, so the same curve |
| `usciScore` | clutch_fga | unassisted share of makes x clutchPpp x 100, limited to 0-150 |
| `tovFragility` | clutch_fga | TOV / (FGA + 0.44 FTA + TOV) x 100, clutch minus box score in the same half's games |
| `clutchUsgPct` | clutch_games | player (FGA + 0.44 FTA + TOV) / team's, clutch plays, over games with a clutch play of his |
| `unassistedFgmPct` | clutch_fgm | makes with no second player listed / makes x 100 |
| `shotBreakdownRimPct` | zone_fga | makes / attempts x 100 |
| `shotBreakdownMidPct` | zone_fga | makes / attempts x 100 |
| `shotBreakdownThreePct` | zone_fga | makes / attempts x 100 |
| `cDwpaHybrid` | clutch_games | sum of the game figures / games with the lens |
| `cDwpaOnCourt` | clutch_games | as above |
| `cDwpaEvent` | clutch_games | as above |
| `versatilityScore` | matchup_events | entropy of the shares of blocks, steals and shooting fouls against PG, SG, SF, PF and C / log 5 x 100, no prior |
| `poaNavigation` | matchup_events | 45 + 52 x (steals per 36 / season maximum x 0.45 + share of events against PG and SG x 0.35), no prior, without the 0.20-weight defensive plus-minus term |

The published file carries no possession or minute counts per player, so statistics declared in possessions or minutes are counted in clutch attempts or clutch games, which it does carry. A clutch game is one where the player was on the floor for, or took part in, a clutch play (the published `clutchGames`).

**Clutch plays.** As production: fourth quarter or overtime, five minutes or less left, score within five before the play.

**Shots.** Makes: score_value 3. Misses: the text says three-point, or the shot is from behind the line (23.7 ft from the hoop, or 21.9 ft from the middle line; hoop at 41.75 ft from centre court). Used in every season because the recorded attempt value is complete only from 2024-25, where the rule disagrees with it on 110 of 125,562 misses (2024-25) and 527 of 125,747 (2025-26). As production: three; else rim if sqrt(x^2 + y^2) is 4.5 or less or the play type is a layup, dunk, tip, hook or putback; else mid-range.

**Primary.** For each statistic, the plain split-half Pearson r across player-seasons at n units per half, with 1000 resamples of player-seasons, and the first n at which it reaches 0.7 (ranked) and 0.5 (early read). Points with under 30 player-seasons are left empty. A curve that never reaches 0.5 means "do not rank", which is a complete answer. The minimum is n, not 2n.

**Secondary.** rest of season: first n units against the remaining games (at least n units); within position: both halves centred on the season and G/F/C group mean; Spearman-Brown figure at 2n; versatilityScore and poaNavigation with the 15-event prior that production adds.

**Checks.** with 2019-20 added; each season left out in turn (status only); rest of season; within position. The status is the one the primary curve gives. A check that gives another status is reported beside it, for the owner, and does not change it.

**What is left out of the figures.** No prior is added in either half: production's 15-event prior for the matchup shares and its eight-game prior for win probability added would make the halves agree by construction (the second is the same divisor for both halves, so it cannot change r). The defensive plus-minus term of `poaNavigation` (weight 0.20) is a whole-season fit, so it cannot be split and is left out.

**Smallest difference.** n/a (reliability study).

**Already known.** No split-half or other reliability figure for any of the 15 statistics had been seen. Known from earlier studies of other statistics: NBA_analytics#253 and front-office#335 curves (usage, true shooting and other full-game box figures; defensive plus-minus; rim measures). Structure checks (row counts, event counts, three-point rule against box scores) had been run on all nine seasons; none scores a statistic.

**Rehearsal.** Synthetic play-by-play only.

**Line-ups.** Rebuilt from play-by-play by the production function `extract_game_stints()`; 2025-26 is compared with the production line-up file, and the per-game win probability tables must sum to the production function's own output.

## Amendment 1 (2027-01-01, before any score)

While the production functions were being read for the study's code, an error was found in the clutch win probability figures. `compute_clutch_pbp_dwp()` takes the margin before a play from `compute_pre_play_margin()`, which returns the size of the margin without its sign, and compares it with a signed margin after the play. When the home team trails, the home team's chance before the play is computed as if it led. On 60 games of 2025-26 the mean size of the swing on defensive plays that did not change the score was 0.724 with the home team behind and 0.027 with it ahead. No player figure and no reliability figure was looked at.

What changes:

- The three win probability statistics (`cDwpaHybrid`, `cDwpaOnCourt`, `cDwpaEvent`) are measured twice: with the signed margin ("corrected"), which is the primary curve because it is what the statistic is defined to be, and exactly as production computes them today ("as published"), reported beside it. That makes eighteen curves.
- Status while the production error stands: hidden if both curves stay below 0.5. Otherwise the statistic stays pending, with the reason given, until production is fixed. A percentile on the figures as published today is not proposed whatever its curve says.
- This study does not change the production calculation.

## Amendment 2 (2027-01-01, before any score)

Seen so far: the per-game tables' row counts and their agreement with production's season totals. No statistic and no reliability figure was scored or printed.

- **Play order.** The play-by-play is put in the feed's own play order with production's `pbp_apply_play_order()` (NBA_analytics#525) before anything is read from it. The stored play number is out of order for about 1% of plays in 2019-20, 2024-25 and 2025-26; the other seasons are unchanged.
- **Line-up check.** The 2025-26 production line-up file was built before production's free-throw crediting rule, which moves a substitution logged during a free-throw trip to after the last free throw. Against that file the rebuilt line-ups first agreed on only 44% of rows. Given the feed as it was then, the same function returned identical rows in all 60 sampled games, so the check now compares like with like and stops the run if under 99.9% of rows agree. The study itself uses the current rule, as production does today.

## Amendment 3 (2027-01-01, after all scores)

Seen so far: every result of the study. The independent review asked for three more checks, and had already reported its own figures for them. They are exploratory, run by `tools/clutch_reliability_checks.R`, and set no status:

- clutch usage among only the players the site publishes it for;
- the three figures that reached a bar, without the games of All-Star-type teams, which the feed counts as regular season;
- navigation with a fixed steal-rate scale in place of the league's season high.

The primary curves, minimums and statuses are unchanged.

## Amendment 4 (2027-01-01, after all scores)

Seen so far: every result of the study, the win probability figures included.

The production error described in Amendment 1 was checked on its own and confirmed: the published clutch defensive win probability figures are wrong whenever the home team trails. The session that coordinates this work asked that no result be published for them until they are fixed.

- **Left out:** `cDwpaHybrid`, `cDwpaOnCourt`, `cDwpaEvent` and the site's own `cDwpa`, in both versions. They get no verdict, no minimum and no status; they stay `pending_335`. This replaces the status rule in Amendment 1, under which they had been set to hidden.
- Their curves stay in the results JSON and CSVs as a record of what was run. They are not in the write-up or on the site.
- After the fix, they are to be measured again on the corrected figures.

No other curve, minimum or status changes.

## Amendment 5 (2027-01-01, after all scores, before the re-run)

Seen so far: every result of the study, the win probability figures in both versions included. With the signed margin their highest r was 0.21 (hybrid), 0.03 (on court) and 0.41 (events), all below 0.5. The production fix is proposed in kailot-harris/NBA_analytics#739.

- **Re-run.** The whole study is run again with that fix in `R/clutch_dwpa.R`. Population, halves, grids, bars, seed and resamples are unchanged. The primary win probability curves now come from the production function itself. The check against production's season totals now covers them.
- **Before the fix.** The curves with the suffix `_as_published` are kept as a record of the figures as the site showed them. The old calculation is rebuilt by giving the same function the margin without its sign. They set no status.
- **Status.** The left-out rule in Amendment 4 ends. Each win probability figure gets the status its primary curve gives under the original bars, and `cDwpa` follows `cDwpaHybrid`, whose value it repeats. Since the signed curves had been seen, this outcome was known when this was written.
- **Season in progress.** The corrected per-game values handed over with the fix cover 2026-27, which these rules do not read. They are used only to check `tools/study_clutch_def_floor.R`, not for any curve or status here.
- **Comparison.** Every other curve has to come out unchanged, and the primary win probability curves have to equal the signed curves of the first run. Any difference is reported.
