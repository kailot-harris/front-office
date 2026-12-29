# Independent review: playoff games in the power ratings (kailot-harris/NFL_analytics#517)

Done 2026-12-28 by a separate agent that did not write the study. It wrote its own Python from the per-game file and imported none of the study's code. **It found no wrong figure and the verdict holds.** It did find prose that was wrong or unclear; each point was fixed.

## Result table

| Figure | Review | Study | Agree |
|---|---|---|---|
| Games rated / ties / scored | 6,232 / 14 / 6,218 | same | yes |
| Regular season / postseason / weeks 1 to 4 | 5,953 / 265 / 1,429 | same | yes |
| All games, Brier: today's rule, regular season only | 0.220871, 0.220809 | same | yes |
| All games, Brier difference, home-club season blocks | −0.000062 (−0.00069 to 0.00055) | −0.00006 (−0.00069 to 0.00055) | yes |
| Regular season, Brier difference | −0.000183 (−0.00080 to 0.00040) | −0.00018 (−0.00079 to 0.00039) | yes, resampling noise |
| Postseason, Brier difference | 0.002649 (−0.00268 to 0.00803) | 0.00265 (−0.00284 to 0.00813) | yes, resampling noise |
| Weeks 1 to 4, Brier difference | 0.000051 (−0.00179 to 0.00184) | 0.00005 (−0.00173 to 0.00190) | yes, resampling noise |
| All 600 ranges contain zero | yes | yes | yes |
| Correct picks, all games | 4,002 and 3,991 | same | yes |
| Verdicts and "too few" marks, all 8 comparisons | same | same | yes |
| Playoff games with a quarterback adjustment | 15, all wild card | same | yes |

Log loss, detectable sizes, calibration, the ten-group table and the exploratory table also agree. The largest gap in any range end was 8.5% of that range's width. The review also ran the study's tests, its second derivation and the render check (all passed), and matched every input file's size and md5 to the rules.

## Findings and what was done

| Finding | Done |
|---|---|
| The write-up said the sign of the all-games difference depends on one season; leaving out any of five turns it positive | Fixed, now worked out by the render script |
| "Nothing was refitted" was wrong: the ridge half is refitted for each season and variant | Fixed |
| The simpler formula used for all of 2003 was not in Method | Added |
| "Could detect" overstated a half-width | Reworded |
| "Every figure comes from the results JSON" was not true of a few | Reworded |
| The backup flag is a depth-chart listing, not who played; some playoff listings look out of date | Said in Data quality, Limits and Not checked |
| The 2003 Tampa Bay at Philadelphia explanation was partial | Extended |
| Two block choices are the same for the postseason and weeks 1 to 4; code names; "whole range" of weights rested on four; "years" had no figure | Reworded |
| No pull request text was rendered | Open: this work stops at a local branch |

Against the rules, the review found no look-ahead and one departure: the quarterback adjustment on 15 playoff games, which the write-up reports.

## Words ruled on

- "better": allowed. It defines the score, states the question or gives the sign convention; it is never a result.
- "between" (in-between weights): allowed.
- No causal claim, no betting term, and none of the words barred beside "cannot be told apart".

## Not checked by the review

- The full study was not run again, and the fold-seed figures were not recomputed.
- The ratings were not rebuilt independently; the review ran the study's own second derivation, which takes the ridge penalty, the quarterback shift and today's-rule forecasts from the study.
- The data files were not compared with the nflverse originals, and who started the adjusted playoff games was not looked up.
- The full R and site test suites were not run. The fixes above were made after the review and were not reviewed again.
