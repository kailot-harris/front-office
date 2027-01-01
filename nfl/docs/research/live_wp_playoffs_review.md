# Independent review of the live win chance on playoff games (kailot-harris/NFL_analytics#516): the study author's summary

**This page is the study author's summary of the reviewer's report, not the report itself.**

Reviewer: a separate agent that did not write the study. It wrote its own Python from the per-game file, refitted all 18
seasons from the exported raw plays with its own solver, and read the code, the history and the write-up at commit
`128c435a`. Changes made afterwards were not reviewed again by that reviewer.

**Result: no wrong figure and no look-ahead. The answer "yes" holds under the rules.** Two places in the write-up
misled and seven smaller points needed attention.

## Recomputed
Ranges are the reviewer's own, from 10,000 resamples.

| Item | Reviewer | Study | Agree |
|---|---|---|---|
| Games, playoff and regular | 210, 4,673 | same | yes |
| Plays, playoff and regular | 30,777, 689,131 | same | yes |
| Playoff log loss, live and baseline | 0.47731, 0.53063 | same | yes |
| Regular-season log loss, live and baseline | 0.45690, 0.50197 | same | yes |
| Primary difference | −0.05332 (−0.0832 to −0.0270; 146 home-club season blocks) | −0.05332 (−0.0803 to −0.0273) | yes |
| Change in the advantage | −0.00825 (−0.0380 to 0.0186; 576 home-club season blocks) | −0.00825 (−0.0350 to 0.0182) | yes |
| Brier beyond the model's own expectation | 0.00484 (−0.0126 to 0.0238; 576 home-club season blocks) | 0.00484 (−0.0131 to 0.0224) | yes |
| Primary in Brier | −0.00936 (−0.0130 to −0.0058; 146 home-club season blocks) | −0.00936 (−0.0129 to −0.0059) | yes |
| Playoff calibration error, live and baseline | 0.02453, 0.05181 | same | yes |
| Highest end of the change, all games | 0.0186 | 0.0189 | yes, both under 0.025 |
| 2018 to 2025, advantage and change | −0.0486, −0.0022 | same | yes |
| Four verdicts, five conditions, answer | yes | yes | yes |

Over every check and block choice no range end differed by more than 6.2% of the range's width. Its refit matched the live
model's log loss to 0.00000003 per play. Its baseline differed by up to 0.00008 per play; it used the exact normal curve
and did not trace the reason. A script of the reviewer compared the 60 single plays of
`live_wp_playoffs_handcheck.csv` with the raw rows and found none off; that is an automated check, not a reading. The rules commit comes before the
code and the results.

## Findings and what was done
| # | Finding | Done |
|---|---|---|
| 1 | Misleading: the neutral-site note left out that the estimate changes sign (−0.0082 to 0.0039) and that 18 of the 19 playoff games removed are Super Bowls | Both added to the Answer |
| 2 | Misleading: "Calibration is less exact on playoff plays" had no test behind it. In random sets of 210 regular-season games the middle calibration error was 0.029 (95% of sets 0.014 to 0.054), against 0.025 on playoff plays | Reworded; the claim is withdrawn |
| 3 | Minor: that the advantage is concentrated in games that went to overtime was said only far down. In games decided in regulation it is −0.0293 in the playoffs and −0.0326 in the regular season | Added to the Answer |
| 4 | Minor: two conditions compare single figures. The reviewer's range for the calibration difference, −0.0415 to 0.0007, just holds zero | Said below the pass-mark table that neither carries a range |
| 5 | Minor: "scored worse" is a reserved verdict word | Now "had a higher log loss" |
| 6 | Minor: the unit was not worded as in the rules | Now filled from the rules JSON |
| 7 | Minor: the amendments left out the render script and one change to the Python check; the rules JSON lists none | Amendment 3 |
| 8 | Minor: nothing was said about the two lowest chance groups | A neutral sentence added |
| 9 | Minor: the link to this page was dead | This page |

## Flagged words
The render script flags "better" and "between". Both allowed: one is a verdict word, the other plain English.

## The reviewer's view
"Yes" is right under the rules, and a fair reading of the narrow claim. It is not evidence that the model is as accurate
in the playoffs as in the regular season. The kept-half condition is the weak part: it would fail without the
neutral-site games. The owner should see finding 1 before deciding.

## Not checked by the reviewer
- The exported raw rows against the original play files.
- Whether the pre-game margins are free of later games.
- The expected-points tables, except for 2010, 2016 and 2023.
- The bake-off match, the backup-quarterback figures, the gap to the shipped file, and the zero-clock plays.
- The look-ahead test, the planted faults, the render check and the fabrication guard were read about, not run.

## Second review, of the pull request
On 2026-12-31 another agent session reviewed kailot-harris/NFL_analytics#564 at commit `63ad0577`. It asked for eight
changes to wording, labels and rendering. None changes a figure of the study.

| # | Asked for | Done |
|---|---|---|
| 1 | A term barred by the repo's rules in a comment of the Python check | Reworded |
| 2 | The pull request text rendered from the results, like the write-up | Template and rendered file added; the render check covers both |
| 3 | How narrow the pass is, in the `STUDIES.md` row | Added |
| 4 | A heading for the fabrication guard that gives the current result | Reworded, history below it |
| 5 | The check of 60 plays was called a hand check | Relabelled as an automated check |
| 6 | Three points missing under "Not checked" | Added |
| 7 | This page should say first that it is a summary | Said |
| 8 | What neutral sites mean for the live model and the Super Bowl | A section added to the write-up |
