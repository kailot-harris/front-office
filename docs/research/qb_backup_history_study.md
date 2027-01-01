# The live and backtested quarterback-backup rules on 2003 to 2025 (NFL_analytics#490)

Skill: stat-study v1.3. Source commit: `8d920f31c358d27c1dfbe37b87a28a88201029f0`. Rules commit: `2d1fd316`. Script: `tools/qb_backup_history_study.R`.
Base: `main` as it was at the source commit, plus the 2026 study of the same issue (`qb_backup_rule_study.md`), which is on the same branch. That study's known errors in listed starters carry over.
Rules: `qb_backup_history_rules.md` and `.json`, committed before any score of the live rule on these seasons but **not before the code**: rules and code are one commit (`2d1fd316`, 2026-12-26 09:23; first results `d5e1059b`, 09:40). The branch was first pushed on 2026-12-31, after all of this, so that order rests on local commit dates. One amendment, after all results and the independent review had been seen. It applies the skill's rounding rule to the interval counts and adds exploratory comparisons on depth charts.
Research only: nothing here changes the pipeline, the site or the forecast ledger.

**After this study** (2026-12-27): the owner accepted the recommendation, and NFL_analytics#496 (`d373b216`) aligned the live rule with the backtested one, for consistency, not for a gain in accuracy. "The live rule" below means the rule in use until then. The scores were not computed again.

## Answer
Over 5,953 games of 2003 to 2025 the live rule and the backtested rule **cannot be told apart (checks disagree)** (upper bound for both). The live rule scored a Brier of 0.2203, the backtested rule 0.2197; lower is better. The difference is +0.0006 (95% interval -0.0001 to +0.0014 over 396 season-week blocks; -0.0006 to +0.0019 over 736 team-season blocks). 2,309 games had a different forecast. The detectable size is about 0.0013; the smallest difference that matters is 0.0002.

"Checks disagree" means that 1 of 52 pre-set intervals leaves out zero (2022 left out, season-week blocks), on the side of the backtested rule. The comparison is not blind: the 1.6 points were chosen on these seasons under the backtested rule.

Against no adjustment at all, the backtested rule with listed starters scores **better** in every pre-set check (-0.0017, upper bound, not blind). On the depth charts the production harness has, that is not shown (see Exploratory). The live rule cannot be told apart (checks disagree) from no adjustment.

## Question
Had the live rule been used in 2003 to 2025, would the forecasts have scored differently from the same forecasts under the backtested rule? Unit: a game. Population: completed regular-season games.

- **Live rule**: this week's starter differs from the most common starter of the team's previous season. The comparison stays the same all season.
- **Backtested rule** (`compute_qb_backup_flags()`, unchanged): this week's starter differs from the most common starter of the team's earlier weeks this season; last season is used only when there are none.
- Under both, 1.6 points move against the flagged team; if both teams are flagged the adjustment cancels. Ties for most common go to the lowest player id. In week one the rules are the same.

Primary comparison: Brier, live minus backtested. Secondary: log loss for the pair, each rule against no adjustment, and the pair again with each rule's own points. Blocks: season-week and team-season. Checks: all games; ties for most common broken the other way; only the games the production harness scores; each season left out in turn. Every check is crossed with both block types.

## Data
Read-only copies of pipeline caches already on this machine, with sizes and hashes in `qb_backup_history_rules.json`; the script stops if one differs. Nothing was downloaded for this part.

- 5,967 completed regular-season games; 14 ties left out of scoring; 5,953 scored. 0 lacked a rating.
- 669 of the scored games were missing from the production harness at the source commit, all through the club codes of NFL_analytics#488. Clubs that moved carry today's codes here.
- Starters are the ones listed in the schedule cache, for both rules, as depth charts before 2025 are not on disk. The game's own starter is certain only at kickoff, so every score is an **upper bound**.
- Scores known before the rules: the backtested rule's, on most of these games (`known_scores` in the JSON). None of the live rule on these seasons.

## Method
Production's formula, walk-forward: half ridge margin, half Elo margin, no fatigue term. Each season's ridge fit uses earlier seasons only, and ratings use earlier games only. In 2003, the first season, there are no earlier seasons to fit on and the engine falls back to its fixed blend. The quarterback points are then added and the margin turned into a probability. Intervals: 95% block bootstrap, 2,000 resamples, seed 490; team-season blocks weight a game by the product of its two teams' draws.

For the own-points comparison, each season's points are the ones with the lowest Brier on earlier seasons only, scored on 2009 to 2025 (4,418 games).

## Verification
- **The harness is reproduced first.** With the codes as in the file and the harness's own flags, this code gives a Brier of 0.222289 on 5,548 games; the harness gives 0.222289. Largest gap in one probability: 0.000038. **This checks a slightly different margin from the scored one.** To match the harness it uses its mean of plays over all seasons in the file, and club codes as in the file. The scored margin uses the 2002 mean, so that no scored season feeds it, and one code per club across moves.
- **Second derivation** (`tools/qb_backup_history_second.py`, Python, its own code): 25 figures compared, 0 differ. It rebuilds the starters, both rules' flags, the scores, the differences and the shortfall points. Its bootstrap (4,000 resamples, other random numbers) gives -0.0001 to +0.0014 and -0.0006 to +0.0019 for the primary difference. Own points agree within 0.024 in all 34 fits. **Shared**: the unadjusted margin of each game is read from the study's own table, so the harness reproduction above, on that slightly different margin, is the only check on it.
- **Hand-check** (`qb_backup_history_handcheck.csv`): 60 games drawn at random, 30 from before 2025 and 30 from 2025, all read. Rule wrongly applied: 0 of 120 team sides. Results wrong: 0 noticed. The reader doubts the listed starter on 1 side and last season's list behind 3 live flags, from memory and not from a file. The reader is the session that wrote the study.
- **Look-ahead**: `tests/test_qb_backup_history.R` changes later seasons' results and starters and shows earlier forecasts, flags and fitted points unchanged. The one function that fits points stops on rows from the season being scored.
- **Checks shown failing once**: the second derivation caught 4 of 4 planted errors; `tests/test_qb_backup_history_render.R` does the same for the render check.
- **Independent review**: `qb_backup_history_review.md`.
- **Fabrication guard** (`check_fabrication_idioms.mjs`, aggregator repo): no violation, empty allow-list. Scanned, as copies under names the guard selects: the functions file and the study, export and render scripts. The Python script and the tests are not scanned.

## Data quality
- **The schedule cache lists the wrong starter in some games**, and the live rule carries such an error through a whole following season. Example: for 2024 it lists Andy Dalton as Carolina's starter in 9 games and Bryce Young in 8, so the live rule flags Carolina in all 17 games of 2025. The list has Dalton in week ten; a [news report](https://abc7ny.com/post/panthers-bryce-young-start-qb-giants-germany/15518695/) named Young for that game. It lists Marcus Mariota for 5 Washington games in 2024; [nfl.com](https://www.nfl.com/news/commanders-qb-jayden-daniels-knee-ruled-out-for-sunday-vs-raiders-marcus-mariota-to-start) says Jayden Daniels started the first 19 games of his career, which covers them all.
- No second source of starters for these seasons is on disk, so the number of such errors is not known and none was corrected. In 2026 the listed starter differs from the first quarterback in play-by-play in 15 of 452 team-games, and from the last depth chart in 35 of 452.
- **The backtested rule scores lower (closer) with listed starters than with depth charts here.** On 5,013 games of 2003 to 2024 where the harness has depth charts, the two sources give the same adjustment in 3,874. The rule on charts minus the rule on listed starters is +0.0012 Brier (+0.0007 to +0.0018; +0.0002 to +0.0022; descriptive). The live rule on charts could not be scored, so it is not known whether it loses as much.
- The pipeline finds last season's usual starter by counting daily chart rows; here games started are counted. For 2025 the two agree for 31 of 32 teams.
- Starters missing from the schedule: 0 team-games. Such a side gets no flag.

## Findings

### The versions side by side
5,953 games, 396 season-week and 736 team-season blocks. Lower is better. All upper bounds.

| Version | Games adjusted | Brier | 95% interval, season-week blocks | 95% interval, team-season blocks | Log loss | Season-week blocks | Team-season blocks |
|---|---|---|---|---|---|---|---|
| Live rule | 2,854 of 5,953 (48%) | 0.2203 | 0.2162 to 0.2241 | 0.2132 to 0.2277 | 0.6308 | 0.6216 to 0.6394 | 0.6151 to 0.6471 |
| Backtested rule | 1,790 of 5,953 (30%) | 0.2197 | 0.2158 to 0.2235 | 0.2126 to 0.2270 | 0.6295 | 0.6205 to 0.6382 | 0.6138 to 0.6457 |
| No adjustment | 0 of 5,953 (0%) | 0.2214 | 0.2175 to 0.2250 | 0.2143 to 0.2284 | 0.6332 | 0.6246 to 0.6415 | 0.6179 to 0.6487 |

| Difference (negative favours the first) | Score | Difference | Season-week blocks | Team-season blocks | Detectable size | Intervals without zero | Verdict |
|---|---|---|---|---|---|---|---|
| Live minus backtested (Brier is primary) | Brier | +0.0006 | -0.0001 to +0.0014 | -0.0006 to +0.0019 | 0.0013 | 1 of 52 | cannot be told apart (checks disagree) |
| Live minus backtested (Brier is primary) | log loss | +0.0013 | -0.0003 to +0.0029 | -0.0014 to +0.0042 | 0.0028 | 2 of 52 | cannot be told apart (checks disagree) |
| Live minus backtested, each with its own points, 2009 to 2025 | Brier | +0.0009 | -0.0003 to +0.0022 | -0.0010 to +0.0029 | 0.0020 | 0 of 40 | cannot be told apart |
| Live minus backtested, each with its own points, 2009 to 2025 | log loss | +0.0018 | -0.0008 to +0.0047 | -0.0027 to +0.0064 | 0.0046 | 0 of 40 | cannot be told apart |
| Live minus no adjustment | Brier | -0.0011 | -0.0018 to -0.0003 | -0.0024 to +0.0003 | 0.0014 | 26 of 52 | cannot be told apart (checks disagree) |
| Live minus no adjustment | log loss | -0.0025 | -0.0042 to -0.0007 | -0.0054 to +0.0006 | 0.0030 | 26 of 52 | cannot be told apart (checks disagree) |
| Backtested minus no adjustment | Brier | -0.0017 | -0.0023 to -0.0011 | -0.0027 to -0.0007 | 0.0010 | 52 of 52 | better |
| Backtested minus no adjustment | log loss | -0.0038 | -0.0051 to -0.0024 | -0.0061 to -0.0015 | 0.0023 | 52 of 52 | better |

- With ties for most common starter broken the other way the primary difference is +0.0002; on the harness's games alone +0.0004; with one season left out it runs from +0.0004 to +0.0008. The live rule had the lower Brier in 9 of 23 seasons (`qb_backup_history_seasons.csv`).
- The live rule against no adjustment depends on the block type: every season-week interval leaves out zero and every team-season interval contains it, for both scores.
- About 243,541 games would be needed before the interval narrows to plus or minus 0.0002. More seasons will not settle this. The 2026 study's figure (about 51,000) comes from another formula: it treats games as independent and uses the standard deviation of single-game differences, while this one uses the widest block interval, which counts games in a block as related. The two are not comparable.
- **Own points**: over all seasons the lowest Brier is at 1.67 points for the live rule and 3.07 for the backtested one. The present 1.6 is near the first and well below the second. This is descriptive, on listed starters, and no reason to change the number.

### How far flagged teams fell short (descriptive)
| Who flags the team | Team-games | Points short of the unadjusted forecast | Season-week blocks | Team-season blocks |
|---|---|---|---|---|
| Both rules | 2,017 | 2.81 | 2.12 to 3.50 | 1.68 to 4.02 |
| Live rule only | 2,929 | 0.27 | -0.29 to 0.85 | -0.83 to 1.33 |
| Backtested rule only | 235 | 0.38 | -1.46 to 2.10 | -2.44 to 3.37 |

Teams flagged by both rules fell well short of the unadjusted forecast. For teams flagged by the live rule alone the interval contains zero. The backtested-only group is small.

### By part of the season (descriptive)
| Part of the season | Games | Team sides flagged: live / backtested / both | Forecasts that differ | Live minus backtested, Brier | Season-week blocks | Team-season blocks |
|---|---|---|---|---|---|---|
| Week one | 364 | 228 / 228 / 228 | 0 | zero by design | | |
| Weeks two to six | 1,717 | 1,233 / 355 / 298 | 697 | +0.0007 | -0.0009 to +0.0022 | -0.0018 to +0.0032 |
| Weeks seven to twelve | 1,973 | 1,663 / 731 / 651 | 805 | +0.0005 | -0.0007 to +0.0016 | -0.0017 to +0.0027 |
| Week thirteen on | 1,899 | 1,822 / 938 / 840 | 807 | +0.0008 | -0.0006 to +0.0021 | -0.0014 to +0.0030 |

### Calibration
| Home forecast | Live: games, won, forecast | Backtested | No adjustment |
|---|---|---|---|
| 0 to 20% | 81, 22.2%, 16.2% | 76, 19.7%, 16.5% | 51, 25.5%, 16.4% |
| 20 to 40% | 914, 32.3%, 32.2% | 874, 32.3%, 32.4% | 828, 31.2%, 32.6% |
| 40 to 60% | 2,364, 49.8%, 50.6% | 2,419, 49.3%, 50.7% | 2,514, 49.6%, 50.9% |
| 60 to 80% | 2,155, 68.0%, 68.9% | 2,172, 68.8%, 68.7% | 2,209, 68.7%, 68.5% |
| 80 to 100% | 439, 86.3%, 84.9% | 412, 85.2%, 84.7% | 351, 85.5%, 84.3% |
| All | 5,953, 56.0%, 56.5% | 5,953, 56.0%, 56.5% | 5,953, 56.0%, 56.6% |

### Exploratory (added after the results were seen)
On the 5,013 games with depth charts in the harness, Brier, season-week then team-season intervals:
- Backtested rule on depth charts minus no adjustment: -0.0004 (-0.0010 to +0.0002; -0.0015 to +0.0006).
- Backtested rule on listed starters minus no adjustment, same games: -0.0016 (-0.0023 to -0.0010; -0.0028 to -0.0006).
- Live rule on listed starters minus backtested rule on depth charts: -0.0007 (-0.0015 to +0.0003; -0.0022 to +0.0009). This mixes two sources, so it does not compare the rules.

**Labels before the amendment**: the code first tested unrounded interval ends. The primary Brier then had two intervals without zero, with 2025 left out as the second, and the same verdict. Own points, Brier, had one, and was labelled "cannot be told apart (checks disagree)". No score or interval changed.

## What could be shown
Nothing on the site. This is a model question.

**Recommendation: align the live rule with the backtested one, for consistency, with no claim about accuracy.** The rules file fixed this for a "cannot be told apart" result before any score of the live rule on 2003 to 2025 was seen.
- The published adjustment would then follow the definition the 1.6 points were derived under. With listed starters that definition scores better than no adjustment. On the harness's depth charts, which are closer to what the pipeline reads, that is not shown.
- Keeping the live rule is not shown to be wrong. The scores do not decide between the two. Dropping the adjustment, or waiting for a backtest on depth charts, is not ruled out either.
- Two related faults have been fixed since: NFL_analytics#489 (the starter table could not read the new depth-chart format) and NFL_analytics#491 (a failed chart load removed the adjustment without a warning).
- The number of points should stay as it is until it is studied on its own.
- An optional further step is the same backtest on depth charts for 2001 to 2024 (nflverse, about 9 MB, not approved and not fetched). It would remove the listed-starter errors, but the interval would stay about as wide.

## Limits
- Upper bound: the game's own starter is taken as known. Both rules gain from that, not necessarily equally.
- Not blind: the points were chosen on these seasons under the backtested rule. The own-points comparison removes the advantage in the number of points; it cannot tell the rules apart either. The margin sigma and the Elo constant were also chosen with these seasons in view, and are the same for both rules.
- "Checks disagree" rests on one interval whose near end is close to the rounding limit. With other random seeds it can round to zero, and the label would then be plain "cannot be told apart". The conclusion is the same.
- About two thirds of the measured difference depends on how ties for most common starter are broken, which is arbitrary.
- Listed starters contain errors of unknown number, and they may not affect both rules equally.
- Regular season only. No fatigue term.
- Production code has changed since the source commit: among other things, neutral sites have no home term and clubs that moved keep their games in the harness (NFL_analytics#499). The scores here are those of the older code, and how they would change was not measured.

## Not checked
- The live rule on depth charts before 2026.
- How many listed starters are wrong in 2002 to 2025, and what the scores would be with them corrected.
- The two public pages above beyond the search summary of each.
- The unadjusted margins by a second code path, beyond reproducing the harness with its own mean of plays and club codes.
- Hand-check by a second person.

## Reproduce
From the repo root, with the listed files in one folder:
`QBR_DATA=<folder> Rscript tools/qb_backup_history_study.R`, then `Rscript tools/qb_backup_history_export.R <folder>`, `python tools/qb_backup_history_second.py <folder>`, `Rscript tools/qb_backup_history_render.R`.
`QBR_N_BOOT` shrinks the resamples for a smoke run.
Run the study script from the source commit named at the top. On later code its first step, reproducing the harness's score, may stop it, as the harness has changed.
