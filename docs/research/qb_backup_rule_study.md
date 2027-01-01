# Live and backtested quarterback-backup rules on 2026 forecasts (NFL_analytics#490)

Skill: stat-study v1.3. Source commit: `2d1fd3162aa4f55238e9b94e6b9987bef5635aa9`. Rules commit: `5794d0b0`. Script: `tools/qb_backup_rule_study.R`.
Base: `main`, not stacked on an open PR.
Rules: `qb_backup_rule_rules.md` and `.json`, with six amendments: the first before any score, the others after all results had been seen. Three add exploratory material, the last of them the backtested rule on this season's depth charts; the fourth corrects two per-team counts; the fifth follows the independent review (a wrong count, the verdict label, and an incomplete list of scores already known).
Research only: nothing here changes the pipeline, the site or the forecast ledger.

**After this study** (2026-12-27): the owner accepted the recommendation, and NFL_analytics#496 (`d373b216`) aligned the live rule with the backtested one, for consistency, not for a gain in accuracy. "The live rule" below means the rule in use until then. The scores were not computed again.

## Answer
On the 76 scored games of this season, the live rule and the backtested rule **cannot be told apart (versions disagree)**, and there are too few games. The forecasts as made scored a Brier of 0.2075; the same forecasts under the backtested rule scored 0.2063 (upper bound). The difference is +0.0012 (95% interval -0.0030 to +0.0047 over 7 week blocks, optimistic; -0.0066 to +0.0105 over 32 team blocks). Only 15 games had a different forecast. A difference under about 0.0085 would probably not have been seen, and the smallest difference that matters is 0.0002. When starters are taken from play-by-play instead of the schedule file (exploratory), the difference changes sign (-0.0003). On this season's real depth charts (exploratory) it is +0.0002, and log loss has the opposite sign.

Nor can either rule be told apart from making no quarterback adjustment at all.

The figure of 29 of 47 upcoming games (62%) is confirmed. The comparison with 24% in 2025 overstates the gap between the rules: in the same games this season the backtested rule flags about as many (46 of 77) as the live rule (44 of 77). Most live flags are changes during this season: 43 of the 52 flagged team sides are flagged by the backtested rule too.

## Question
On this season's games, did the forecasts made with the live rule score differently from the same forecasts under the rule that was backtested? Unit: a game. Population: 2026 regular-season games with a logged pre-game forecast and a final score.

- **Live rule** (`get_live_qb_backup_flags()` as it was at the source commit): the newest depth-chart starter differs from the team's most common depth-chart starter of last season. The comparison stays the same all season. A team with no chart gets no flag.
- **Backtested rule** (`compute_qb_backup_flags()`): this week's starter differs from the team's most common starter in its earlier weeks this season; last season is used only when there are no earlier weeks. A tie for most common goes to the lowest player id, an arbitrary choice. With no starter on record there is no flag.
- Under both, 1.6 points move against the flagged team; if both teams are flagged the adjustment cancels.

Primary comparison: Brier, as made minus backtested rule. Secondary: Brier for the other two pairs, log loss for all three, and games of teams flagged every week after an offseason change against the rest. Smallest difference that matters: 0.0002 Brier (same bar as NFL_analytics#484; about half the gain of the 2026-11-30 sigma change). Blocks: NFL week, and team. Checks: all games; the game's own starter from the last chart published before kickoff; each week left out in turn. Rehearsal: synthetic games only. Anything else is exploratory.

## Data
All files but one are read-only copies of pipeline caches on this machine. The exception is this season's depth charts, downloaded with the owner's approval (below). Their sizes and hashes are in `qb_backup_rule_rules.json` and the script stops if one differs.

- Forecast log: 123 logged pre-game forecasts of 2026 games, weeks 10 to 16 so far; 77 final, 1 of them a tie (left out of scoring, as the logger does), 76 scored; 46 not played yet. There are no logged forecasts before week 10. The log keeps the last forecast before kickoff.
- Scores seen before the rules: a comment in `config.R` gives totals for 177 games of this season (Brier 0.21858 with the present sigma); 29 of them are scored here. The rules first said none had been seen; the fifth amendment corrects that. The present sigma was adopted with those games in view. Every version here uses the same sigma.
- 30 scored forecasts used a margin sigma of 14.6, the rest 12.6. Each keeps its own.
- Schedule cache (scores, listed starters), 2025 depth charts, 2026 play-by-play, rosters, and the published `live_qb_rosters.json` versions in this repository's history.
- Snap counts: nflverse, through `nflreadr::load_snap_counts()` (`daily_ingest.R`). They are read in the hand-check only and feed no scored version.

**What the backtested rule needs.** The same rule on depth charts needs the 2026 depth-chart file, `https://github.com/nflverse/nflverse-data/releases/download/depth_charts/depth_charts_2026.rds`. The owner approved the download after the first version of this study: 14,116,750 bytes, fetched 2026-12-26, 09:10 Eastern (the file is refreshed daily; it was 14,081,380 when approved). Its scores were added after all other results had been seen, so they are **exploratory**. At the source commit the repo's own `get_qb_starter_table()` could not read that file's format (NFL_analytics#489, closed since).

**Stand-in for the registered comparison:** the starter listed in the schedule cache, for earlier weeks and for the game itself. The game's own starter was certain only at kickoff, so that version is an **upper bound**.

## Method
The log stores the unrounded margin, the adjustment and sigma, and home win probability is the normal probability of margin over sigma. So the adjustment can be taken out, or replaced, exactly. Nothing is fitted or tuned; one setting was tried. Intervals: 95% block bootstrap, 2,000 resamples, seed 490; team blocks weight a game by the product of its two teams' draws. Intervals from 7 week blocks are **optimistic**.

## Verification
- **Second derivation** (`tools/qb_backup_rule_second.py`, Python, its own code; it shares only the input files with the R functions `qbr_*` and `compute_qb_backup_flags()`): 27 figures compared, 0 differ. They cover the flag counts, the number of changed forecasts, all three versions' Brier and log loss, the team group, the 2025 count, and the two runs of `2026-12-25`, which it reads from the pipeline's own log messages. Its bootstrap (20,000 resamples, other random numbers) gives -0.0029 to +0.0047 and -0.0066 to +0.0106 for the primary difference.
- **Hand-check** (`qb_backup_rule_handcheck.csv`): all 77 final games read, the tie included: first 30 drawn at random (Python `random.seed`, the issue number), then the other 47 after the pull request review, with all results known. Read against the schedule, the 2025 chart, snap counts (152 of 154 team sides) and the published chart starter (92 of 154). Results and arithmetic: no error found. The backtested rule's flag was wrong for 5 of 154 team sides, where the schedule lists a quarterback who did not play in that game or, for SEA in week thirteen, in earlier ones. The live flag missed a replacement who started on 6 of 154. One side is in both counts: JAX at HOU in week fifteen, where chart and schedule list Trevor Lawrence and Quinn Ewers played. No forecast or score was changed for any of this. The reader is the session that wrote the study, not a second person.
- **Live flags re-derived** from the 2025 chart and the published chart starter: 184 of 184 team sides with such a record agree with the log.
- **Checks shown failing once**: the second derivation caught 4 of 4 planted errors; `tests/test_qb_backup_rule_render.R` shows the render check failing on an edited figure, a changed result, a typed number and a missing key; `tests/test_qb_backup_rule.R` finds a planted shift and shows that changing later weeks' starters leaves earlier flags alone.
- **Script guards**: it stops on uncommitted code, a changed data file, logged flags that disagree with the logged adjustment, or a logged probability it cannot reproduce.
- **Independent review**: `qb_backup_rule_review.md`.
- **Fabrication guard** (`check_fabrication_idioms.mjs`, aggregator repo): no violation, empty allow-list. Files scanned, as copies under names the guard selects: the functions file and the study, export and render scripts. The Python script and the tests are not scanned.
- **Wording check**: no hit for the study word list.

## Data quality
- The log has no duplicate game, and every logged margin and probability is reproduced.
- **The schedule cache lists the wrong starter in some games.** Against the first quarterback to drop back in play-by-play, 15 of 452 team-games differ; against the last depth chart before kickoff, 35 of 452. Example: Seattle in weeks three to six lists Drew Lock while Sam Darnold took the snaps. The primary comparison keeps the listed starters, as registered; the play-by-play version is under Exploratory.
- On 2025, where both sources exist, listed and depth-chart starters agree in 495 of 544 team-games, and the backtested rule gives the same flag in 456 of 512. Listed starters flag **more** games: 95 of 272 (35%) against 64 of 272 (24%).
- The live rule used a chart that did not yet show the replacement who started for LAC and SF in week twelve and NO in weeks thirteen to fifteen (`qb_backup_rule_flag_mismatches.csv`; its sixth row, NE, is a schedule error, and the live flag there was right). The file compares with the schedule, so it cannot show JAX in week fifteen, where the schedule is wrong as well.

## Findings

### What was applied, as logged
| Week | Final games | Live rule: any team flagged | Live rule: forecast moved | Lowered: home / away | Both flagged | Backtest rule: any | Backtest rule: moved |
|---|---|---|---|---|---|---|---|
| 10 | 1 | 1 | 1 | 1 / 0 | 0 | 1 | 1 |
| 11 | 13 | 8 | 8 | 2 / 6 | 0 | 7 | 7 |
| 12 | 16 | 9 | 6 | 3 / 3 | 3 | 10 | 8 |
| 13 | 14 | 6 | 5 | 4 / 1 | 1 | 8 | 7 |
| 14 | 15 | 9 | 7 | 4 / 3 | 2 | 8 | 5 |
| 15 | 16 | 10 | 8 | 4 / 4 | 2 | 11 | 10 |
| 16 | 2 | 1 | 1 | 1 / 0 | 0 | 1 | 1 |
| All | 77 | 44 (57%) | 36 | 19 / 17 | 8 | 46 (60%) | 39 |

"Any team flagged" counts games; the forecast moves only when one side alone is flagged.

**The two runs of 2026-12-25.**
- The later run (generated 2026-12-25T09:25:05Z) flagged a team in 29 of 47 upcoming games (62%): **confirmed**. It moved 23 forecasts; in the other 6 both teams were flagged.
- The earlier run (generated 2026-12-25T07:04:12Z) adjusted 0 of 47: **confirmed** from the pipeline's log and from the published margins, which moved in 23 games between the two runs.
- Those earlier forecasts **did reach the published site data**, in commit `14bb75b4` at 02:10 Eastern, and stayed until commit `5dbefe2b` at 08:02, 5 hours 51 minutes later.
- **One reached the ledger**: LA at SEA, generated 2026-12-25T07:01:34Z. Neither team was flagged in the later run (0 flags), so its figure lost nothing. For the final games, all 77 of 77 ledger probabilities equal the log.
- NFL_analytics#491, closed since, describes this failure: the depth-chart request returned an empty table, and the forecast read that as "no backup". This study did not re-run it. The log shows 2 runs in November that also adjusted no game. Both were before every forecast scored here, and they were not looked into.

**The 24% figure** is right for the whole of 2025 (64 of 272; week one can never be flagged, and without it the count is 64 of 256), but quarterback changes build up over a season. In the same weeks of 2025 it is 34 of 105 (32%), a loose match, as this season has few games from the first and last of those weeks.

### The three versions side by side
76 games. Week blocks: 7 (optimistic). Team blocks: 32. Lower is better.

| Version | Games adjusted | Brier | 95% interval, week blocks | 95% interval, team blocks | Log loss | Week blocks | Team blocks |
|---|---|---|---|---|---|---|---|
| As made (live rule) | 36 of 76 (47%) | 0.2075 | 0.1810 to 0.2315 | 0.1513 to 0.2674 | 0.5974 | 0.5413 to 0.6492 | 0.4761 to 0.7249 |
| (a) Adjustment removed | 0 of 76 (0%) | 0.2076 | 0.1889 to 0.2288 | 0.1555 to 0.2617 | 0.5988 | 0.5594 to 0.6440 | 0.4853 to 0.7126 |
| (b) Backtest rule, upper bound | 39 of 76 (51%) | 0.2063 | 0.1811 to 0.2329 | 0.1505 to 0.2658 | 0.5959 | 0.5419 to 0.6536 | 0.4751 to 0.7255 |
| (b) with the pre-game chart starter where published (45 of 76 games, listed starter otherwise; still partly an upper bound) | 36 of 76 (47%) | 0.2064 | 0.1819 to 0.2337 | 0.1518 to 0.2656 | 0.5961 | 0.5435 to 0.6547 | 0.4769 to 0.7256 |

| Difference (negative favours the first) | Score | Difference | Week blocks | Team blocks | Detectable size | Verdict |
|---|---|---|---|---|---|---|
| As made minus backtest rule (Brier is primary) | Brier | +0.0012 | -0.0030 to +0.0047 | -0.0066 to +0.0105 | 0.0085 | cannot be told apart (versions disagree) |
| As made minus backtest rule (Brier is primary) | log loss | +0.0015 | -0.0076 to +0.0090 | -0.0159 to +0.0210 | 0.0184 | cannot be told apart (versions disagree) |
| As made minus removed | Brier | -0.0001 | -0.0087 to +0.0055 | -0.0106 to +0.0117 | 0.0112 | cannot be told apart |
| As made minus removed | log loss | -0.0014 | -0.0205 to +0.0110 | -0.0243 to +0.0244 | 0.0244 | cannot be told apart |
| Backtest rule minus removed | Brier | -0.0014 | -0.0091 to +0.0058 | -0.0128 to +0.0110 | 0.0119 | cannot be told apart |
| Backtest rule minus removed | log loss | -0.0029 | -0.0198 to +0.0131 | -0.0283 to +0.0248 | 0.0265 | cannot be told apart |

Every interval contains zero in every pre-set check. "Versions disagree" marks a difference whose sign changes when starters come from play-by-play (Exploratory, below). About 51,000 games would be needed before the interval on the primary difference narrows to plus or minus 0.0002, treating games as independent. The 2003 to 2025 study's figure comes from its widest block interval, which counts games in a block as related, so the two are not comparable.

### Calibration
| Home forecast | As made: games, home wins, expected | Removed | Backtest rule |
|---|---|---|---|
| 0 to 20% | 2, 0, 0.3 | 1, 0, 0.2 | 2, 0, 0.3 |
| 20 to 40% | 16, 7, 5.2 | 15, 6, 4.9 | 16, 7, 5.2 |
| 40 to 60% | 22, 11, 11.3 | 23, 13, 11.6 | 22, 11, 11.2 |
| 60 to 80% | 30, 21, 20.6 | 33, 22, 22.4 | 30, 21, 20.5 |
| 80 to 100% | 6, 6, 5.0 | 4, 4, 3.4 | 6, 6, 5.0 |
| All | 76, 45 (59.2%), mean forecast 55.8% | 76, 45 (59.2%), mean forecast 56.0% | 76, 45 (59.2%), mean forecast 55.6% |

In the 36 games the live rule moved, the team it lowered won 13; expected 12.5 as made and 14.0 with the adjustment removed. In the 39 the backtested rule would have moved, the lowered team won 14; expected 14.2 under that rule and 15.9 with none. These counts are too small to judge.

### Teams flagged every week after an offseason change
4 teams were flagged in every logged game and opened 2026 with a different starter from their established 2025 one:

| Team | 2025 | Opened 2026 | Final games flagged, live rule | Backtested rule |
|---|---|---|---|---|
| LV | Geno Smith | Kirk Cousins | 4 of 4 | 4 of 4 |
| MIA | Tua Tagovailoa | Malik Willis | 5 of 5 | 5 of 5 |
| MIN | J.J. McCarthy | Kyler Murray | 5 of 5 | 5 of 5 |
| NYJ | Justin Fields | Geno Smith | 4 of 4 | 0 of 4 |

**Only NYJ shows the pattern the issue describes**: flagged every week live, never under the backtested rule. LV, MIA and MIN changed quarterbacks again during the season, so both rules flag them now. 5 more teams (ARI, BAL, NE, NYG, PHI) were flagged in every logged game without an offseason change.

| Games as made | Games | Brier | Week blocks | Team blocks | Log loss |
|---|---|---|---|---|---|
| With one of the 4 teams | 17 | 0.1710 | 0.1288 to 0.2264 | 0.0300 to 0.3476 | 0.5113 |
| All others | 59 | 0.2181 | 0.1835 to 0.2527 | 0.1564 to 0.2848 | 0.6222 |

Difference -0.0471 (-0.1199 to +0.0238 by week, optimistic; -0.1957 to +0.1390 by team): **cannot be told apart (checks disagree)**; detectable size 0.1673. Both main intervals contain zero, but with each week left out in turn 1 of 14 does not (week 12 dropped, week blocks: -0.1375 to -0.0194, optimistic), hence "checks disagree"; log loss does the same. Log loss: -0.1109 (-0.2666 to +0.0420 by week, optimistic; -0.4523 to +0.2908 by team), cannot be told apart (checks disagree) (detectable 0.3715). In the 16 games with exactly one of these teams, it won 6; expected 5.8 as made.

### Exploratory (added after the results were seen)
- **The backtested rule on real 2026 depth charts**, read as the pipeline would have read them before each forecast, so not an upper bound. It scores 0.2073 Brier and 0.5980 log loss and moves 34 of 76 forecasts. As made minus this version: +0.0002 Brier (-0.0044 to +0.0051 by week, optimistic; -0.0063 to +0.0079 by team; 11 forecasts differ) and -0.0005 log loss, the opposite sign. This version minus no adjustment: -0.0003 Brier. The last chart before kickoff gives the same flags. Listed starters gave this rule the same flag on 145 of 154 team sides; the live flags rebuilt from these charts agree with the log on 154 of 154.
- **Starters from play-by-play.** The backtested rule then flags 45 of 77 games (58%) and scores 0.2078 Brier, 0.5991 log loss. As made minus this version: -0.0003 (-0.0025 to +0.0020 by week, optimistic; -0.0089 to +0.0084 by team). The sign is opposite to the primary one, a further reason to read nothing into either.
- **Ties broken the other way.** The primary difference becomes +0.0008; 3 forecasts change. No interval was computed.
- **Overlap.** Of 154 team sides, the live rule flags 52 and the backtested rule 53; 43 are the same sides. 9 are flagged only live and 10 only under the backtested rule.

## What could be shown
Nothing on the site. This is a model question.

**Recommendation: align the live rule with the backtested one, for consistency, with no claim about accuracy.** The first version of this study recommended a backtest of the live rule first, and aligning if the rules still could not be told apart; it called aligning at once an equally supported choice. The rules of that backtest fixed the same consequence before the live rule was scored. It is done (`qb_backup_history_study.md`), and the rules could not be told apart. It also found that the backtested rule is not shown to score better than no adjustment on real depth charts.
- This season's scores support neither aligning nor keeping the live rule, and one season cannot.
- The inconsistency is real: the 1.6 points were derived on 2003 to 2025 (5,548 games) under the other definition: Brier 0.245644 without the adjustment, 0.245437 at the fitted 1.56 points.
- Aligning needed the pipeline to read this season's earlier starters. NFL_analytics#496 added that.
- NFL_analytics#491 mattered under either rule: a failed depth-chart load removed the adjustment from every game without a warning. Since NFL_analytics#552 the run logs a warning and reuses the last good chart for a limited time; without one it still makes no adjustment. The site itself does not say so.

## Limits
- 76 games, late season only. Early weeks, when the live rule would flag every offseason change and the backtested rule would not, have no logged forecasts.
- The registered backtested version is a stand-in built on listed starters, with known errors. The version on real depth charts was added after the results were seen.
- Only the final adjustment is swapped. The ratings under it are as they were on the day.
- Sigma changed during the sample.

## Not checked
- Weeks before 10, and the 46 games not played yet.
- Live flags for team sides with no published chart starter (before 2026-12-04) against the chart the run itself read. They agree with the downloaded charts, which may differ from the run's copy.
- Why the live rule's chart did not show the NO, SF and LAC replacements in time, and the November runs with no adjustment.
- Whether visitors saw the earlier run's forecasts on the deployed site; only the published data in the repository was checked.
- Hand-check by a second person.
- Hand-check of the chart and play-by-play versions (Amendments three and six): they have none of their own. The hand-check covers the live flags and the registered backtested version.
- The 0.245437 and 0.245644 figures, quoted from `config.R`; see also NFL_analytics#488 on games that harness dropped at the source commit.

## Reproduce
From the repo root, with the listed files in one folder:
`QBR_DATA=<folder> Rscript tools/qb_backup_rule_study.R`, then `tools/qb_backup_rule_export.R`, `python tools/qb_backup_rule_second.py <folder>`, `Rscript tools/qb_backup_rule_render.R`.
`QBR_N_BOOT` shrinks the resamples for a smoke run.
