# Independent review of the past-season overconfidence check, 27 December 2026

Reviewer: a separate agent that wrote none of the study. Verdict: **reliable, with corrections to the wording, not the numbers.**

| Finding | How checked | What was done |
|---|---|---|
| No rebuild fault explains the slope. Bottom-up ratings rebuilt from raw boxes match exactly on every date; teams, dates, seasons and win chances match; no component is missing | run | none needed |
| Rosters taken from earlier games probably enlarge the fault. Using who actually played (hindsight, bottom-up part only) the slope is 0.710 (0.65 to 0.77 by week; 0.59 to 0.84 by team-season) | run; the slope was rerun by the study author from the reviewer's saved line-up ratings | stated in the answer: 0.54 is not the live forecast's slope |
| On its own the bottom-up part has a slope of 0.446 (0.34 to 0.56 by team-season), possession ratings 0.879 (0.68 to 1.11) | run, exploratory | reported as exploratory |
| The shot part points the wrong way in every season (correlation with real margins -0.13 to -0.29), as the live code also does | run, exploratory | reported as exploratory; not investigated |
| 2023-24 shot windows are only 84% in date order, because the code assumes game numbers run in date order | run | listed as a limit |
| Possession ratings vary less here (2.8 to 3.3) than in the 2026-27 rebuild (4.1 to 4.3); reason unknown | run | listed as a limit |
| "Cannot be told apart" for change within a season is weak: a slope change under about 0.08 per 30 days could be missed, and a sudden step was not tested | run | stated in the answer |
| Scoring follows the committed rules | diff run, code read | none needed |
| The Python scripts were not committed | read | committed with this file |

Not checked by the reviewer: possession ratings and team profiles were not refitted, shot ratings were not rebuilt, and the left-out-season, weekly, first-10-game, early-game and Cup-final checks were not rerun.
