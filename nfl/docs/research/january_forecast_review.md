# Independent review of the playoff forecast study (kailot-harris/NFL_analytics#535)

Reviewer: a separate agent that did not write the study. It wrote its own Python from the per-game file and the
schedule, and read the code, the history and both texts at commit `18fcd140`. This page is the study author's summary
of its report. Changes made afterwards were not reviewed again by that reviewer.

**Result: no wrong figure. The primary answer holds.** One secondary verdict depends on the random numbers, and
several sentences needed changing.

## Recomputed
| Item | Reviewer | Study | Agree |
|---|---|---|---|
| Rated, ties, regular, playoff games | 6,232, 14, 5,953, 265 | same | yes |
| Brier, playoff and regular | 0.22274, 0.22079 | same | yes |
| Log loss, playoff and regular | 0.63615, 0.63193 | same | yes |
| Correct picks, playoff and regular | 174, 3,828 | same | yes |
| Primary difference, Brier | 0.00195 (−0.0136 to 0.0181; 736 home-club season blocks) | 0.00195 (−0.0142 to 0.0193) | yes |
| Coin flip, Brier | −0.02726 (−0.0417 to −0.0122; 187 blocks) | −0.02726 (−0.0418 to −0.0117) | yes |
| Home record, Brier | −0.01535 (−0.0273 to −0.0031; 187 blocks) | −0.01535 (−0.0269 to −0.0028) | yes |
| Home record, log loss | −0.03304 (−0.0584 to −0.0069; 187 blocks) | −0.03304 (−0.0578 to −0.0062) | figure yes, verdict no (finding 1) |
| Better seed, Brier | −0.01631 (−0.0307 to −0.0023; 187 blocks) | −0.01631 (−0.0304 to −0.0022) | yes |
| Calibration slope, playoff | 1.162 (0.67 to 1.73) | 1.16 (0.68 to 1.73) | yes |
| Calibration slope, regular | 0.996 (0.91 to 1.08) | 1.00 (0.91 to 1.09) | yes |

All nine comparisons were run over every check and block choice; no range end differed by more than 5.9% of the
range's width. It found no look-ahead, no wrong population, and that the rules commit comes before the code and results.

## Findings and what was done
| # | Finding | Done |
|---|---|---|
| 1 | The home-record log loss verdict hangs on one range of 78. In the reviewer's run none touched zero, which would read "better, by less than the difference that matters". | Verdict kept, as the pre-set rule and seed gave it. The write-up now says so. |
| 1b | Home record, Brier: only "without 2005" clearly touches zero; the 2016 and 2025 ranges are too close to call. | No change; the verdict is the same either way. |
| 2 | "May say" table: "too few to judge playoff accuracy on its own" contradicted the row above it. | Now "too few to compare with the regular season". |
| 3 | The coin-flip row did not say backtest. | Added, with "a low bar". |
| 4 | Calibration was not answered up front; calibration differences and regular-season baseline scores were missing. | All added. |
| 5 | "Every figure agrees" claimed too much: detectable sizes were checked from the study's own ranges, and some figures were not compared. | Sentence narrowed, gaps listed. |
| 6 | "Miss most quarterback changes" had no support here. | Now "may miss". |
| 7 | The cause of the 15 quarterback adjustments was not stated. | Added. |
| 8 | The daily grading reads quarterbacks another way for 2025; not disclosed. | Added under Method. |
| 9 | "Backing" and "picking" were the wrong words for the baselines. | Reworded. |
| 10 | Detectable sizes missing beside the baseline sentences. | Added in both texts. |
| 11 | Closer match-ups are by our own forecasts; no amendment for the corrected check; the draw of hand-check rows is not kept; one check is listed twice. | All stated; Amendment 2 added. |

## Words ruled on
The render script flags "better" only through its pattern for wagering words. Every use is allowed: "lower is better"
explains a score, "better seed" is a name, and "better than a coin flip" matches the verdict in the results.

## Not checked by the reviewer
The forecast margins and quarterback shifts were not rebuilt; the seed check of 242 games was not run again (only the
2014 tie was worked out by hand); scores were not compared with a second source; the live pipeline, the full R suite
and the site tests were not run.
