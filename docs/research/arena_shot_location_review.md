# Independent review: arena shot location (NBA_analytics#627)

Reviewer: a separate Claude session that did not write the study. 2026-12-25. Reviewed at commit bf0f0ed2.

**Result.** The figures are right and every main verdict follows from the rules. The main answer (arenas differ, for home teams and visitors together) holds. Two things must be fixed in the prose. Both concern the claim that the shift is recording and not play: the dunk evidence comes only from the seasons since 2020-21, and a check the rules promised gave a weak result that is not reported.

## What was checked and how

- **From the per-season file.** Own Python code recomputed the shared shift, home-visitor r, season-to-season r, zone trades, per-season figures, five-season averages and the counts in the text.
- **From raw play-by-play.** Own R code, calling no study function, rebuilt shots, zones and the rim fit for seven seasons: 2010-11, 2015-16, 2018-19, 2020-21, 2022-23, 2024-25 and 2025-26.
- **Verdicts.** Main verdicts were recomputed from every interval, across both block types and all checks.
- **Game pairing.** 2024-25 and 2025-26 were paired again by shot period, clock and result over all games, without using teams or dates.
- **Extra tests.** Does same-game noise inflate the shared shift? Is the ESPN offset the same in each arena? Do the recording signs hold in both halves of the period?
- **Tests and render.** The study's tests gave 19 passed, 0 failed. `Rscript tools/arena_shot_location_render.R --check` passed.
- **Files read.** Rules, amendments, code, write-up, PR body, inventory and all 60 hand-check rows. Eight rows were looked up in the raw files.

Scratch code: `cache/arena627/review/` (not committed).

## Recomputed against reported

| Figure | Reported | Recomputed |
|---|---|---|
| Rim shared shift, 15 seasons (points) | 2.73 | 2.7314 |
| Rim home vs visitor r | 0.77 | 0.7668 |
| Next-season r / five seasons apart | 0.77 / 0.40 | 0.7747 / 0.4018 |
| Lasting home part / lasting shared part | 0.46 / 2.55 | 0.4578 / 2.5515 |
| Rim to short lane trade | -0.77 | -0.7741 |
| Near three to mid-range trade | -0.82 | -0.8210 |
| Deep three to near three trade | -0.33 | -0.3251 |
| Through 2018-19 / from 2020-21 | 1.99 / 3.57 | 1.9869 / 3.5679 |
| Arena rim intervals excluding zero, five seasons / last | 23 / 16 | 23 / 16 |
| Lakers-Clippers mean gap; closer pairs | 1.5; 25 of 435 | 1.4607; 25 of 435 |
| Change at moves vs other pairs | 1.7 vs 1.2 | 1.738 vs 1.207 |
| Rim share vs rim make rate r | -0.61 | -0.6099 |
| Rim share vs dunk distance r, 12 seasons | -0.67 | -0.67 |

All 19 measures and all 15 season rows also match, to rounding.

Rim fits from raw play-by-play:

| Season | Shots used | Shared shift | Home vs visitor r | Largest difference from the file, any arena |
|---|---|---|---|---|
| 2010-11 | 199,068 | 2.09 | 0.68 | not compared (team abbreviations did not all match); season figure matches |
| 2015-16 | 203,526 | 2.48 | 0.78 | under 1e-12 |
| 2018-19 | 219,462 | 2.20 | 0.75 | under 1e-12 |
| 2020-21 | 190,968 | 3.42 | 0.80 | under 1e-12 |
| 2022-23 | 217,161 | 3.51 | 0.80 | under 1e-12 |
| 2024-25 | 219,694 | 3.80 | 0.90 | under 1e-12 |
| 2025-26 | 220,291 | 3.70 | 0.85 | under 1e-12 |

## Findings

Line numbers are in `docs/research/arena_shot_location_study.md`. Make wording changes in the `.tmpl` file and render again.

### Must fix

**1. The dunk evidence exists only from 2020-21 on (lines 11 and 241; PR body "Dunk distances point to recording").** The reported r of -0.67 pools two very different periods:

| Seasons (2014-15 to 2016-17 left out, as in the study) | Arena-seasons | Rim share vs dunk distance r | 95% interval, by team |
|---|---|---|---|
| 2010-11 to 2018-19 | 180 | -0.12 | -0.28 to 0.04 |
| 2020-21 to 2025-26 | 180 | -0.81 | -0.90 to -0.65 |

The arena shift in dunk distance is also smaller in the early seasons (0.19 against 0.47 feet). So dunks support "recording" since 2020-21 and say little about earlier seasons, where the rim shift was still about 2 points. Report both figures, label the split exploratory, and limit the claim in the Answer. The rim make rate does hold in both periods (-0.51 and -0.69).

**2. A promised check is not reported (line 242; rules.md 74-75; study.R 114-115).** The rules named the *short-lane* make rate as the make-rate check. It was computed: r -0.20 (-0.32 to -0.06 by team, -0.28 to -0.09 by season). The write-up reports only the *rim* make rate (-0.61), which the rules did not name for this check, with no amendment or label. The promised result has the expected sign but is weak, and it is near zero before 2020-21 (-0.03; -0.33 since). Report it first and label the rim version exploratory. Rim share and rim make rate also use the same shots. With them taken from opposite sides (home for one, visitors for the other), r is -0.40 and -0.51, so the sign holds but is smaller.

### Should fix

**3. "From arena to arena" misreads 2.73 (line 9; PR body).** It is a standard deviation around the average arena. Two arenas typically differ by more. Say "typically sits 2.73 points above or below the average arena".

**4. The 1-foot offset is a constant in this repo's conversion, and it can be checked (line 234; `R/team_shot_defence.R` 47).** The line says it was not checked by arena.
  - In 2024-25 and 2025-26 the median offset is exactly 0.95 feet in all 30 arenas, and zero across the court. The results JSON already held a partial check (`within_1ft_by_arena_pct`, 49.97 to 51.50).
  - NBA Stats puts the hoop where ESPN's raw y is 0.30. `espn_raw_to_legacy()` uses 1.25. The repo's constant is therefore the likely cause, not ESPN's data.
  - The verdict is not at risk. With the hoop moved 0.95 feet, the shared rim shift is larger in all seven seasons (for example 3.80 becomes 4.35 in 2024-25) and arena figures have r 0.98 to 0.99 with the originals.
  - State this, and list it as a follow-up: the same constant feeds the site's shot zones.

**5. NBA Stats is not independent confirmation (lines 11 and 230-232).** A fixed offset, no sideways difference and whole-foot rounding suggest both feeds carry the same recorded location. The comparison shows ESPN did not add the effect. It does not show a second recorder agreed. Say so.

**6. "They mean the same thing in both sources" is too strong (line 32).** Because of the offset, only 91.1% of paired shots land in the same zone. The mid-range shift is 2.02 in ESPN and 0.97 in NBA Stats, and near-three figures have r only 0.49 between feeds. "In the source" is supported for close shots, not for mid-range or near threes. Section 4 should say that.

**7. The headline averages two levels (line 9).** 1.99 through 2018-19 and 3.57 since. This appears only at line 266. Point to it in the Answer, keeping the exploratory label.

**8. The noise claim is asserted, not tested (line 34).** Home and visitor shots come from the same games, and their leftover errors are related (r 0.10 to 0.37 in the seven seasons). I tested it by pairing home figures from odd games with visitor figures from even games:

| Season | Reported shift | Different games, two versions |
|---|---|---|
| 2010-11 | 2.09 | 2.16, 2.21 |
| 2015-16 | 2.48 | 1.95, 2.92 |
| 2018-19 | 2.20 | 2.01, 2.41 |
| 2020-21 | 3.42 | 3.35, 3.41 |
| 2022-23 | 3.51 | 3.77, 3.40 |
| 2024-25 | 3.80 | 3.77, 3.42 |
| 2025-26 | 3.70 | 3.51, 3.88 |

The result stands, with little or no inflation. Soften the sentence, or add this test to the study and cite it.

**9. The shared-building r is not reported (line 258; rules.md 72).** The rules promised r and the mean gap. r is 0.42, and 72 of 435 pairs have a higher one. That is weaker than the gap suggests. Add it.

**10. The step count is likely too high (line 159).** The false-step rate was set for sampling noise alone, using intervals the study calls optimistic. Real slow drift also triggers steps. "One steady series in twenty" is true only for a series with no drift. Say that, and do not lean on 48 as a count of sudden changes.

**11. `docs/research/STUDIES.md` has no line for this study.** The skill asks for one.

### Notes

**12. Hand-check rate (line 43).** 11 plays could not be judged, so the rate is 2 of 49, not 2 of 60. The rule is also uneven: a layup with no distance counts as correct inside the rim zone (rows 29, 34) but unclear just outside it (row 22). Both disagreements (23.45 and 23.27 feet) fit the offset in finding 4.

**13. Amendment records.** Amendments 3 and 4 are stamped 22:50 and 22:55 but were committed at 22:43 and 22:52. `rules.json` lists only amendment 1. Amendment 3 says the hand-check sample is drawn "after the fits"; `tools/arena_shot_location_study.R` line 31 draws it before each season's fit. No effect on the main result.

**14. Failed resamples are dropped silently.** A two-week resample that cannot be fitted becomes missing (`R/arena_shot_location.R` 133, 149) and the count is not reported. Report it, even if zero.

**15. Reliability (line 140).** 0.79 meets the 0.7 bar, but its interval starts at 0.69. Say the lower end falls just short.

**16. Negative "lasting home part" figures** (for example dunks and mid-range) are not explained. Add that a negative sign means no repeating home part was found.

**17. Dunk distance only just clears its bar.** Without 2025-26 its near end is 0.2455 against 0.25 feet. The verdict is still the one the rules give.

**18. Inventory.** The claims sampled match the code (zone cutoffs, rim deterrence, clutch, shot quality, momentum, rotation, shot chart and player DNA builders). `tools/plot_shot_chart.R` also accepts shot locations and is not listed. Add it or say why not.

## Recording or behaviour?

The evidence since 2020-21 is good: visitors shift with the home team, dunk distance follows the rim figure closely, and Sacramento changed for both sides at once. For 2010-11 to 2018-19 the shared shift is real, but only the visitor pattern and the rim make rate point to recording. The study's own limit, that something real affecting both teams would look the same, matters more there. "Much of the shift looks like recording" should be tied to the recent seasons.

## Checked with no problem found

- **Stand-in shots.** 415 sit at that exact raw point in 2015-16 and 2 in 2010-11; five other seasons checked have none. No other shot in those seven sits that far behind the baseline. Most are layups. Removing them is right, and moved the headline from 2.7319 to 2.7314.
- **2025-26 pairing.** Without teams or dates, 1,229 games each have one clear partner; the second-best match never shares more than 12% of shot times. One game has no true partner. On 2024-25 the same method agrees with the feed's own ids in all but one game.
- **Model and pooling.** The own fit uses a different coding of the same model and gives the same figures.

## Banned words

`--check` lists no hits, so there is nothing to rule on. Reading the write-up and PR body found no betting terms, and arenas are listed alphabetically, not ranked.

## Not checked

- The full study was not rerun, and its bootstrap intervals were not regenerated. Verdict checks used the stored intervals.
- Persistence verdicts were not recomputed from their intervals.
- Raw fits for the other eight seasons; the offset by arena before 2024-25.
- The step search was read, not rerun.
- Building dates, video, and who entered the shots.
- The other 52 hand-check rows, including all 30 from 2026-27, were read but not looked up in raw data.

## Author's response (added after the review, by the study's author)

- **1 to 9:** fixed in the write-up. The extra figures come from `tools/arena_shot_location_extras.R` (amendment 5).
- **10:** the text now says the step count is probably too high. The search itself was not changed or rerun.
- **11:** line added to `STUDIES.md`.
- **12, 15, 16, 18:** fixed. The hand-check labels themselves were not changed.
- **13:** corrected in amendment 5. `rules.json` still lists only amendment 1; the rules `.md` holds all five.
- **14:** a repeat draw of 15,000 refits had no failures. The original resamples were not recounted.
- **17:** no change; the verdict follows the rules.
- **Fabrication guard:** passes on a copy of this branch laid out as CI does (82 files scanned); none of this study's files were scanned.

The reviewer has not seen the text as changed after the review.
