# Turnover luck (kailot-harris/NFL_analytics#527)

Skill: stat-study v1.3. Source commit: `e35b98f0dfd33e989a0aefa28a38740ead41794b`. Rules commit: `b31b8bb7387dccdaa2597ef47701cc6831a7a3cd`. Script: `tools/turnover_luck_study.R`.
Base: `main` at `e42ef3da1073ee6222e0518a65d98846197cba3d`.
Rules: `docs/research/turnover_luck_rules.md` and `.json`, with Amendment 1, written after the results and the review. It adds one declared range the script had left out and logs the other later changes; no rule changed.
Research only: nothing here changes the pipeline, `config.R` or the site.

## Answer
**Do not rank teams by turnover margin: very little of it carries over.** Split a team's season into odd and even games, 8 in each half, and the two halves' turnover margins agree at only 0.16 (0.09 to 0.22; 855 team-season blocks). Showing it even as an early read needs 0.5.

- **No part does better.** All 14 turnover measures stay below 0.5 at every number of games tried. In this test the highest figure is 0.16 against the league average, and 0.29 for plain counts.
- **Mostly chance.** Chance alone would give about 66% (60% to 73%; 861 team-season blocks) of the differences between teams' full-season margins.
- **Who recovers a loose ball does not repeat at all that we can see.** Halves agree at −0.06 (−0.13 to 0.01; 855 team-season blocks), and chance alone gives about 97% (89% to 107%; 861 team-season blocks) of the differences.
- **Point difference, for comparison,** agrees at 0.54 (0.49 to 0.58; 855 team-season blocks): an early read from 7 games a half.
- **Taking the luck out does not give better forecasts that we can tell.** With loose-ball recoveries set to the league rate, the average Brier score (squared miss of the win chance; lower is better) over 5,953 regular-season games goes from 0.22079 to 0.22061. The difference is −0.00017 (−0.00045 to 0.00010; 736 home-club season blocks): cannot be told apart. The detectable size is 0.00033. No season here is untouched: production's constants were set knowing results through 2025.
- **One of the other comparisons came out worse.** With both kinds of turnover at the league rate, the ratings half alone is worse, by less than the difference that matters. The estimate, 0.00203 (0.00056 to 0.00360; 736 home-club season blocks), is itself larger than the 0.0005 that matters; the phrase refers to the near end of the range.
- **This season's teams.** The wins tied to turnovers above or below the league rate, through 2026-12-28, run from −1.8 to +1.4 a team. The full list is under Findings, in alphabetical order. It is not a ranking.

"Mostly chance" describes how often a figure repeats. It does not say that any one takeaway was lucky.

### What the site can say
| May say | May not say |
|---|---|
| Turnover margins as counts, beside a note that they have mostly not repeated from one half of a season to the other | A ranking, percentile or leader flag for any turnover measure |
| Since 1999, teams that recovered more loose balls in half their games did not recover more in the other half, as far as the data can tell | That a team is good at recovering fumbles, or that its luck will turn |
| A team's turnovers set beside what the league rate would give | That a team "should have" a different record |
| | That ratings without turnover luck forecast better |

## Question
How much of a team's turnover margin carries over, and which of this season's teams have wins tied to turnovers above the league rate, which history says will mostly not repeat? (The rules file keeps the wording of the issue. This one is descriptive: a count above the league rate does not show which games it decided.)

- Units: team-half-seasons and team-seasons. Population: regular season, 1999 to 2025: 6,964 games, 861 team-seasons. The forecasts cover 2003 to 2025, playoffs apart.
- Primary: the split-half curve of turnover margin per game, and where it reaches 0.7 (rank) and 0.5 (early read). Smallest difference that matters: 2 games of minimum.
- Main forecast comparison: recoveries at the league rate minus production, Brier, regular season. 19 more are listed below. All 20 are tested at 95% with no correction for the number of looks.
- Smallest forecast difference that matters: 0.0005 Brier and 0.0012 log loss (a score that punishes confident misses harder); 0.002 and 0.005 in the playoffs.
- What would count as an answer: rank, early read or do not rank for each measure; one of the skill's phrases for each forecast comparison. "Cannot be told apart" counts.

## Data
- **Play-by-play, 1999 to 2025:** nflverse, `nflverse-data` release, 27 season files, 406,685,654 bytes, fetched 2026-12-29 with the owner's permission into the study's own ignored folder. None of it is committed. Credit: nflverse, licence CC BY 4.0; the counts and rates here are worked out from it.
- The published SHA-256 matches for 26 of 27 files. The 1999 file has none published, so only its size was checked.
- **The pipeline's local cache, read only:** plays from 2002 on, schedule, ratings, rest days, depth charts and the 2026 plays. No Pro Football Reference figure is used.
- **The two sources agree on turnovers.** From 2002 to 2025, over 1,143,032 plays, 0 interceptions and 0 fumbles lost differ. 14 cached rows are not in the fetched files. Expected points differ, so the forecasts take those from the cache.
- Fitted and scored seasons are complete ones. 2026 is shown only. The 2020 season stays in, with a check without it.
- A club that moved keeps one history (32 franchises). Turnovers by stadium were not looked at.
- Era: league interceptions and fumbles fell over these seasons, so the main figures are measured against each season's own league average. Part of the fall in fumbles in 2025 and 2026 is how the source marks muffed kicks (see Data quality).

## Method
- **Turnover.** An interception thrown, or a fumble lost, charged to the team that fumbled first. Special teams count.
- **Loose ball.** A fumble that stayed in bounds, so somebody recovered it. The league rate is taken by kind of play and season.
- **Turnover luck.** A count minus what the league rate would give for the same games or loose balls. It is a difference from average, not a cause.
- **Agreement (r).** Odd against even games, one to eight a half, across team-seasons; one is perfect, zero is none. The bars use this plain split-half figure. Spearman-Brown estimates the agreement of all the games together and is shown, not used.
- **Adjusted and plain.** The main figure is each value minus its season's league average. The plain one is beside it. Recovery shares are set against the league rate for the kinds of loose ball the team had. The league average includes the team itself, about one part in 32, which can push agreement down by a very small amount.
- **Chance share.** The variation chance alone would give, over the variation seen between team-seasons. It can pass 100% through sampling error. "Mostly chance" needs the whole 95% range above half.
- **Forecast versions.** Production is half ratings (a ridge model on expected points per play in the last four games) and half Elo (scores only), plus the backup-quarterback adjustment. Each version changes only the expected points: the offence's fumbles lost, its interceptions, or who recovered the loose balls, are replaced by the league rate of the three seasons before. The ridge half is trained again on earlier seasons only. All four versions are reported and none was picked afterwards.
- **Half the forecast cannot move.** Elo never sees turnovers, so differences are small by construction. The ratings half alone is compared too.
- **"Too few to judge"** is added to "cannot be told apart" when the detectable size is larger than the smallest difference that matters. The script did this before any score, but the rules only say so since Amendment 1.
- **Ranges.** 95%, seed 527, whole blocks drawn again: 1,000 times for agreement and 2,000 for forecasts. Under thirty blocks a range is labelled optimistic.
- **No untouched season.** Seven earlier studies used seasons from 2002 on, and production's constants were set knowing results through 2025. There is no holdout. Production is not blind to these seasons, which may flatter it.

## Verification
- **Same forecasts as production.** Rebuilt with production's own functions, they match the per-game file of kailot-harris/NFL_analytics#517 in all 6,232 games to six decimals. The script stops before scoring if they do not.
- **Second derivation.** `tools/turnover_luck_check.py` starts again from the exported plays, in Python with its own random numbers: counts, halves, agreement, chance shares, league rates, ratings, scores, ranges, verdicts and this season's list. The study's paths are `tl_team_games()`, `tl_halves()`, `tl_cor()`, `tl_chance()`, `tl_take_off()` and `tl_tables()`; the check calls none of them. They share the R file reader and the export. 7,231 figures were compared and all agree. Range ends had a tolerance of 12% of the range's width, set before the run; the largest gap was 9.3%. With planted errors it fails, on 967 figures.
- **What its first run found.** 13 figures disagreed. The check had read blank team names in 1999 to 2001 as a team. The check was corrected; the study was not changed.
- **What it takes on trust.** The Elo half, the quarterback adjustment, the ridge weights and the average number of plays a game come from the study. The check only tests that each season's ridge margins are a straight-line function of the rebuilt inputs.
- **Hand-check, wrong calls.** 30 fumble or interception plays from 1999 to 2025 and 30 from 2026, drawn at random, were read against the play text by the agent that wrote the study. 0 of 60 wrong, which still allows a true rate of up to about 6% (Wilson 95%).
- **Hand-check, missed calls.** The same number again were drawn from plays whose text mentions an interception, a fumble or a muff but whose fields say neither. 0 of 60 hid a turnover: they were penalties, reversed rulings, and kickoffs the receiving team muffed and kept. The draw comes from 2,706 such plays from 1999 to 2025 and 147 from 2026. Of the first group, all but 8 are called no play or reversed in the text, or are muffed kicks; those 8 were read too, and a penalty wiped out the fumble or placed the ball where it was before it. This part was added after the results (`tools/turnover_luck_near_miss.R`) and changes no figure. All 120 are in `turnover_luck_handcheck.csv`, without play text.
- **Look-ahead test.** `tests/test_turnover_luck.R` (TLS-01 to TLS-28) runs the study's functions on made-up seasons, changes the last one, and requires every earlier forecast and league rate to stay the same.
- **Same answer again.** A second run from the same inputs gave the same results; only the recorded commit differs. A third, after Amendment 1, added the season-block columns and changed no other figure.
- **Rendering.** Every figure comes from the committed results, rules and check files, or from the list of typed literals. `Rscript tools/turnover_luck_render.R --check` compares, and it was shown to fail on a planted figure and a planted typed number.
- **Independent review.** `docs/research/turnover_luck_review.md`.
- **Fabrication guard.** Run on a copy of this repo's R files: no violations. This study's files are **not scanned** by it: they write only under `docs/research/` and a scratch folder.

## Data quality
- No play is listed twice. 3 finished games of 1999 and 2000 are not in the source, so six team-seasons have 15 games.
- "No flag" rows have no interception or fumble field. They are timeouts, period markers and similar rows; they are counted, not filled in.
- 1,462 of 18,771 fumble plays went out of bounds and are not loose balls. 133 plays have two fumbles; only the first is charged.
- **Muffed kicks are counted unevenly by the source.** Of 2,221 muffed kicks that stood from 1999 to 2025, 1,587 are marked as fumbles and 634 are not. The text of 4 unmarked ones says the other team got the ball, and on all of them a penalty gave it back. In the plays read by hand, the unmarked ones were kept by the receiving team. So some kept balls are missing from the loose-ball counts, on special teams only. These counts were made after the results and change no figure.
- **The newest seasons are marked differently.** Unmarked muffs were 550 of 2,061 (26.7%) from 1999 to 2023, 24 of 66 (36.4%) in 2024, 60 of 94 (63.8%) in 2025 and 50 of 86 (58.1%) in 2026 so far. That lowers the fumble and loose-ball counts of 2025 and 2026 against earlier seasons. Lost fumbles are not affected as far as the text shows.

| Season | Games | Rows | No flag | Interceptions | Fumbles | Forced | Lost | Out of bounds | Two fumbles |
|---|---|---|---|---|---|---|---|---|---|
| 1999 | 247 | 44,164 | 1,671 | 558 | 791 | 537 | 386 | 51 | 5 |
| 2000 | 246 | 43,576 | 1,828 | 527 | 759 | 486 | 400 | 32 | 5 |
| 2001 | 248 | 43,074 | 1,344 | 545 | 818 | 525 | 383 | 51 | 3 |
| 2002 | 256 | 45,326 | 1,425 | 528 | 792 | 521 | 399 | 55 | 2 |
| 2003 | 256 | 44,850 | 1,394 | 539 | 800 | 532 | 372 | 57 | 2 |
| 2004 | 256 | 44,793 | 1,420 | 524 | 786 | 539 | 379 | 51 | 5 |
| 2005 | 256 | 44,973 | 1,411 | 509 | 792 | 539 | 385 | 49 | 6 |
| 2006 | 256 | 44,321 | 1,379 | 519 | 752 | 520 | 375 | 52 | 4 |
| 2007 | 256 | 44,411 | 1,391 | 537 | 785 | 533 | 378 | 57 | 8 |
| 2008 | 256 | 43,982 | 1,383 | 465 | 706 | 495 | 329 | 62 | 4 |
| 2009 | 256 | 44,595 | 1,403 | 525 | 735 | 495 | 347 | 67 | 5 |
| 2010 | 256 | 44,991 | 1,412 | 510 | 727 | 497 | 348 | 47 | 2 |
| 2011 | 256 | 45,441 | 1,392 | 506 | 643 | 444 | 303 | 45 | 5 |
| 2012 | 256 | 45,829 | 1,396 | 468 | 673 | 473 | 328 | 56 | 2 |
| 2013 | 256 | 46,255 | 1,399 | 502 | 650 | 432 | 311 | 52 | 3 |
| 2014 | 256 | 45,673 | 1,421 | 450 | 664 | 449 | 307 | 46 | 5 |
| 2015 | 256 | 46,141 | 1,408 | 436 | 661 | 455 | 308 | 61 | 5 |
| 2016 | 256 | 45,707 | 1,382 | 415 | 647 | 429 | 283 | 59 | 4 |
| 2017 | 256 | 45,268 | 1,374 | 430 | 636 | 414 | 273 | 56 | 8 |
| 2018 | 256 | 45,120 | 1,402 | 419 | 637 | 418 | 277 | 63 | 2 |
| 2019 | 256 | 45,339 | 1,406 | 410 | 639 | 443 | 300 | 52 | 6 |
| 2020 | 256 | 45,406 | 1,342 | 395 | 585 | 416 | 270 | 70 | 8 |
| 2021 | 272 | 47,651 | 1,431 | 440 | 644 | 429 | 266 | 58 | 8 |
| 2022 | 271 | 47,157 | 1,428 | 418 | 651 | 413 | 291 | 48 | 12 |
| 2023 | 272 | 47,399 | 1,420 | 430 | 637 | 438 | 303 | 67 | 7 |
| 2024 | 272 | 47,274 | 1,450 | 387 | 629 | 429 | 270 | 55 | 4 |
| 2025 | 272 | 46,452 | 1,444 | 380 | 532 | 363 | 248 | 43 | 3 |

2026 so far: 240 games, 41,761 rows, 1,261 with no flag, 362 interceptions, 552 fumbles, 250 lost.

## Findings

### Does one half of a season match the other?
8 games a half, 855 team-seasons. The first range redraws team-seasons; the second redraws the 27 seasons and is optimistic.

| Measure | Agreement, adjusted (95% range) | Season blocks | Plain | Spearman-Brown | Verdict |
|---|---|---|---|---|---|
| turnover margin per game | 0.16 (0.09 to 0.22) | 0.09 to 0.22 | 0.16 | 0.27 | do not rank |
| takeaways per game | 0.15 (0.08 to 0.22) | 0.09 to 0.20 | 0.29 | 0.26 | do not rank |
| giveaways per game | 0.12 (0.06 to 0.18) | 0.06 to 0.19 | 0.26 | 0.22 | do not rank |
| interceptions thrown per game | 0.15 (0.08 to 0.21) | 0.08 to 0.23 | 0.23 | 0.26 | do not rank |
| interceptions caught per game | 0.16 (0.09 to 0.22) | 0.10 to 0.21 | 0.23 | 0.27 | do not rank |
| own fumbles per game | 0.14 (0.08 to 0.20) | 0.08 to 0.21 | 0.25 | 0.25 | do not rank |
| fumbles forced per game | 0.08 (0.01 to 0.15) | 0.02 to 0.15 | 0.16 | 0.16 | do not rank |
| own fumbles lost per game | −0.01 (−0.07 to 0.05) | −0.08 to 0.06 | 0.10 | −0.02 | do not rank |
| opponent fumbles recovered per game | 0.05 (−0.01 to 0.12) | 0.00 to 0.11 | 0.17 | 0.10 | do not rank |
| interceptions per 100 passes thrown | 0.15 (0.08 to 0.21) | 0.08 to 0.21 | 0.26 | 0.26 | do not rank |
| interceptions per 100 passes faced | 0.14 (0.07 to 0.21) | 0.08 to 0.20 | 0.24 | 0.25 | do not rank |
| share of all loose balls recovered | −0.06 (−0.13 to 0.01) | −0.13 to 0.01 | −0.05 | −0.13 | do not rank |
| share of own loose balls recovered | 0.02 (−0.05 to 0.08) | −0.04 to 0.09 | 0.03 | 0.04 | do not rank |
| share of opponent loose balls recovered | −0.06 (−0.13 to 0.01) | −0.12 to 0.00 | −0.03 | −0.13 | do not rank |
| point difference per game (yardstick, not a turnover measure) | 0.54 (0.49 to 0.58) | 0.50 to 0.58 | 0.54 | 0.70 | early read |

Some figures are below zero, mainly in the shares of all loose balls and of opponent loose balls. In this table their ranges include or touch zero, so they are read as no agreement, not as a reversal. At fewer games a half some ranges lie wholly below zero even after rounding to two decimals: opponent loose balls at 6 games, all loose balls at 7. That is unexplained. With 14 measures at 8 points each, a few such ranges would turn up by chance.

Point difference reaches the early-read bar at 7 games a half. The low end of its range is 6; there is no high end, as 4.6% of the redraws never reach the bar.

The primary curve, by games in each half:

| Games a half | Team-seasons | Turnover margin | Point difference |
|---|---|---|---|
| 1 | 861 | 0.01 (−0.05 to 0.07) | 0.12 (0.05 to 0.19) |
| 2 | 861 | 0.04 (−0.02 to 0.11) | 0.21 (0.14 to 0.27) |
| 3 | 861 | 0.05 (−0.01 to 0.12) | 0.27 (0.21 to 0.33) |
| 4 | 861 | 0.06 (0.00 to 0.12) | 0.36 (0.31 to 0.42) |
| 5 | 861 | 0.06 (0.00 to 0.13) | 0.41 (0.35 to 0.46) |
| 6 | 861 | 0.11 (0.04 to 0.17) | 0.48 (0.43 to 0.53) |
| 7 | 861 | 0.14 (0.08 to 0.21) | 0.52 (0.47 to 0.57) |
| 8 | 855 | 0.16 (0.09 to 0.22) | 0.54 (0.49 to 0.58) |

Turnover margin never reaches either bar, in any of the 1,000 redraws. So there is no minimum number of games to propose.

Checks, same split:

| Measure | Without 2020 | 2002 on |
|---|---|---|
| turnover margin per game | 0.16 (0.09 to 0.22) | 0.16 (0.09 to 0.23) |
| takeaways per game | 0.15 (0.08 to 0.22) | 0.13 (0.06 to 0.20) |
| giveaways per game | 0.12 (0.06 to 0.18) | 0.15 (0.08 to 0.21) |
| interceptions thrown per game | 0.15 (0.09 to 0.22) | 0.17 (0.10 to 0.23) |
| interceptions caught per game | 0.15 (0.09 to 0.22) | 0.16 (0.09 to 0.22) |
| own fumbles per game | 0.14 (0.07 to 0.21) | 0.17 (0.10 to 0.24) |
| fumbles forced per game | 0.09 (0.02 to 0.16) | 0.07 (0.00 to 0.14) |
| own fumbles lost per game | −0.01 (−0.08 to 0.05) | 0.02 (−0.05 to 0.09) |
| opponent fumbles recovered per game | 0.06 (−0.01 to 0.13) | 0.04 (−0.03 to 0.11) |
| interceptions per 100 passes thrown | 0.15 (0.09 to 0.21) | 0.17 (0.10 to 0.23) |
| interceptions per 100 passes faced | 0.14 (0.07 to 0.21) | 0.15 (0.07 to 0.22) |
| share of all loose balls recovered | −0.07 (−0.14 to 0.00) | −0.07 (−0.14 to 0.00) |
| share of own loose balls recovered | 0.01 (−0.06 to 0.08) | 0.01 (−0.06 to 0.08) |
| share of opponent loose balls recovered | −0.06 (−0.12 to 0.01) | −0.06 (−0.13 to 0.01) |
| point difference per game (yardstick, not a turnover measure) | 0.53 (0.48 to 0.57) | 0.53 (0.48 to 0.58) |

With each season left out in turn, the margin's agreement runs from 0.14 to 0.17, and no range touches zero.

### First eight games against the rest, and one year against the next
861 team-seasons; 829 pairs of seasons from 32 franchises. The first range redraws team-seasons, or franchises for year to year; the second redraws seasons and is optimistic.

| Measure | First eight to the rest, adjusted | Season blocks | Year to year, adjusted | Season blocks | Year to year, plain |
|---|---|---|---|---|---|
| turnover margin per game | 0.18 (0.12 to 0.25) | 0.13 to 0.23 | 0.12 (0.03 to 0.21) | 0.06 to 0.19 | 0.12 |
| takeaways per game | 0.12 (0.05 to 0.18) | 0.05 to 0.18 | 0.10 (0.02 to 0.18) | 0.03 to 0.17 | 0.31 |
| giveaways per game | 0.18 (0.11 to 0.25) | 0.11 to 0.25 | 0.16 (0.07 to 0.25) | 0.10 to 0.23 | 0.35 |
| interceptions thrown per game | 0.15 (0.08 to 0.21) | 0.08 to 0.21 | 0.17 (0.09 to 0.25) | 0.11 to 0.25 | 0.28 |
| interceptions caught per game | 0.13 (0.07 to 0.19) | 0.06 to 0.19 | 0.14 (0.07 to 0.21) | 0.07 to 0.21 | 0.25 |
| own fumbles per game | 0.16 (0.09 to 0.22) | 0.09 to 0.23 | 0.22 (0.14 to 0.27) | 0.16 to 0.28 | 0.34 |
| fumbles forced per game | 0.08 (0.01 to 0.15) | 0.01 to 0.15 | 0.12 (0.05 to 0.18) | 0.06 to 0.19 | 0.23 |
| own fumbles lost per game | 0.05 (−0.02 to 0.12) | −0.02 to 0.12 | 0.07 (0.00 to 0.14) | −0.01 to 0.16 | 0.23 |
| opponent fumbles recovered per game | −0.01 (−0.08 to 0.06) | −0.09 to 0.07 | 0.05 (0.00 to 0.10) | −0.01 to 0.13 | 0.22 |
| interceptions per 100 passes thrown | 0.15 (0.08 to 0.22) | 0.08 to 0.22 | 0.20 (0.11 to 0.29) | 0.13 to 0.27 | 0.34 |
| interceptions per 100 passes faced | 0.13 (0.07 to 0.20) | 0.07 to 0.20 | 0.15 (0.07 to 0.23) | 0.08 to 0.23 | 0.30 |
| share of all loose balls recovered | −0.01 (−0.08 to 0.06) | −0.07 to 0.06 | 0.03 (−0.05 to 0.10) | −0.04 to 0.09 | 0.04 |
| share of own loose balls recovered | 0.01 (−0.06 to 0.08) | −0.05 to 0.08 | −0.01 (−0.09 to 0.06) | −0.07 to 0.06 | 0.01 |
| share of opponent loose balls recovered | −0.03 (−0.10 to 0.04) | −0.11 to 0.04 | 0.03 (−0.05 to 0.10) | −0.03 to 0.10 | 0.04 |
| point difference per game (yardstick, not a turnover measure) | 0.51 (0.47 to 0.55) | 0.48 to 0.55 | 0.40 (0.34 to 0.47) | 0.36 to 0.45 | 0.40 |

The plain year-to-year figures are higher where the league's own rate changed over time: two seasons side by side look alike when the whole league moved.

### How much would chance alone give?
Full seasons, 1999 to 2025.

| Measure | Chance share | 95% range | Season blocks | Word |
|---|---|---|---|---|
| turnover margin per game | 66% | 60% to 73% | 60% to 74% | mostly chance |
| takeaways per game | 73% | 67% to 81% | 68% to 79% | mostly chance |
| giveaways per game | 70% | 64% to 77% | 65% to 76% | mostly chance |
| interceptions thrown per game | 75% | 68% to 82% | 68% to 83% | mostly chance |
| interceptions caught per game | 71% | 64% to 78% | 65% to 78% | mostly chance |
| own fumbles per game | 73% | 66% to 81% | 67% to 80% | mostly chance |
| fumbles forced per game | 81% | 73% to 90% | 74% to 90% | mostly chance |
| own fumbles lost per game | 90% | 82% to 99% | 81% to 99% | mostly chance |
| opponent fumbles recovered per game | 92% | 83% to 103% | 83% to 101% | mostly chance |
| interceptions per 100 passes thrown | 73% | 67% to 80% | 66% to 81% | mostly chance |
| interceptions per 100 passes faced | 70% | 63% to 78% | 65% to 76% | mostly chance |
| share of all loose balls recovered | 97% | 89% to 107% | 88% to 108% | mostly chance |
| share of own loose balls recovered | 91% | 84% to 101% | 83% to 100% | mostly chance |
| share of opponent loose balls recovered | 101% | 93% to 112% | 91% to 114% | mostly chance |
| point difference per game (yardstick, not a turnover measure) | 29% | 27% to 32% | 28% to 31% | mostly lasting |

For 2002 to 2013 alone, the margin's share is 65% (57% to 76%; 384 team-season blocks). Without 2020 it is 66% (60% to 73%; 829 team-season blocks), and from 2002 on 66% (60% to 74%; 768 team-season blocks). In those two checks 0 of the measures' words change.

More games would raise the margin's agreement, but an NFL season has only 17. A part of turnover margin does last: at 8 games a half its agreement is above zero in every check. It is too small to rank teams on.

### Who gets the loose ball?
1999 to 2025, regular season. Blocks are the fumbling team's seasons.

| Kind | Lost to the other team | 95% range | Blocks |
|---|---|---|---|
| All loose balls | 8,744 of 17,309 (50.5%) | 49.7% to 51.3% | 861 |
| Lost by the offence on a pass play | 4,403 of 7,914 (55.6%) | 54.5% to 56.7% | 860 |
| Lost by the offence on a run | 3,085 of 6,396 (48.2%) | 47.0% to 49.5% | 858 |
| Lost by the team with the ball on kicks and other plays | 482 of 942 (51.2%) | 48.0% to 54.4% | 533 |
| Lost by the other team, returns included | 774 of 2,057 (37.6%) | 35.6% to 39.8% | 780 |

It is close to even overall but not by kind, so a team's recoveries are compared with the rate for the kinds it had.

### Do forecasts improve with the luck taken out?
Differences are the version minus production; above zero is worse. Every part of turnover margin turned out mostly chance, so all four versions bear on the question. Production's constants were set knowing these seasons, so none of this is a test on unseen games.

| Comparison | Production | Version | Difference, home-club season blocks | Season blocks | Detectable | Verdict |
|---|---|---|---|---|---|---|
| Recoveries at the league rate, Brier (main forecast comparison) | 0.22079 | 0.22061 | −0.00017 (−0.00045 to 0.00010; 736 home-club season blocks) | −0.00017 (−0.00049 to 0.00016; 23 season blocks, optimistic) | 0.00033 | cannot be told apart |
| Recoveries at the league rate, log loss | 0.63193 | 0.63153 | −0.00040 (−0.00104 to 0.00022; 736 home-club season blocks) | −0.00040 (−0.00106 to 0.00033; 23 season blocks, optimistic) | 0.00069 | cannot be told apart |
| Recoveries at the league rate, ratings half alone, Brier | 0.22906 | 0.22876 | −0.00030 (−0.00087 to 0.00025; 736 home-club season blocks) | −0.00030 (−0.00097 to 0.00043; 23 season blocks, optimistic) | 0.00070 | cannot be told apart; too few to judge |
| Offence's fumbles lost at the league rate, Brier | 0.22079 | 0.22091 | 0.00012 (−0.00033 to 0.00058; 736 home-club season blocks) | 0.00012 (−0.00036 to 0.00060; 23 season blocks, optimistic) | 0.00048 | cannot be told apart |
| Offence's fumbles lost at the league rate, log loss | 0.63193 | 0.63197 | 0.00005 (−0.00100 to 0.00107; 736 home-club season blocks) | 0.00005 (−0.00102 to 0.00118; 23 season blocks, optimistic) | 0.00110 | cannot be told apart |
| Offence's fumbles lost at the league rate, ratings half alone, Brier | 0.22906 | 0.22992 | 0.00086 (−0.00006 to 0.00179; 736 home-club season blocks) | 0.00086 (−0.00014 to 0.00186; 23 season blocks, optimistic) | 0.00100 | cannot be told apart (checks disagree); too few to judge |
| Interceptions at the league rate, Brier | 0.22079 | 0.22077 | −0.00002 (−0.00056 to 0.00051; 736 home-club season blocks) | −0.00002 (−0.00061 to 0.00046; 23 season blocks, optimistic) | 0.00053 | cannot be told apart; too few to judge |
| Interceptions at the league rate, log loss | 0.63193 | 0.63153 | −0.00039 (−0.00174 to 0.00084; 736 home-club season blocks) | −0.00039 (−0.00229 to 0.00096; 23 season blocks, optimistic) | 0.00163 | cannot be told apart; too few to judge |
| Interceptions at the league rate, ratings half alone, Brier | 0.22906 | 0.23007 | 0.00101 (−0.00008 to 0.00209; 736 home-club season blocks) | 0.00101 (−0.00009 to 0.00194; 23 season blocks, optimistic) | 0.00109 | cannot be told apart (checks disagree); too few to judge |
| Both at the league rate, Brier | 0.22079 | 0.22091 | 0.00012 (−0.00059 to 0.00089; 736 home-club season blocks) | 0.00012 (−0.00065 to 0.00087; 23 season blocks, optimistic) | 0.00076 | cannot be told apart; too few to judge |
| Both at the league rate, log loss | 0.63193 | 0.63166 | −0.00027 (−0.00207 to 0.00153; 736 home-club season blocks) | −0.00027 (−0.00269 to 0.00177; 23 season blocks, optimistic) | 0.00223 | cannot be told apart; too few to judge |
| Both at the league rate, ratings half alone, Brier | 0.22906 | 0.23109 | 0.00203 (0.00056 to 0.00360; 736 home-club season blocks) | 0.00203 (0.00062 to 0.00350; 23 season blocks, optimistic) | 0.00152 | worse, by less than the difference that matters |

- No version is better than production in any comparison. Of the 1,040 ranges over all checks, 0 exclude zero on the better side.
- With both kinds of turnover at the league rate, the ratings half alone is worse, by less than the difference that matters, in all 52 ranges. The phrase refers to the near end of the range: the lowest over the checks is 0.00020. The estimate itself, 0.00203, is larger than the 0.0005 that matters. In the full forecast that version cannot be told apart from production.
- In two more comparisons the checks disagree. For the ratings half alone, 11 of 52 ranges exclude zero with the offence's fumbles at the league rate, and 7 of 52 with interceptions, all on the worse side.
- That can sit beside the first finding. A turnover figure that repeats a little still carries some information, and the ridge model already gives the ratings only the weight that worked in earlier seasons. This is a possible reason, not a tested one.

Playoffs, 265 games:

| Comparison | Production | Version | Difference, home-club season blocks | Season blocks | Detectable | Verdict |
|---|---|---|---|---|---|---|
| Recoveries at the league rate, Brier | 0.22274 | 0.22239 | −0.00035 (−0.00192 to 0.00111; 187 home-club season blocks) | −0.00035 (−0.00187 to 0.00113; 23 season blocks, optimistic) | 0.00151 | cannot be told apart |
| Recoveries at the league rate, log loss | 0.63615 | 0.63536 | −0.00079 (−0.00414 to 0.00240; 187 home-club season blocks) | −0.00079 (−0.00387 to 0.00231; 23 season blocks, optimistic) | 0.00327 | cannot be told apart |
| Offence's fumbles lost at the league rate, Brier | 0.22274 | 0.22242 | −0.00032 (−0.00279 to 0.00213; 187 home-club season blocks) | −0.00032 (−0.00283 to 0.00228; 23 season blocks, optimistic) | 0.00255 | cannot be told apart; too few to judge |
| Offence's fumbles lost at the league rate, log loss | 0.63615 | 0.63569 | −0.00045 (−0.00563 to 0.00470; 187 home-club season blocks) | −0.00045 (−0.00565 to 0.00505; 23 season blocks, optimistic) | 0.00535 | cannot be told apart; too few to judge |
| Interceptions at the league rate, Brier | 0.22274 | 0.22446 | 0.00172 (−0.00120 to 0.00459; 187 home-club season blocks) | 0.00172 (−0.00242 to 0.00614; 23 season blocks, optimistic) | 0.00428 | cannot be told apart; too few to judge |
| Interceptions at the league rate, log loss | 0.63615 | 0.63986 | 0.00371 (−0.00265 to 0.00996; 187 home-club season blocks) | 0.00371 (−0.00510 to 0.01331; 23 season blocks, optimistic) | 0.00920 | cannot be told apart; too few to judge |
| Both at the league rate, Brier | 0.22274 | 0.22425 | 0.00151 (−0.00266 to 0.00564; 187 home-club season blocks) | 0.00151 (−0.00221 to 0.00533; 23 season blocks, optimistic) | 0.00415 | cannot be told apart; too few to judge |
| Both at the league rate, log loss | 0.63615 | 0.63976 | 0.00361 (−0.00547 to 0.01231; 187 home-club season blocks) | 0.00361 (−0.00431 to 0.01206; 23 season blocks, optimistic) | 0.00889 | cannot be told apart; too few to judge |

Every version (no verdict). A slope of one and an intercept of zero are perfect calibration. "Moved" is the change in the win chance, in percentage points. Regular season:

| Version | Brier | Log loss | Correct picks | Slope | Intercept | Average moved | Most moved | Favourite changed |
|---|---|---|---|---|---|---|---|---|
| Production | 0.22079 | 0.63193 | 3,828 of 5,953 (64.3%) | 0.996 | −0.018 | 0.00 | 0.0 | 0 |
| Recoveries at the league rate | 0.22061 | 0.63153 | 3,832 of 5,953 (64.4%) | 0.999 | −0.019 | 0.84 | 9.3 | 100 |
| Offence's fumbles lost at the league rate | 0.22091 | 0.63197 | 3,837 of 5,953 (64.5%) | 1.003 | −0.020 | 1.42 | 14.3 | 181 |
| Interceptions at the league rate | 0.22077 | 0.63153 | 3,803 of 5,953 (63.9%) | 1.027 | −0.026 | 1.73 | 16.0 | 221 |
| Both at the league rate | 0.22091 | 0.63166 | 3,814 of 5,953 (64.1%) | 1.034 | −0.028 | 2.38 | 19.9 | 304 |

Playoffs:

| Version | Brier | Log loss | Correct picks | Slope | Intercept | Average moved | Most moved | Favourite changed |
|---|---|---|---|---|---|---|---|---|
| Production | 0.22274 | 0.63615 | 174 of 265 (65.7%) | 1.162 | 0.042 | 0.00 | 0.0 | 0 |
| Recoveries at the league rate | 0.22239 | 0.63536 | 174 of 265 (65.7%) | 1.167 | 0.036 | 0.94 | 5.0 | 4 |
| Offence's fumbles lost at the league rate | 0.22242 | 0.63569 | 175 of 265 (66.0%) | 1.180 | 0.031 | 1.64 | 8.8 | 11 |
| Interceptions at the league rate | 0.22446 | 0.63986 | 174 of 265 (65.7%) | 1.110 | 0.071 | 2.12 | 8.6 | 14 |
| Both at the league rate | 0.22425 | 0.63976 | 176 of 265 (66.4%) | 1.114 | 0.064 | 2.92 | 18.1 | 16 |

Ten equal groups of regular-season games, by the home side's forecast:

| Group | Production forecast | Home side won | Recoveries version forecast | Home side won |
|---|---|---|---|---|
| 1 | 27.5% | 183 of 595 (30.8%) | 27.4% | 177 of 595 (29.7%) |
| 2 | 39.1% | 200 of 595 (33.6%) | 39.1% | 208 of 595 (35.0%) |
| 3 | 45.4% | 263 of 595 (44.2%) | 45.4% | 268 of 595 (45.0%) |
| 4 | 50.5% | 307 of 596 (51.5%) | 50.5% | 293 of 596 (49.2%) |
| 5 | 54.9% | 316 of 595 (53.1%) | 54.8% | 327 of 595 (55.0%) |
| 6 | 59.2% | 347 of 595 (58.3%) | 59.2% | 341 of 595 (57.3%) |
| 7 | 63.5% | 379 of 596 (63.6%) | 63.5% | 374 of 596 (62.8%) |
| 8 | 68.1% | 397 of 595 (66.7%) | 68.1% | 397 of 595 (66.7%) |
| 9 | 73.8% | 448 of 595 (75.3%) | 73.8% | 454 of 595 (76.3%) |
| 10 | 82.5% | 495 of 596 (83.1%) | 82.6% | 496 of 596 (83.2%) |

### This season's teams (alphabetical, not ranked)
2026 regular season through 2026-12-28, 240 games. "Recovered" is every loose ball the team kept or took, and "expected" is what the league rate would give for the same balls. The last two columns turn differences from the league rate into wins. The first of them counts loose balls only. The second counts all four parts: interceptions thrown and caught, fumbles lost and taken. The two overlap, so do not add them. 50 of this season's 86 muffed kicks are not marked as fumbles, so some balls a team kept on kicks are missing from the loose-ball columns.

| Team | Wins | Margin | Interceptions caught and thrown | Fumbles taken and lost | Loose balls recovered | Expected | Wins tied to recoveries | Wins tied to all turnovers |
|---|---|---|---|---|---|---|---|---|
| ARI | 4 | −11 | 8 and 19 | 7 and 7 | 13 of 28 | 13.5 | −0.1 | −1.2 |
| ATL | 4 | −13 | 6 and 20 | 9 and 8 | 17 of 33 | 16.0 | +0.1 | −1.4 |
| BAL | 5 (1 tie) | −10 | 5 and 10 | 8 and 13 | 19 of 41 | 20.9 | −0.2 | −1.1 |
| BUF | 13 | −8 | 8 and 14 | 8 and 10 | 15 of 33 | 16.9 | −0.2 | −0.9 |
| CAR | 9 | +11 | 18 and 7 | 10 and 10 | 12 of 30 | 14.6 | −0.2 | +1.2 |
| CHI | 12 | +1 | 15 and 11 | 8 and 11 | 15 of 35 | 17.8 | −0.2 | +0.1 |
| CIN | 10 | +8 | 12 and 8 | 10 and 6 | 13 of 28 | 14.0 | −0.1 | +0.9 |
| CLE | 8 | −1 | 9 and 6 | 8 and 12 | 18 of 42 | 20.7 | −0.3 | −0.1 |
| DAL | 5 | −7 | 6 and 11 | 5 and 7 | 11 of 26 | 12.7 | −0.2 | −0.8 |
| DEN | 11 | +2 | 10 and 10 | 7 and 5 | 17 of 34 | 17.0 | 0.0 | +0.2 |
| DET | 12 | +4 | 11 and 5 | 3 and 5 | 12 of 26 | 13.3 | −0.1 | +0.4 |
| GB | 8 | +6 | 17 and 12 | 10 and 9 | 21 of 40 | 19.7 | +0.1 | +0.6 |
| HOU | 6 | +2 | 8 and 8 | 5 and 3 | 10 of 21 | 9.2 | +0.1 | +0.2 |
| IND | 4 | −17 | 5 and 18 | 6 and 10 | 15 of 28 | 15.0 | 0.0 | −1.8 |
| JAX | 11 | +6 | 17 and 13 | 6 and 4 | 18 of 32 | 15.8 | +0.2 | +0.7 |
| KC | 10 | +7 | 11 and 9 | 9 and 4 | 25 of 34 | 16.9 | +0.8 | +0.8 |
| LA | 8 | −2 | 13 and 15 | 5 and 5 | 9 of 22 | 11.1 | −0.2 | −0.2 |
| LAC | 3 | −6 | 13 and 15 | 8 and 12 | 18 of 40 | 20.2 | −0.2 | −0.7 |
| LV | 6 | +7 | 12 and 10 | 11 and 6 | 20 of 34 | 17.1 | +0.3 | +0.8 |
| MIA | 1 | −3 | 10 and 11 | 3 and 5 | 8 of 20 | 10.1 | −0.2 | −0.3 |
| MIN | 10 | +3 | 15 and 14 | 8 and 6 | 13 of 21 | 11.0 | +0.2 | +0.3 |
| NE | 8 | −7 | 11 and 15 | 7 and 10 | 16 of 32 | 15.9 | 0.0 | −0.8 |
| NO | 5 | −5 | 11 and 13 | 10 and 13 | 15 of 33 | 16.5 | −0.2 | −0.6 |
| NYG | 8 (1 tie) | +1 | 13 and 12 | 8 and 8 | 21 of 40 | 19.5 | +0.1 | +0.1 |
| NYJ | 6 | +5 | 7 and 5 | 12 and 9 | 19 of 40 | 20.2 | −0.1 | +0.6 |
| PHI | 4 | −7 | 5 and 11 | 5 and 6 | 12 of 29 | 14.6 | −0.2 | −0.7 |
| PIT | 8 (1 tie) | +6 | 12 and 13 | 12 and 5 | 22 of 33 | 16.8 | +0.5 | +0.7 |
| SEA | 10 | +4 | 16 and 11 | 6 and 7 | 15 of 32 | 16.8 | −0.1 | +0.4 |
| SF | 13 | +7 | 15 and 9 | 10 and 9 | 17 of 36 | 18.1 | −0.1 | +0.7 |
| TB | 6 | +5 | 21 and 14 | 8 and 10 | 16 of 30 | 14.8 | +0.1 | +0.5 |
| TEN | 3 | −1 | 9 and 7 | 6 and 9 | 15 of 28 | 13.4 | +0.1 | −0.1 |
| WAS | 7 (1 tie) | +13 | 13 and 6 | 12 and 6 | 19 of 31 | 15.9 | +0.3 | +1.4 |

- **How a turnover becomes wins.** An interception moved expected points by 3.8 and a lost fumble by 4.1 (2023 to 2025). About 35.8 points of season point difference went with one more win (34.7 to 37.1; 27 season blocks, optimistic).
- These are averages applied to counts. They carry no range for a single team, and they do not say which games would have ended differently.
- History gives no reason to expect most of such a surplus to repeat. It does not say it will reverse: the wins already happened.

## What could be shown
- Turnovers as counts, with a plain note that they mostly do not repeat.
- The list above, alphabetical, as "wins tied to turnovers above the league rate", if the owner wants it. Current season only, no colours that suggest an order.
- No percentile, z-score, ranking or leader flag for any turnover measure.

## Limits
- "Mostly chance" is about team-seasons as a whole. A small lasting part shows for interceptions and own fumbles. For forced fumbles it is not clear: from 2002 on the range includes zero.
- Chance shares for per-game counts rest on how much a team's games vary, so changes during a season, such as a new quarterback, count as chance.
- Opponents and weather are not adjusted for.
- Schedules, rules and scoring of plays changed over these seasons. Measuring against each season's average handles the level, not every change.
- The average number of plays a game, one constant used to scale the ratings half, is taken over the whole ratings file, later seasons and 2026 included. Production does the same and every version shares it. Its effect was not measured.
- "Detectable" is half the width of the wider main range, not a power calculation.
- The first forecast season, 2003, uses production's simpler formula; no earlier season exists to train on.
- "Without 2020" and "without season 2020" are the same check, listed twice in the rules, so counts of ranges include it twice.
- Points per turnover are averages. A turnover's cost depends on where and when it happens.
- **Ownership of the data.** nflverse shares its files under CC BY 4.0, but its own documentation says the underlying data belong to their respective owners and follow their terms of use. The NFL's terms were not read for this study. That is a question for the owner before anything built on this is published.

## Recommendation to the owner
- Do not rank or flag teams on any turnover measure.
- Keep the ratings as they are. That is the no-change default, not a finding that it is right.
- If a page shows turnover margin, add one sentence saying it mostly does not repeat.

## Overlaps with other studies
- kailot-harris/NFL_analytics#528 (lopsided late plays) changes the same ratings half and scores the same games. It also ended "cannot be told apart". These are two looks at the same data, not independent evidence. Where they meet: both ask how much of a team's record reflects play that repeats, and neither supports changing the ratings.
- kailot-harris/NFL_analytics#535 (January) scores the same production forecasts, playoffs against regular season. The answers do not conflict.
- `rolling_window_study.md` found that fumble recovery and turnover margin do not settle in short windows. This study agrees over half-seasons, on seasons that overlap. `team_reliability_study.md` tested no turnover measure.

## Not checked
- The ridge model, the Elo half and the quarterback adjustments were not built a second time.
- The hand-check read the text in the same nflverse files, not a second source, and one reader did it.
- Whether nflverse's expected-points model was fitted on seasons later than the plays it scores. Every version shares that.
- The 1999 file against a published hash; none is published.
- How the NFL's own scorers marked muffed kicks over the years.
- The live pipeline, the full R suite and the site tests were not run.
- Changes made after the independent review were not reviewed again by that reviewer.

## Reproduce
`Rscript tools/turnover_luck_study.R` from the repo root on a clean tree, with `TLS_DATA_DIR` naming the folder that holds the files listed in the rules JSON and `TLS_EXPORT_DIR` naming a scratch folder (`TLS_N_BOOT` shrinks the resamples for a smoke run). Then `python -I tools/turnover_luck_check.py <scratch folder>` and `Rscript tools/turnover_luck_render.R`. The season files are not in the repo.
