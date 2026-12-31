# Independent review of the holdout test, 27 December 2026

Reviewer: a separate agent that wrote none of the study. Verdict: **the result stands; no leak found; every headline figure recomputes.** Two process claims and some missing context needed fixing. "Run" means the reviewer's own Python; E = exploratory.

| Finding | How checked | What was done |
|---|---|---|
| No leak. Both forecasts rebuilt for all 2,462 games (Cup finals included), daily and weekly: largest difference 0.0006, including 750 games with a team on back-to-back days. Adding same-day games on purpose raises the gain to 0.0813, so a leak would have shown (E) | run | none needed |
| The two forecasts differ only in the box-score rating and what is computed from it | run | none needed |
| Gain, seasons, slopes, pass or fail and intervals reproduce; 2024-25 by team-season also includes zero in the reviewer's resampling (-0.0009 to 0.084). The verdict phrase is right | run | none needed |
| One receipt, one run, one marker, in the right order. Files changed after scoring do not feed the result | read | none needed |
| No committed evidence for the rehearsal claim | read | script and output of a rerun committed; write-up says so |
| "Committed before the season files were opened" cannot be verified: files are dated about 08:36, rules 09:22 | read | reworded to "before any forecast was rebuilt or scored". The rules file keeps its original sentence, which rests on the author's word |
| In 2025-26 the current forecast is worse than a fixed home win rate (E) | run; recomputed by the author | added to the answer |
| The gain is concentrated in a few team-seasons (E) | run; recomputed by the author | added |
| With players who appeared the gain is a third smaller, and the 2024-25 slope does not improve (E) | run; recomputed by the author | added |
| `second.log` said 30 dates, not 10 | read | label fixed, calculation rerun, same results |
| No sign that the current forecast was rebuilt wrongly. 2025-26 is weak because last season's information aged badly: box-score ratings correlate 0.33 with that season's margins, against 0.56 in 2024-25 (E) | run by the reviewer only | recorded here |
| Rebuilt rosters keep long-absent players, which adds to the gain: 0.129 in the 165 games of 2025-26 most affected, 0.069 in the 855 with little or none (E) | run by the reviewer only | recorded here |
| After recalibrating both forecasts in hindsight, 0.041 of the gain remains, so it is not only less extreme chances (E) | run by the reviewer only | recorded here |

Not checked by the reviewer: possession, shot, team-profile and travel/rest figures (taken as stored); the source data against another provider; the live site or real rosters, so whether the live forecast is this weak or would gain this much; whether anyone saw these results before the rules were written. The scoring script was read, not rerun, and the tests were not run.

The reviewer's scripts are outside git, in the study's scratch folder.
