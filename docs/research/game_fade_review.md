# Independent review of the game fade study (kailot-harris/NFL_analytics#536)

Reviewer: a separate agent that did not write the study, given the files and no conclusion. Reviewed commit: `2a8ede5fa7cb350b5204a40b9ae12489185e9d8a`, 2026-12-30. It wrote its own Python and R and left the repo unchanged. This page is the study author's condensed record of its report.
Its result: the numbers hold and the primary verdict stands; no look-ahead, no scoring bug, and nothing in the code that favours the longer fades. The one finding it called blocking was unfinished text.

## Findings and what was done
| # | Severity | Finding | Done |
|---|---|---|---|
| 1 | blocking | The pull-request text still held a placeholder for the prepush result, this file did not exist, and `--check` did not notice | Fixed; the render script now stops on a placeholder |
| 2 | should fix | "Our team ratings use each club's last four games" is not accurate: the published rating also blends in last season's closing rating (47% after 4 games, 20% after 14) | Reworded; a clarification added to the rules text |
| 3 | should fix | The write-up did not say that every version's ratings half has a second input, last season's closing rating, so "this season only" is not true of the forecast. It does not bias the comparison | Added under Question and Method |
| 4 | should fix | The "hot finish or full season" answer left out that "no fade", the rules' own full-season test, cannot be told apart from today's, and left out the detectable sizes | Rewritten |
| 5 | should fix | "Half-lives of 4 to 16 games all did better" went beyond the verdicts, and the range of rates that fits the data was not given | Rewritten; range added |
| 6 | should fix | The hand-check file records a comparison made by code, not a reading | The author then read all 30 games against a separate listing of the raw schedule and recorded a verdict for each; the write-up says which part code did |
| 7 | should fix | Nothing in git shows that the 12% tolerance was set before the check was run | Now said |
| 8 | minor | The primary difference by season, promised in the rules, was not shown | Column added |
| 9 | minor | The list of rates was chosen after issue 227 had shown longer windows doing well | Added to Limits |
| 10 | minor | A remark on Elo's memory had no source | Removed |
| 11 | minor | The second derivation exits with an error on the committed results | Kept, with its explanation beside the command |

## What the reviewer recomputed with its own code
Differences are the version minus production; 2,000 resamples from its own random stream, home-club season blocks.

| Comparison | Reviewer | Study |
|---|---|---|
| Picked fade, Brier (primary) | −0.00158 (−0.00279 to −0.00035) | −0.00158 (−0.00279 to −0.00040) |
| Picked fade, log loss | −0.00323 (−0.00589 to −0.00051) | −0.00323 (−0.00601 to −0.00045) |
| Ratings half alone, Brier | −0.00709 (−0.00953 to −0.00460) | −0.00709 (−0.00950 to −0.00461) |
| Half-life 8, Brier | −0.00185 (−0.00294 to −0.00072) | −0.00185 (−0.00291 to −0.00074) |
| No fade, Brier | −0.00134 (−0.00262 to −0.00005) | −0.00134 (−0.00261 to −0.00006) |
| Picked fade, late season, Brier | −0.00065 (−0.00289 to 0.00180) | −0.00065 (−0.00300 to 0.00179) |
| Picked fade, postseason, Brier | −0.00557 (−0.01325 to 0.00201) | −0.00557 (−0.01305 to 0.00210) |

- All 40 ranges of the primary comparison exclude zero in its run too. Of the 23 verdicts, 22 agree; half-life 1, Brier, does not, and the write-up says not to rely on that one.
- It rebuilt the ratings of 24 team-games in all seven versions from earlier games only, refitted the ridge model for four versions in five seasons (non-neutral games match within 1e-13), and matched all 18 picks, all counts of correct picks and all 27 data files' md5s.

## Not checked by the reviewer
- Elo margins, quarterback shifts and the count of team-weeks with no named starter.
- Ridge fits for half-lives 1, 2 and 4, other seasons, and neutral-site games.
- The match to the published forecasts and to production's ratings table: read in code only.
- Resample shares, calibration slopes and the table of ten groups, with its own code; the 40-seed table; the fabrication guard run.
- Any change made after the review.
