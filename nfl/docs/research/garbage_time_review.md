# Independent review of the garbage time study (kailot-harris/NFL_analytics#528)

Reviewer: a separate agent that did not write the study, given the files and no conclusion. Reviewed commit: `f075f5dda8c32f6723c2496bdfcb6fc776b67025`, 2026-12-29. It wrote its own Python and left the repo unchanged.
Its result: the numbers hold and the main answer stands; no high-severity finding.

## Recomputed
- From the per-game file: game and block counts, Brier, log loss, calibration, moved figures, season and decile tables. All agree (largest gap 1.9e-06).
- The 18 comparisons over every check: estimates agree, range ends are within 7.0% of a range's width, and all 18 verdict phrases agree. One "too few to judge" label differs (B, log loss: detectable 0.00119 there, 0.00121 in the study, against 0.0012).
- Ranges excluding zero for the primary comparison: 13 of 52 there, 11 in the study (different random draws). Ranges on the better side: 0 in both.
- From the exported plays: plays left out under A to D, by club and team-season; plain and adjusted averages; and the ratings' inputs for every game in all eight versions from earlier games only (worst gap 9e-14).
- The ridge model trained again on earlier seasons for production, A and D: within 0.009 points.
- Forty random seeds: no "cannot be told apart" changed. "Checks disagree" changed in some seeds for three comparisons (half weight log loss, defence-only Brier, playoffs A Brier), "too few to judge" for three (B log loss, offence-only Brier, offence against defence Brier). The primary range's lower end ran from -0.00004 to 0.00003.

## Findings and what was done
| # | Severity | Finding | Action |
|---|---|---|---|
| 1 | medium | The write-up and rules said issues 498 and 517 set the same four sizes; 498 set no log loss sizes | Checked against both rules files; write-up fixed, dated correction added to the rules |
| 2 | medium | "C and D come closest to a verdict of worse" goes beyond section 11 | Reworded |
| 3 | medium | Sensitivity to the random seed not disclosed | Added to Limits |
| 4 | low | Average plays per game, used to scale the ratings half, is taken over the whole file, 2026 included | Disclosed under Data. Production does the same (`team_ratings_engine.R`); all versions share it |
| 4b | low | nflverse's expected-points model may have been fitted on later seasons (reviewer's background knowledge) | Listed under Not checked |
| 5 | low | Plain and adjusted figures side by side only in the CSV | Summary table added |
| 6 | low | STUDIES row lacked "too few to judge" and the detectable size | Added |
| 7 | low | Issue 527 has no result yet | Reworded to "would be" |
| 8 | low | The sentence on 884 ranges was unclear | Reworded |
| 9 | low | Amendment 1 has no time | Time of its commit given in the dated correction |
| 10 | low | The hand-check was drawn after the results and holds no near-misses | Said in Verification |
| 11 | low | This file was missing | This file |

Words: "better" and "worse" accepted except in finding 2; "line" is only in "straight-line". No betting words, provider text or personal details found.

## Not re-read or recomputed by the reviewer
- Ridge strength choice, Elo margins, quarterback shifts, and the matches to issue 517 and to production's table: read in code, not rebuilt.
- R was not run; the md5 of the source files was not checked; the ridge model was not trained again for B, C, half weight, offence only or defence only.
- Hand-check plays were not judged again; the results JSON was compared by script; the pull request template and commit diffs were read in part; claims about issue 535 were not checked.
- The changes in the table above, made after the review.
