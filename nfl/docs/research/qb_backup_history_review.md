# Independent review of the 2003 to 2025 quarterback-backup backtest (NFL_analytics#490)

Reviewer: a separate Claude agent that did not write the study, working from the exported games with its own code. It reviewed the files
committed as `d5e1059b`, including the changed 2026 study. Its report follows the responses. A second independent review (2026-12-31, another Claude agent) read the corrections, the merged-in changes and the combined PR body at `745936f2`; see "Second review" at the end of `qb_backup_history_review.md`.

## Responses
| Finding | Response |
|---|---|
| 1. Better than no adjustment only with listed starters | Fixed: comparison added to the study script (Amendment 1, exploratory) and the second derivation; stated in the Answer, the recommendation and the PR body |
| 2. Interval ends that round to zero | Fixed in the study script (Amendment 1); old and new labels are in the write-up |
| 3. "Before any score was seen" | Fixed |
| 4. Tie rule | Fixed: added to Limits |
| 5. Own-points claim too strong | Fixed |
| 6. Live against no adjustment depends on the block type | Fixed: stated |
| 7. "Agreed beforehand" in the 2026 study | Fixed |
| 8. Real-chart result missing from the 2026 Answer | Fixed |
| 9. Contradiction about the download | Fixed |
| 10. "Mostly" the club codes | Fixed: all |
| 11. Rate of wrong listed starters | Fixed: both counts given in both write-ups |
| 12. Missing review file | This file |
| 13. Shared verdict function | Not changed; the rounding is applied in the 2003 to 2025 script. No interval end in the 2026 results rounds to zero |

## The report
### Independent review: quarterback-backup history study (A) and the changed 2026 study (B), NFL_analytics#490

Scripts: `r1.py`, `r2.py` (own code, seeds 12 and 1 to 3). Nothing in the worktree was edited. R was not run.
A = `docs/research/qb_backup_history_study.md`; B = `docs/research/qb_backup_rule_study.md`.

**Outcome.** Every point figure I recomputed matches. The primary verdict stands. "Align for consistency, no accuracy claim" survives as a convention, but one of its supporting reasons does not hold on the depth charts the pipeline uses (finding 1), and one secondary verdict label is wrong (finding 2).

## Findings

### Must fix
**1. A, "What could be shown": "only that definition scores better than no adjustment here" (and the "Answer" sentence "the backtested rule scores **better** in every pre-set check").**
True only with listed starters. The pipeline would use depth charts. From the harness's own chart adjustments (exploratory, my calculation, 5,013 games of 2003 to 2024, at 1.6 points):
- Backtested rule on charts minus none: -0.0004 (-0.0010 to +0.0002 season-week; -0.0013 to +0.0006 team-season). Both contain zero.
- Backtested rule on listed starters minus none, same games: -0.0016 (-0.0023 to -0.0010; -0.0027 to -0.0005).
- Live rule on listed starters minus backtested rule on charts: -0.0007 (-0.0016 to +0.0002; -0.0022 to +0.0009). The sign is opposite to the primary. The sources differ, so it is no evidence for the live rule.

A reports the +0.0012 loss from charts under "Data quality" but never carries it to the recommendation.
Suggested: "The published adjustment would then follow the definition the 1.6 points were derived under. With listed starters that definition scores better than no adjustment; on the harness's depth charts, which are closer to what the pipeline reads, that is not shown (-0.0004, -0.0010 to +0.0002 and -0.0013 to +0.0006; exploratory)." Add "with listed starters" to the Answer sentence. Compute the figure in the study script so it is rendered, and label it as added after the results were seen.

**2. A and its PR body, own-points Brier row: "1 of 40 | cannot be told apart (checks disagree)"; Answer: "2 of 52 pre-set intervals leave out zero (2022, 2025 left out, season-week blocks)".**
SKILL.md section 11: an endpoint that rounds to 0 at the shown precision touches zero. `qbr_verdict()` and `judge()` test unrounded ends. At the four decimals shown:
- Own points, Brier, without 2022: near end 0.000029, shown 0.0000. The count becomes 0 of 40 and the verdict "cannot be told apart".
- Primary Brier, without 2025: near end 0.000035, shown 0.0000. The count becomes 1 of 52 (2022 only). The verdict does not change. It is also within bootstrap noise: my runs gave -0.000011, -0.000004, +0.000012 and +0.000023.
- All other rows keep their counts, including log loss at 2 of 52.

Suggested: apply the rounding rule in the verdict code; record the old and new labels in an amendment, since results have been seen; then drop "no amendments" from the A header. Answer: "1 of 52 pre-set intervals leaves out zero (2022 left out, season-week blocks), on the side of the backtested rule".

**3. A, recommendation: "This was agreed for a 'cannot be told apart' result before any score was seen." PR body A: "Agreed for this result before any score was seen."**
Untrue as written. `known_scores` lists the backtested rule's scores on most of these games and all 2026 results.
Suggested: "The rules file fixed this for a 'cannot be told apart' result before any score of the live rule on 2003 to 2025 was seen."

### Should fix
**4. A, Findings: the tie rule moves the primary a lot, and this is not said.** Breaking ties the other way cuts the difference from +0.0006 to +0.0002 (0.000184, below the 0.0002 that matters). The figure is given, not its meaning. The adjustment changes in 117 games for the live rule and 223 for the backtested one. Suggested, under Limits: "About two thirds of the measured difference depends on how ties for most common starter are broken, which is arbitrary."

**5. A, Limits: "The own-points comparison removes that advantage and gives the same answer."** Too strong. It removes the advantage in the number of points only. Sigma 12.6 and the Elo constant were also set with these seasons in view (`config.R`), though both rules share them. After finding 2 the Brier label also differs from the primary's. Suggested: "The own-points comparison removes the advantage in the number of points; it cannot tell the rules apart either. Sigma and the Elo constant were also chosen with these seasons in view and are the same for both rules."

**6. A, live rule against no adjustment: "checks disagree" hides a clean split.** In both scores all 26 season-week intervals leave out zero and all 26 team-season intervals contain it. Suggested: "Every season-week interval favours the live rule and every team-season interval contains zero, so the verdict depends on the block type."

**7. B, recommendation: "agreed beforehand to align if the rules still could not be told apart".** The first version recommended agreeing this; it did not record an agreement. It also called aligning at once "an equally supported choice", now dropped. Suggested: "The first version recommended a backtest of the live rule first, and aligning if the rules still could not be told apart. The rules of that backtest fixed this before the live rule was scored."

**8. B, Answer: the real-chart result is missing.** It is the closest version to what aligning would produce, yet it appears only under Exploratory and in the PR body. Suggested: "On this season's real depth charts (exploratory) the difference is +0.0002 Brier, and log loss has the opposite sign."

**9. B, Data: "All files are read-only copies of pipeline caches on this machine; ... One file was downloaded".** The two sentences contradict each other. Suggested: "All files but one are read-only copies of pipeline caches on this machine. The exception is this season's depth charts, downloaded with the owner's approval (below)."

### Notes
**10. A, Data: "669 ... missing from the production harness, mostly through the club codes".** All 669 involve OAK, SD or STL. Use "all of them games of clubs whose code changed (NFL_analytics#488)".

**11. A, Data quality: "In the 2026 study they were found in a few percent of team-games."** Supported for play-by-play (15 of 452, 3%). Against the 2026 charts, `chart_2026.listed_starter_differs` is 35 of 452 (8%), which neither write-up mentions; a chart can be the wrong side. Give both counts.

**12. A cites `qb_backup_history_review.md`, which does not exist yet.** Commit it before the write-up is final.

**13. `qbr_verdict()` is shared with B.** If it is changed for finding 2, re-check B's labels; I did not.

## Trying to disprove the recommendation
- The scores do not contradict it: no pre-set primary interval favours the live rule.
- They do not support it either. The estimate shrinks to +0.0002 under the other tie rule, and the live rule has the lower Brier in 9 of 23 seasons, including 2022, 2023 and 2025.
- The strongest objection is finding 1. On charts the backtested rule is not shown to beat no adjustment, so "the tested one" means "the one the points were derived under", not "the one shown to help".
- Making no adjustment, or waiting for the chart backtest, is therefore not ruled out. The write-up should say so. With that added, I would keep the recommendation.

## Code reading
- **Starters and ties**: the previous-season logic is right. 2003 needs the 2002 starters, which are not in the games CSV; I took them from `x_hist_sch.csv`. Tied games are left out of scoring but count as starts, for both rules.
- **Relocation**: codes are mapped before both ratings and starters. 32 clubs are enforced.
- **Own points**: each season is fitted on earlier seasons only, and the fitting function stops on later rows.
- **Look-ahead**: none found in the study code. The harness step uses an all-seasons mean of plays, as a reproduction only; the scored run uses 2002.
- **Checks x blocks**: match the rules file: 26 x 2 = 52, and 20 x 2 = 40 for own points.
- **Verdict phrases**: follow section 11 except for the rounding in finding 2. "Better" for backtested minus none holds in all 52, nearest end -0.00035 Brier, beyond 0.0002.
- **Words**: a search of the four rendered files for 15 banned or doubtful words found none.

## Recomputed figures
| Figure | Published | Mine |
|---|---|---|
| Games / ties / scored | 5,967 / 14 / 5,953 | same |
| Flags differing from the CSV (four columns) | - | 0 |
| Blocks, season-week / team-season | 396 / 736 | same |
| Brier: live / backtested / none | 0.2203 / 0.2197 / 0.2214 | 0.220288 / 0.219680 / 0.221365 |
| Log loss: live / backtested / none | 0.6308 / 0.6295 / 0.6332 | 0.630781 / 0.629454 / 0.633234 |
| Games adjusted, live / backtested | 2,854 / 1,790 | same |
| Forecasts that differ | 2,309 | 2,309 |
| Primary, Brier | +0.0006 | +0.000608 |
| Season-week interval | -0.0001 to +0.0014 | -0.0001 to +0.0014 |
| Team-season interval | -0.0006 to +0.0019 | -0.0006 to +0.0019 |
| Primary, log loss | +0.0013 | +0.001326 |
| Ties reversed / harness games | +0.0002 / +0.0004 | +0.000184 / +0.000417 |
| Without 2022, season-week | 0.000101 to 0.001549 (JSON) | 0.000055 to 0.001493 |
| Without 2022, team-season | -0.000441 to 0.002111 (JSON) | -0.000476 to 0.002045 |
| Without 2025, season-week | 0.000035 to 0.001515 (JSON) | -0.000011 to 0.001488 |
| Without 2025, team-season | -0.000480 to 0.002038 (JSON) | -0.000568 to 0.002128 |
| One season out, range | +0.0004 to +0.0008 | same |
| Seasons with live lower | 9 of 23 | 9 of 23 |
| Live minus none | -0.0011 (-0.0018 to -0.0003; -0.0024 to +0.0003) | -0.0011 (-0.0019 to -0.0003; -0.0023 to +0.0003) |
| Backtested minus none | -0.0017 (-0.0023 to -0.0011; -0.0027 to -0.0007) | -0.0017 (-0.0023 to -0.0011; -0.0028 to -0.0006) |
| Own points: difference / fits over all seasons | +0.0009 / 1.67, 3.07 | +0.000883 / 1.673, 3.073 |
| Shortfall: both / live only / backtested only | 2.81 / 0.27 / 0.38 | 2.808 / 0.273 / 0.379 |
| Team-games behind them | 2,017 / 2,929 / 235 | same |
| Parts of the season: all counts and differences | as published | same (intervals within 0.0003) |
| Calibration: all 15 cells | as published | same |
| Charts minus listed, 5,013 games | +0.0012 | +0.001222 |
| B, chart version: Brier / log loss | 0.2073 / 0.5980 | 0.207295 / 0.597986 |
| B, chart version: moved / differ from as made | 34 / 11 | same |
| B, as made: Brier / log loss | 0.2075 / 0.5974 | 0.207523 / 0.597441 |

## Not checked
- The unadjusted margins (`base`), the ratings and Elo: read from the study's CSV.
- The R scripts, tests, render `--check` and fabrication guard: not run.
- That the CSV exports match the RDS files, and the md5 values.
- Intervals for log loss, own points, shortfalls, single versions and B; the left-out seasons other than 2022 and 2025.
- B's chart flags against the raw 2026 charts: I scored the flags in its CSV. That CSV omits the tied game, so the 154-side counts were not re-derived.
- The hand-check verdicts, the public pages, and the depth-chart file size.
- What the author had seen before the rules commit, beyond the commit order and file times, which fit the account.

# Second review (2026-12-31)

Reviewer: a separate Claude agent that did not write the study or the first review. It read the corrections made to both studies after the
first reviews, the text changes and the renderer at `745936f2`. This is a summary, not its full report. No "must fix" finding.

It recomputed the scores, differences, adjusted-game counts and primary intervals of both studies with its own code, and all agree with the
published figures within resampling noise. Its own renderer gave the same three files. It found every first-review response carried out.

| Finding | Response |
|---|---|
| 1. PR body says "better" without the size | Fixed |
| 2. PR body gives the depth-chart figure without its games and intervals | Fixed |
| 3. "Checks disagree" rests on one interval near the rounding limit; one of five other seeds changes the label, not the conclusion | Added to Limits |
| 4. A change to some study files alone did not start the render tests in CI | Fixed: the tests name the files they read; PR body reworded |
| 5. The 2026 render check no longer covers a PR body | Kept: the history check covers the combined body, and its test plants an error in the 2026 results |
| 6. PR body credits the results JSON for counts that come from the other JSON files | Fixed |
| 7. Review headers out of date | Fixed |

Not checked by this review: the R scripts and tests, the depth-chart figure against no adjustment, the live flags of 2003, and the intervals
of the smaller comparisons.

# Pull request review (2026-12-31)

Review of kailot-harris/NFL_analytics#566 at `c54606b8`, arranged by the session that started this study. Result: approve with text fixes,
no "must fix". No rule, result or verdict changed.

| Finding | Response |
|---|---|
| 1. The 2026 hand-check read 30 of 77 games; the chart and play-by-play versions have none of their own | The other 47 were read, by the study's own session, after the review. Backtested flag wrong: 2 of 60 team sides became 5 of 154. Live flag missed a replacement: 2 of 60 became 6 of 154. Results wrong: none. The second part is listed under "Not checked" |
| 2. Rules and code landed in one commit; commit order rests on local dates | Stated in the history write-up |
| 3. The harness reproduction checks a slightly different margin from the scored one | Stated, with the reason for 2002 |
| 4. PR body: three differences without intervals; two "games needed" formulas | Intervals added; the formulas are explained in the PR body and both write-ups |
| 5. Wording: "flatter", "The cause is" | Reworded to what was measured and what the issue describes |
| 6. No source for the snap counts | Added to the hand-check CSV, the 2026 write-up and its review |
| 7. Column names in `tests/test_qb_backup_history.R` that a production function reads | Left as is; the owner has been asked |
