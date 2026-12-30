# Independent review of the turnover luck study (kailot-harris/NFL_analytics#527)

Reviewer: a separate agent that did not write the study, given the files and no conclusion. Reviewed commit: `89cd046951b5e651e3a7bcbf868f1a60affd3f55`, 2026-12-29. It wrote its own Python and left the repo unchanged.
Its result: every headline figure it recomputed matches; no must-fix finding.

## Recomputed
- From the team-game file: agreement for all 15 measures at 1 to 8 games a half, adjusted (largest gap 5e-8) and plain (5e-9). Margin at 8: 0.1583 (0.092 to 0.222) there, 0.1583 (0.094 to 0.221) here. Recovery share -0.0617, point difference 0.5367, the same in both.
- Chance share of the margin 66.2% (60.4% to 73.4%), 2002 to 2013 65.4%. Recovery share 102% by a rough method, against 97% here.
- Year to year: margin 0.1237 over 829 pairs, recovery share 0.029, own fumbles 0.217, all the same.
- From the per-game file, 5,953 games: production Brier 0.220788 and log loss 0.631927; the three other versions minus production in the full forecast; four playoff Brier differences. All the same. Recoveries minus production: -0.000174 (-0.00045 to 0.00009) there, (-0.00045 to 0.00010) here.
- 0 of 1,040 ranges exclude zero on the better side. Points per win 35.84. Wins tied to all turnovers for 32 teams, from the counts in the JSON.
- Centring on the season average: on shuffled data the mean agreement was -0.002 (margin) and -0.0003 (recovery share), so it does not explain the figures below zero.
- Order of commits, and that the rules files were not edited between their commit and the reviewed one.

## Findings and what was done
| # | Severity | Finding | Action |
|---|---|---|---|
| 1 | should fix | "Worse, by less than the difference that matters" reads as a tiny effect; the estimate is about four times that difference | Phrase kept, estimate and range put beside it |
| 2 | should fix | `STUDIES.md` and the PR text left out the worse result and the two where checks disagree | Added to both |
| 3 | should fix | The caveat that production knew these seasons stood only in Method | Added to the Answer, the forecast findings and the PR text |
| 4 | should fix | Recovery Brier labelled "primary"; the rules' primary is the margin curve | Now "main forecast comparison" |
| 5a | should fix | Season blocks for year to year not shown | Added |
| 5b | should fix | Season blocks for the first eight games against the rest declared but never computed | Computed in the study and the second derivation (Amendment 1); no earlier figure changed |
| 5c | should fix | Chance shares without 2020 and from 2002 on not mentioned | Added |
| 5d | should fix | No range for where point difference crosses the early-read bar | Added |
| 6 | should fix | Unmarked muffed kicks jump in 2025 and 2026 | Counts by period added, with notes at the era sentence and this season's list |
| 7 | should fix | "Too few to judge" not defined; the playoff heading contradicted two rows | Defined, logged in Amendment 1, heading changed |
| 8 | minor | Forced fumbles from 2002 on include zero | Said in Limits |
| 9 | minor | Labels did not say only the offence's fumbles are adjusted | Reworded |
| 10 | minor | 0 of 60 wrong had no upper limit | Added |
| 11 | minor | Average plays per game uses later seasons, and the second derivation takes it from the study | Both disclosed |
| 12 | minor | Later changes not logged in one place | Amendment 1 |
| 13 | minor | Opponent loose balls at 7 games is below zero before rounding | Sentence now says it goes by two decimals |
| 14 | minor | This file was missing | This file |

Words: no betting words, causal claims or team rankings found. "Better" and "worse" are used only as section 11 allows, or to explain a score.

## Not re-read or not checked by the reviewer
- No R was run, nor `turnover_luck_check.py`; its typed output figures were not verified.
- The render script and tests were read with long lines cut, the check script too.
- The raw plays were not opened. League rates, points per turnover, loose-ball rates and season counts came from the JSON.
- The ratings-half comparisons were read from their ranges in the JSON; the ridge, Elo and quarterback parts were not rebuilt.
- Calibration, correct picks and the "moved" columns were not recomputed. Table cells were compared by eye, and only in part.
- The 120 hand-check rows were not judged again against the play text.
- The licence, the SHA-256 matches and the fabrication guard's result were not checked. The write-ups of #528 and #535 were not read, only their table rows.
- Everything changed after the reviewed commit, Amendment 1 included.
