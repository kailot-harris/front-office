# Independent review of the quarterback-backup rule study (NFL_analytics#490)

Reviewer: a separate Claude agent that did not write the study, working from the raw exports with its own code. It reviewed commit
`0ffaace4`; line numbers refer to that commit. Its report follows the responses. Two phrases in it are reworded to keep
policy-listed words out of tracked text, and a local folder path is replaced by a description; the rest is word for word. A second independent review (2026-12-31, another Claude agent) read the corrections, the merged-in changes and the combined PR body at `745936f2`; see "Second review" at the end of `qb_backup_history_review.md`. The PR body file named below was later folded into `qb_backup_history_pr_body.md`.

Source of the snap counts quoted below: nflverse, through `nflreadr::load_snap_counts()` (`daily_ingest.R`). They feed no scored version.

## Responses
| Finding | Response |
|---|---|
| 1. Changed games: 16 should be 15 | Fixed in the study script (Amendment 5) and added to the second derivation, which reported the old count as a difference before the fix |
| 2. Commit gap and "published" times | Fixed: 02:10 to 08:02, 5 hours 51 minutes; "generated" |
| 3. Scores already known | Fixed: Amendment 5, rules JSON, Data section |
| 4. "Versions disagree" | Fixed: label used in the results, write-up, PR body and STUDIES.md; the PR body now reports the sign change |
| 5. Ties and unknown flags | Fixed: both stated; the other tie order is reported as exploratory |
| 6. Recommendation beyond its evidence | Fixed: all three points stated; aligning now is given as an equally supported choice |
| 7. Pre-game chart count | Fixed: count and label added |
| 8. Review file and guard result | Fixed: this file; guard result now in the write-up; the wording check has no hits to rule on |
| 9. Week one of 2025; loose week match | Fixed |
| 10. Group log loss interval; week-out check | Fixed: interval shown. The week-out check, now run, changed the group verdict to "cannot be told apart (checks disagree)" |
| 11. Amendment times | Noted in Amendment 5 |
| 12. Second-derivation check could pass wrongly | Fixed: a planted error counts only if its own key is newly reported; the typed-in zero is no longer counted as a comparison |
| 13. "Could not have been seen" | Fixed: "would probably not have been seen" |

## The report
**Overall:** the main verdict ("cannot be told apart", too few games) stands. My own code reproduces every score, flag count and calibration figure I recomputed, and both primary intervals to within resampling noise. No finding changes the verdict. Two stated facts are wrong (1 and 2) and one pre-registration statement is false (3). Fix those three before the PR goes up.

Line numbers are for `docs/research/qb_backup_rule_study.md`; the `.tmpl` has the same numbering.

### Findings

**1. Should fix (wrong figure in the Answer). `study.md:9`, `tools/qb_backup_rule_study.R:97` and `:205`**
- "Only 16 games had a different forecast" should be **15**.
- `changed_games = sum(abs(d) > 0)` counts floating-point noise. The study's own JSON shows it: 16 changed games for Brier but 17 for log loss on the same pair, which is impossible if real.
- Comparing net adjustments gives 15. `games.csv`, with its rounded probabilities, also gives 15 rows where `p_as_made` differs from `p_backtest`.
- The play-by-play version has the same fault: JSON says 18 and 19, true count 17. That count is not quoted in the write-up.
- 16 is, by coincidence, the number of games where the *flags* differ. One of those has the same net adjustment.
- Fix: count `step_logged != step_bt`, or use a tolerance such as 1e-9. Re-run, and add this count to the second derivation, which never checked it.

**2. Should fix (wrong fact). `study.md:72`**
- The write-up says the unadjusted forecasts "stayed until commit `5dbefe2b` about two hours later". `14bb75b4` is 02:10:48 Eastern; `5dbefe2b` is **08:02:06** Eastern (author and commit dates agree). That is **about 5 h 51 min**.
- The two-hour figure fits the generation times (07:04Z and 09:25Z), not the commits. "about two hours" is typed in words, so the render check cannot catch it, and `facts.json` has a time only for the first commit.
- `study.md:69` also says "published 2026-12-25T09:25:05Z" and "published 2026-12-25T07:04:12Z". Those are `generated_at` values, not publication times.
- Fix: add the second commit time to `facts.json`, compute the gap, and write "generated" on line 69.

**3. Should fix (pre-registration disclosure). `qb_backup_rule_rules.md` "Seen before this commit"; `rules.json` `known_scores`**
- The rules say "No outcome or score of any game in the population" had been seen. But `config.R:221-222`, in the sigma comment, prints 2026 scores: n = 177 completed games, Brier 0.21911 to 0.21858, log loss 0.62640 to 0.62393.
- I count exactly 177 non-tied 2026 games played before 2026-11-30. **29 of them are among the 76 scored here.**
- The rules' smallest difference is justified as "about half the gain of the 2026-11-30 sigma change". That gain (-0.00044) is in the same comment block, so the block was very likely read.
- The damage is small: it is an aggregate score that says nothing about the two rules. It still belongs in `known_scores`.
- Sigma 12.6 was also adopted with those 2026 games in view, and SKILL section 6 asks for that beside a production comparison. Both versions use the same sigma, so the primary difference is barely affected.
- Fix: a dated Amendment 5, plus one sentence in Data or Limits.

**4. Should fix (verdict wording). `study.md:9`, `:87`, `:129`, `STUDIES.md`, PR body**
- The primary's sign flips from +0.0012 to -0.0003 when wrong listed starters are corrected. SKILL sections 1 and 11 say a primary that changes sign across code versions is "cannot be told apart (versions disagree)".
- The write-up discloses the flip and treats the new version as exploratory. That can be defended, since the registered primary was never altered. But Amendment 3 itself calls the registered stand-in "wrong for a few rows", so this is close to a corrected version of the primary.
- Fix: use the "(versions disagree)" phrase, or say why the rule does not apply. The PR body (`qb_backup_rule_pr_body.md`, Result) omits the flip entirely and should carry it.

**5. Should fix (omission). `study.md:18-20`**
- The rule descriptions omit tie-breaks and unknown flags. `rules.md` has both. The tie-break matters here: 3 flags in the logged final games are decided only by `table()` order, meaning the lowest player id: NYG week 12, SEA week 14, PHI week 16.
- Breaking ties the other way changes one flag in each of 2026_12_NYG_IND, 2026_14_NYG_SEA and 2026_16_HOU_PHI. The primary difference goes from +0.00125 to **+0.00083**. Games flagged stay at 46.
- Fix: state the tie rule for both rules, state that unknown means no adjustment, and give this sensitivity, labelled exploratory.

**6. Should fix (recommendation goes further than its evidence). `study.md:138-140`**
- The write-up estimates the proposed 2003-2025 backtest would have an interval of about ±0.0006. That is three times the 0.0002 bar, and three times the whole measured gain of the adjustment (0.245644 to 0.245437). By its own estimate the backtest **cannot resolve a difference of the size that matters**. "It may also end in 'cannot be told apart'" undersells this.
- The ±0.0006 uses the variation of late-season games only. Early weeks, where the rules disagree most, are missing, so the real interval could be wider.
- "Starters already on disk" are the listed starters this study found unreliable. On 2025 they flag 95 of 272 games against 64 for the charts. That backtest would also be an upper bound, and the write-up does not say so.
- The fallback (align on consistency) needs no backtest. The owner should see plainly that aligning now, on consistency alone, is an equally supported choice.
- Fix: state these three points and present both options.

**7. Should fix (missing counts). `study.md:85`, PR body table**
- "(b) with the pre-game chart starter where published" does not say how often one was published. It is **45 of 76 scored games** (90 of 152 team sides; 92 of 154 with the tie). The other 31 games silently use the listed starter, so the row is still partly an upper bound.
- Fix: add the count and the label.

**8. Should fix (deliverables not present yet). `study.md:46-47`, PR body "Checks"**
- `qb_backup_rule_review.md` is cited as if it exists, but it is not in the tree. The fabrication-guard line only points to that file; the template wants the result and scanned files in the write-up itself.
- I saw no rulings on banned-word hits.

**9. Minor. `study.md:76`**
- The 24% (64 of 272) includes the 16 week-1 games of 2025, which can never be flagged because no 2024 data was loaded. Excluding them it is 64 of 256 (25%). Say so.
- The "same weeks" figure (34 of 105) covers all of weeks 10 to 16. The 2026 set has only 1 game from week 10 and 2 from week 16, so the match is loose.

**10. Minor. `study.md:123`**
- The group's log loss difference (-0.1109) is given without its intervals. The JSON has them: -0.2666 to +0.0420 by week, -0.4523 to +0.2908 by team.
- The group verdict was tested on the two block choices only, not on `each_week_out`. Say this next to "cannot be told apart", since section 11 requires every pre-set check. `study.md:98` ("holds in every pre-set check") is true for the six pairs above it.

**11. Minor. `rules.md`, Amendments 2 to 4**
- Amendment 2 is stamped 00:50, but the commit holding its code, `4f22d6f5`, is 00:46:48. Amendments 3 and 4 have no time.

**12. Minor. `tools/qb_backup_rule_second.py`**
- `caught += differences(one, wrong) == [k] or bool(bad)` counts a planted error as caught whenever any real difference exists. Harmless this time (0 differences), but the check should not be able to pass that way.
- `run_0201_adjusted` is compared with a hard-coded 0, not a study result, so "24 figures compared" is really 23.

**13. Minor. `study.md:9`**
- "A difference under about 0.0085 could not have been seen" uses the interval half-width, as the skill prescribes. "Would probably not have been seen" is more accurate.

### What is right
- **Live rule** matches `team_ratings_engine.R:155-200`: most common 2025 first-listed quarterback against the newest chart; unknown means no adjustment.
- **Backtested rule** matches `compute_qb_backup_flags()`: earlier weeks this season, last season only if there are none.
- **Sign** is correct: a flagged home team loses 1.6 points of home margin, a flagged away team adds 1.6, both cancel. The shift goes into the ridge and Elo margins alike, so swapping it exactly is valid.
- **Rendering:** I re-rendered both files with my own code. Study and PR body match their templates and JSON exactly (432 and 68 placeholders).
- **Wording:** no policy-listed or causal wording that I would object to. "Optimistic", "upper bound" and "exploratory" are used properly apart from items 4 and 7.
- **Pre-registration:** the original rules text is unchanged since `5794d0b0`; only amendments and one data-file entry were added. The rules commit precedes the script commit.
- **NYJ** as the only team showing the issue's pattern is correct.
- The upper-bound, small-sample and missing-download limits are stated openly.

### The 2026-12-25 runs, commits and ledger
| Claim | My result |
|---|---|
| 07:01Z run adjusted 0 of 47 | Confirmed in the message log |
| 09:17Z run adjusted 29 of 47 | Confirmed in the message log |
| 23 margins moved between the runs | Confirmed: 13 by -1.6, 10 by +1.6, 24 unchanged |
| `14bb75b4` at 02:10 Eastern, on main | Confirmed |
| Replaced "about two hours later" | **Wrong**: 08:02 Eastern (item 2) |
| LA at SEA ledger row, 07:01:34Z | Confirmed; the only ledger row from that run; 0.726549 equals the later log value; both flags false |
| 77 of 77 ledger probabilities equal the log | Confirmed |
| 2 November runs with no adjustment | Confirmed: 4 and 8 November. Both predate every scored forecast (earliest 16 November), so they did not affect the scores; worth saying at `study.md:74` |

### Recomputed figures
My bootstraps: 10,000 resamples for the primary, 4,000 for the others, own seeds.

| Figure | Written | Mine |
|---|---|---|
| Logged / final / tie / scored / open | 123 / 77 / 1 / 76 / 46 | same |
| Scored with sigma 14.6 | 30 | 30 |
| Live: any / moved / both | 44 / 36 / 8 | same |
| Backtest: any / moved | 46 / 39 | same |
| Weekly table, both rules | as written | all rows match |
| Team sides live / backtest / both | 52 / 53 / 43 | same |
| Brier as made / removed / backtest | 0.2075 / 0.2076 / 0.2063 | 0.207523 / 0.207637 / 0.206274 |
| Log loss, same order | 0.5974 / 0.5988 / 0.5959 | 0.597441 / 0.598795 / 0.595932 |
| Primary difference | +0.0012 | +0.001249 |
| Week blocks | -0.0030 to +0.0047 | -0.0029 to +0.0047 |
| Team blocks | -0.0066 to +0.0105 | -0.0062 to +0.0107 |
| Other pairs, both scores and blocks | as written | within 0.001 |
| Games with a changed forecast | **16** | **15** |
| Games needed | about 51,000 | 50,992 |
| Calibration bins, three versions | as written | all match |
| Lowered side, live: won / expected / removed | 13 / 12.5 / 14.0 | 13 / 12.46 / 13.97 |
| Lowered side, backtest | 14 / 14.2 / 15.9 | 14 / 14.23 / 15.89 |
| Always-flagged offseason teams | LV, MIA, MIN, NYJ; 4/4, 5/5, 5/5, 4/0 | same |
| Group Brier, with / rest | 0.1710 (17) / 0.2181 (59) | same |
| Group difference, week blocks | -0.1199 to +0.0238 | -0.1148 to +0.0241 |
| Group difference, team blocks | -0.1957 to +0.1390 | -0.2012 to +0.1417 |
| One-side games: won / expected | 16: 6 / 5.8 | 16: 6 / 5.76 |
| 2025 by chart: season / weeks 10-16 | 64 of 272 / 34 of 105 | same |
| 2025 by listed starter: season | 95 of 272 | same (48 of 105 in weeks 10-16) |
| 2025 starters agree / flags agree | 495 of 544 / 456 of 512 | same |

The 15 changed games split 8 to 7 in favour of the live rule, and the largest single one is 2026_15_CLE_NYG. That shows how little lies behind the +0.0012.

### Hand-check rows
I read 9 of the 30 rows against the raw schedule, snap counts and 2025 chart: 2026_11_JAX_NYG, 2026_12_SEA_SF, 2026_13_DET_ATL, 2026_14_IND_PHI, 2026_15_CLE_NYG, 2026_15_MIA_GB, 2026_15_NO_TB, 2026_15_NYJ_ARI, 2026_15_SEA_PHI. Scores, starters, snap counts, earlier-start counts and live flags all agree with the notes. Both "backtest flag wrong" and both "live missed the replacement" verdicts are right.

I also confirmed the NE entry in `flag_mismatches.csv`: the schedule lists Maye, but DeVito took 54 snaps.

### Could not check
- The R scripts and tests were not run, as instructed. That includes the md5 guards, the `--check` command and the tests that plant errors.
- The backtested rule on 2026 depth charts (file not on disk).
- "184 of 184" live flags re-derived. I confirmed 92 final-game team sides have a chart, not the flag agreement.
- The play-by-play version's scores. I confirmed its count of changed games from `games.csv`, and that the Seattle weeks 3 to 6 example is right.
- 5,967 past games: only the study's own export states it. 5,548 games and Brier 0.245644 / 0.245437 match the `config.R` comment but were not re-derived.
- The download size and date, and whether the deployed site showed the earlier forecasts.
- The fabrication guard.

I changed nothing in the worktree. My scripts `a.py`, `b.py` and `c.py` are in a scratch folder outside the repository. The tie-break and `games.csv` checks were run inline and not saved.
