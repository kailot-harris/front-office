# Independent review of the overconfidence fix test, 27 December 2026

Reviewer: a separate agent that wrote none of the study. Verdict: **reliable, with corrections to the wording, not the numbers.** No leak, coding fault or rule change was found. "Run" means the reviewer's own Python; E = exploratory.

| Finding | How checked | What was done |
|---|---|---|
| No leak in fix 3. Rebuilt from raw box scores on every game day, six seasons, four weights: 13,176 forecasts per weight, largest difference 0.0006, including 2,091 games with a team on back-to-back days. Adding same-day games on purpose gives log-loss 0.624, not 0.651, so a leak would have shown (E) | run | none needed |
| Learned settings use earlier seasons only, and match | run | none needed |
| Line-ups that appeared use ratings from before the game (1,139 games, three seasons, difference 0) | run | none needed |
| Rules and scoring library unchanged since the rules commit; both forecasts share rosters, home advantage and travel/rest. Keeping the current game sigma gives 0.6518 instead of 0.6513 | read, run | none needed |
| Headline figures, fix 3's nine gain checks, the bar and its line-up check reproduce | run | none needed |
| The gain is uneven: three seasons supply about 90% of it (E) | run; recomputed by the author | added to the answer and season table |
| Not down to a few teams: 112 of 150 team-seasons gain; without the five best, 0.0195 (E, chosen after the fact) | run by the reviewer only | recorded here |
| Over half the gain comes at weight 1.5 already (E) | run; recomputed by the author | added |
| The over-shrinking check says little about fix 3, which shrinks nothing; the useful figure is the smaller gain | run | reworded |
| Fix 2 does better in a team's first 10 games | run | added |
| The live-function proof used weights 1.5 and 6, not 12 | read | reworded; the reviewer's rebuild and the Python calculation cover 12 |
| Brier scores and fix 2's learned settings were missing from the write-up | read | added |
| Detectable size for fix 1 is about 0.0026 at an 80% chance of detection, not 0.0019 (0.0027 before rounding the inputs) | calculated | both given |
| "Mostly picks better favorites" is supported: 0.019 of the 0.029 remains after recalibrating both forecasts in hindsight (E) | run by the reviewer only | recorded here |
| One Suns-Warriors game shares 1 March 2020 with another Warriors game, so one date looks wrong; probably dated late, which could only withhold information | run | listed as a limit |

Not checked by the reviewer: possession, shot and team-profile ratings and the travel/rest figure (taken as stored); the R tests and scorer were not rerun; slope intervals outside the main run and fix 3's line-up check; pass checks for fixes 1 and 2 beyond the main run; whether anything was scored before commit 8ee1a030 (the commit order agrees with the claim).

The reviewer's scripts are outside git, in the study's scratch folder.
