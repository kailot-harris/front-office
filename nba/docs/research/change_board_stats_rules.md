# Change board stats: past-seasons check of the new views, rules (2026-12-23)

Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#620 (seed 620). Follows #613
(`change_board_rules.md`): the same frame, changed only where this file says so. Design and plan:
`docs/superpowers/specs/2026-12-23-change-board-stats-design.md`,
`docs/superpowers/plans/2026-12-23-change-board-stats.md` (branch `design/change-board-stats`),
section "Owner notes folded in (2026-12-23)". Written and committed before any figure of this study is
computed on real games. The machine-readable copy is `change_board_stats_rules.json`; where the two
differ, the JSON governs.

## Question

For each new Change board view (11 stats over the last 5, 9 and 18 games), when no player has really
changed, how many players does the board list on a night?

- **Unit:** one view on one night. A view is one stat and one window: 11 stats x 5, 9 and 18 games =
  33 views. Free-throw % and true shooting % are each run at three candidate minimums (below).
- **Stats** (R/change_board.R `CB_STAT_DEFS`, a ratio of sums over each stretch): per 36 minutes
  `pts, reb, oreb, dreb, ast, fg3m, blk, tov` (a rise in turnovers is a slump); percentage points
  `ft_pct` (FTM / FTA), `ts_pct` (PTS / (2 x (FGA + 0.44 x FTA))), `usg` ((FGA + 0.44 x FTA + TOV) /
  (team (FGA + 0.44 x FTA + TOV) x MIN / (team MIN / 5)); a team-game under 200 team minutes has no
  usage and is dropped for usage only).
- `pts, reb, ast, fg3m, blk` over 9 and 18 games: **already passed in #613, re-run as a check.**
- **Population:** NBA regular season, 2016-17 to 2025-26 without 2019-20 (shutdown and bubble): nine
  completed seasons (ESPN season 2017, 2018, 2019, 2021, 2022, 2023, 2024, 2025, 2026). The 2026-27
  season is not read, fitted or printed (its rows are dropped from the 2024-26 file before cleaning).
- **The board, as built:** `R/change_board.R` at the rules commit, unchanged by the study:
  `cb_test_view()` (eligibility `cb_eligible()` with `min_den`, usable games `cb_usable()`, rates
  `cb_rates()`, shuffle p `cb_shuffle_p()` with 2,000 shuffles then 200,000 when p < 0.01,
  Benjamini-Hochberg at 10% per view) and `cb_start()` (1,000 resamples; games with a zero
  denominator dropped before dating).

## Nights

As #613: the first night is the first date on which the cleaned box holds 150 distinct regular-season
games; no-change runs every 14 days, real-order and planted runs every 28 days (the 1st, 3rd, ... of the
14-day nights). **Runtime decision not yet made.** Before any real run, one night is timed on made-up
seasons; if the run has to be shorter, an amendment written before any real figure may change only the
night spacing and the worker count, and says what had been seen by then.

## Runs

1. **No change, single games (primary):** in each player-season, the player's games keep their dates
   but the box rows (minutes and every field a view reads) are shuffled across those dates once, all
   fields of one game moving together.
2. **No change, 3-game runs (check):** as #613.
3. **Fixed denominator (secondary):** below.
4. **Real order (secondary):** the board on the real games.
5. **Planted changes (secondary):** as #613 run 4, in every view (and at each candidate minimum), with
   these additions for the rates: the size is in the stat's own unit (percentage points); the true start
   is counted over the player's games with a non-zero denominator, the games `cb_start()` dates; for
   `ft_pct`, an up change that would give any game more makes than attempts is planted down instead and
   counted, and skipped and counted if down is also impossible. Denominators and minutes are not changed,
   so eligibility is unchanged.

## Primary

Mean number of players listed (Improved plus Slumped) per view per night in run 1, over all nights of all
nine seasons, for each of the 33 views (`ft_pct` and `ts_pct` at each candidate minimum). Also the share
of nights with anyone listed, as a count, per view.

**Family rule (owner, 2026-12-23, verbatim):**

> **33 views, 33 tests.** Some views would pass or fail the no-change bar by luck alone. The rules
> commit fixes the family rule before any result: a view passes only if the upper end of its
> season-block interval at the 1 − 0.05/33 level (Bonferroni over the 33 views) is at most 1 listed a
> night. #613's plain 95% upper ends are reported beside it.

How it is computed: the season-block bootstrap of the view's mean (9 blocks, 20,000 resamples); the
interval at the 1 − 0.05/33 level runs from the 0.025/33 to the 1 − 0.025/33 quantile, built the way
#613 built its 95% interval. The view passes if that upper end is 1 or less. The plain 95% season-block
and season-month intervals are reported beside it. The family stays 33 when `ft_pct` and `ts_pct` are
tried at three minimums: the choice among them is fixed by the minimum rule, not by the family level.

A view without a minimum passes on the family rule. An `ft_pct` or `ts_pct` view passes if the minimum
rule proposes a minimum for it.

## Minimums for free-throw % and true shooting %

**Minimum rule (owner, 2026-12-23, verbatim):**

> **Choosing a minimum is tuning.** The rule is fixed in the rules commit: the smallest of 10, 20 and 40
> attempts per stretch that passes the family rule and the fixed-denominator check, **and** still passes
> in every "each season left out" re-run. All three candidates are reported; the owner sets the value.

- **Candidates:** 10, 20 and 40 attempts per stretch, in the recent stretch and in the earlier stretch
  each. For `ft_pct` an attempt is a free-throw attempt (`min_den` = the candidate). For `ts_pct` it is a
  true-shooting attempt, FGA + 0.44 x FTA; its denominator is twice that, so `min_den` = 2 x the
  candidate.
- **Rule, per view (stat x window):** the proposed minimum is the smallest candidate at which (1) the
  primary passes the family rule, (2) the fixed-denominator check passes the family rule, and (3) with
  each season left out in turn, (1) and (2) both still pass, recomputed on the remaining eight seasons.
  If no candidate passes all three, the view fails. Per stat, the largest of its windows' proposed
  minimums is also reported. All three candidates are reported for every view, whatever passes.
- **How it is computed:** a player's p does not depend on the minimum, and a higher minimum keeps a
  subset of the players a lower one keeps. Each night is tested once at 10 attempts; for 20 and 40 the
  rows whose recent and earlier denominators both reach the minimum are kept and Benjamini-Hochberg is
  redone over them. Check "minimum equivalence" compares this with `cb_test_view()` called with the
  larger minimum itself.
- The other nine stats get no minimum.

## Secondary

- **Fixed-denominator check.** Within each player-season, the real games, dates, minutes and every
  denominator stay in real order, and the player's numerator is shared out over the player's games in
  proportion to the denominator (one `rmultinom(1, S, prob = den / sum(den))` draw), so the player's
  level never changes and any listing is a change in the denominator (minutes, attempts, team plays) or
  chance alone. `ft_pct` instead takes one binomial draw per game at the player's season rate
  (makes ~ Binomial(attempts, season FTM / FTA)), so makes never exceed attempts. Usage: FGA, FTA and
  TOV are each shared out in proportion to the usage denominator and the usage numerator is rebuilt
  from them. Games where a stat cannot be computed (usage in a short team-game) stay that way and are left out of its draw. One draw per
  player-season per stat (players in id order, stats in the order above), seed
  `620 + 1000 * (season - 2000) + 5`, set once per season. Each stat's draw replaces only its own
  numerator in its own copy of the season. Nights: the no-change nights. **Bar:** the family rule, as the
  primary, with the plain 95% intervals beside it. **One in ten:** per view, this check's mean divided by
  the real-order mean on the same 28-day nights, against #613's "about 1 in 10" guide. For `ft_pct` and
  `ts_pct` the check is part of the minimum rule; for the other views a failure is reported to the
  owner.
- **Usage denominator.** Owner, 2026-12-23, verbatim:

  > **What protects usage.** Usage's denominator is the team's plays while the player is on the floor.
  > The eligibility rule (15+ minutes a game in both stretches) gives at least 75 minutes over 5 games,
  > about 150 team plays, so usage gets no extra minimum. The study reports the smallest usage
  > denominator among tested players per window, so this is measured, not assumed.

  Reported per window and run (shuffle1, fixed denominator, real): the smallest usage denominator
  summed over the recent stretch, and over the earlier stretch, among all tested player-nights, with
  its season and night, and the 1st percentile. The same figures for `ft_pct` and `ts_pct` attempts at
  each candidate.
- **Real order by month:** as #613.
- **Dating error on planted changes:** per view (all 33, and at each candidate), with planted and
  listed counts, and pooled over the per-36 views, over the three rate views and over all: median and
  90th percentile, in games. `cb_start()` dates the rate stats by a denominator-weighted fit over games
  with a non-zero denominator; that has not been studied before, so this is its first measure.
- **Display rule:** #613's (median 3 games or fewer: date; 4 to 7: week; more than 7: month), pooled
  and per view. `CB_DATE_DISPLAY` stays "date" (#613) unless the owner decides otherwise; a view whose
  median implies a coarser display is reported.

## Checks (pre-set)

- **3-game runs:** as #613 (reported to the owner if a view differs by more than 1 listed a night).
- **Each season left out in turn:** the primary and the fixed-denominator check per view, without each
  season (8 seasons): the mean and the family-rule upper end over 8 season blocks; a season is named if
  dropping it moves a view's mean above 1 or makes the view fail the family rule. For `ft_pct` and
  `ts_pct` this is part of the minimum rule.
- **Minimum equivalence:** on the first night of each season in run 1 with any `ft_pct` or `ts_pct` row
  tested, `cb_test_view()` at 20 and 40 attempts gives the same players, p and listed set as the subset
  derived from 10; shown failing once on a planted error.
- **Planted-check equivalence:** as #613.
- **Re-run of #613's views:** `pts, reb, ast, fg3m, blk` over 9 and 18 games: this study's primary mean,
  95% season-block upper end and fixed-denominator mean beside #613's (`known_scores`). The seed is new
  (620), so they differ by chance; reported, not a gate.

## Intervals and blocks

Blocks as #613: **season** (9 blocks, "optimistic interval: 9 blocks"; the family rule reads this one)
and **season-month** (about 50). 20,000 resamples for every interval on a mean listed a night: the
family level's upper tail is 0.025/33 (about 0.00076), so 1,000 resamples would leave under one
resample beyond it and 20,000 leave about 15. 1,000 resamples for the dating-error medians and 90th
percentiles (95% only, as #613).

## Smallest difference that matters

1 listed player per view per night (#613). For dating error, the display-rule cut points (3 and 7 games).

## Verdict

- A view that passes may be shown when the owner agrees. A view that fails is not shown.
- The owner picks the shown views and the `ft_pct` and `ts_pct` minimums from the results. Tasks 4 to 6
  of the plan wait for that.

## Scores already known (`known_scores`)

All of #613 was read before these rules: its results, CSVs, write-up and review. Known, and listed in
the JSON: the shuffled-season mean and 95% season-block upper end for its 14 views (`pra, pts, reb,
ast, fg3m, stl, blk` x 9, 18), the real-order means, the fixed-minutes means, upper ends and ratios for
its 12 Amendment 1 views, and the pooled dating error (124 listed, median 1 game, 90th percentile 8.7).
Nothing is known for `oreb, dreb, tov, ft_pct, ts_pct, usg`, for any 5-game window, or for any figure
under seed 620. Tasks 1-2 of this branch ran only on made-up players.

## Data (`data_files`)

The seven files #613 read, with the same size and md5 (read again on 2026-12-23, read-only, from the
player-trends study cache, `HP_BOX_DIR`); listed in the JSON. `player_box_2020.rds` is not read.
Nothing is fetched. The script stops if a file is missing or its md5 differs. Loader: `readRDS()`, then
`hp_clean_box()` (`R/hot_players.R`), then `cb_box_fields()` (`R/change_board_fields.R`). Data quality
per season as #613, plus counts of rows with FTM > FTA, FGM > FGA or 3PM > FGM, negative counts among
the new fields, and team-games under 200 team minutes.

## Compute

- **Shared compute lock.** Every run, made-up or real, goes through a `with_lock()` wrapper (stat-study
  recipe 6) on the lock path in the environment variable `FO_COMPUTE_LOCK`, the lock NBA_analytics#261's
  agent also uses. The script stops before loading any data if the variable is unset or the lock cannot
  be taken, and removes the lock only if it still carries its own tag.
- **Run windows (owner, 2026-12-23):** no R or test runs 17:45-18:45, 01:45-03:00, or from 08:30 until the
  09:00 pipelines finish. The script refuses to start inside a window and, before each night, waits while
  the local time is inside one (09:30 stands for the end of the 09:00 pipelines; the operator does not
  start a run while they are still going). Waiting does not change any result.
- At most 4 parallel R processes, as #613.

## Rehearsal

Made-up seasons generated by the study script when `CB_SYNTHETIC=1` (raw-shaped tables run through
`hp_clean_box()` and `cb_box_fields()`), written to `cache/change_board_stats_smoke`; `CB_N_BOOT` shrinks
the shuffle and resample counts and is refused unless `CB_SYNTHETIC=1`. No dry run on real games.

## Seeds

All from 620: season shuffle `620 + 1000 * (season - 2000) + run` (run 1 or 2); nightly test
`620 + days since 2000-01-01`; plant draws `+ 4`; fixed denominator `+ 5`; bootstrap `set.seed(620)`.

## Second derivation and hand-check (fixed here)

Second derivation: season 2023 (2022-23), the 3rd real-order night, all views and candidates, with its own
eligibility, rates, shuffle p and Benjamini-Hochberg, plus the headline figures from the committed CSVs.
Hand-check: 30 listed real-order rows drawn with seed 620.

## Base

Branch `feat/change-board-stats` on `main` 1ebaa49bbfedbb5435c4f1571fdbcf834cb9bf3c (plan Tasks 1-2:
6b3e500c, 044c5412, ac5fd883); not stacked on an unmerged PR.

## Amendment 1 (2026-12-23, 10:22)

**Seen by then:** nothing. No figure of this study has been computed on real or made-up seasons; the
study script has not been run.

- **Minimum equivalence, which night.** Per view (`ft_pct` and `ts_pct` x each window), the season's first
  night in run 1 on which the largest candidate (40 attempts) tests anyone, instead of the season's first
  night with any `ft_pct` or `ts_pct` row tested: on that earlier night the 40-attempt set can be empty, and
  two empty sets agree without showing anything. Each case compares 20 and 40 attempts with
  `cb_test_view()` called with that minimum, and drops one player as the planted error. Found while writing
  the study code, before any run.

## Amendment 2 (2026-12-23, 10:34)

**Seen by then:** nothing. No figure of this study has been computed on real or made-up seasons; the
study script has not been run. This is a run-safety change only: no test, view, minimum, night, seed
or pass rule changes.

- **Night margin.** A night, and the run itself, does not start if a no-run window opens within the
  margin, so no night is still running when a window opens. The margin is env `CBS_NIGHT_MARGIN_MIN`
  (minutes, default 30). Part B sets it from the measured time of one night and records the value in a
  further amendment before the real run.
- **Morning window.** It runs from 08:30 until both scheduled tasks, "NBA Analytics Daily Pipeline" and
  "WNBA Analytics Schedule Daily", show a Last Run Time today at or after 09:00 and neither is Running
  (read-only `schtasks /query /tn <task> /v /fo csv`). If the query fails, a task is missing, or a task
  has not run today and is not running, the window holds until 11:00 and the run then goes on with a
  logged warning. A task still Running keeps the window shut. This replaces the 09:30 placeholder above;
  the fixed windows are now 17:45-18:45, 01:45-03:00 and 08:30-09:00. The WNBA task's registered name
  was checked with `schtasks /query /fo csv` on 2026-12-23; there is no "WNBA Analytics Daily Pipeline".
- **Why.** Found in review of part A: windows were checked only between nights, so a night started
  just before a window could run inside it, and the morning end was a fixed guess.

## Amendment 3 (2026-12-23, 11:31)

**Seen by then:** nothing. No figure of this study has been computed on real or made-up seasons; the
study script has not been run. This is a run-safety change only: no test, view, minimum, night, seed
or pass rule changes.

- **Compute lock (owner's rules).** Take the lock with a plain `mkdir` that fails if the folder exists:
  success means this job holds it, failure means someone else does. Remove it only if this job's own
  `mkdir` created it; never clear a lock that was already there, even if it looks stale, and report it
  instead. If the lock is never acquired, give up and report; there is no retry and no fallback run.
  Release it on every exit path, including an error and a stop at a no-run window. A hard kill cannot
  release it; such a lock is reported, not cleared. The lock path stays out of anything tracked or
  pushed: it is read only from env `FO_COMPUTE_LOCK`, and outputs may record only that the variable was
  set and the lock folder's basename.
- **The 11:00 rule (replaces Amendment 2's give-up, which failed open).** From 08:30 until 11:00 the run
  is blocked until both pipeline tasks show today's run at or after 09:00 and neither is Running. At
  11:00 or later, if they are still unconfirmed (query failed, task missing, no run today, or a date that
  cannot be parsed), a read-only process check looks for any process whose command line names
  `schedule_daily` (either repo's `schedule_daily.bat`) or the aggregator's `run_slot_a.ps1`. If none is
  found, the run goes on and logs a warning. If one is found, or the check cannot tell, that morning is
  skipped: the run stops cleanly, releases the lock, writes a report line saying why and exits non-zero,
  with no wait and no retry. The WNBA task runs at 09:00 in the off-season too, so this path is the
  exception.
- **Why.** The owner, before the rehearsal: an unreadable pipeline status can mean the pipeline is still
  running or hung, and the study would then start beside it.

## Amendment 4 (2026-12-23, 12:21)

**Seen by then:** nothing real. No real box score had been loaded and no figure of this study had been
computed on real games. The only runs were two rehearsals on made-up seasons (a small one with 50
shuffles, and a full-scale timing run with the rules' shuffle counts); their figures describe made-up
players only. This records run timing and run safety: no test, view, minimum, night spacing, worker
count, seed or pass rule changes.

- **Measured night.** Made-up seasons at about a real season's scale (`CB_SYNTH_SIZE=full`: 30 teams x 14
  players, 82 games, 2 seasons; about 175 to 220 players tested a night per view), 4 workers, the rules'
  shuffle counts. One night of all 45 tests took 18 to 258 seconds, growing through the season (early
  November about 20 s, March and April 160 to 258 s). Season jobs: real order about 10.5 minutes (6
  nights), each no-change run 17.6 to 20.4 minutes (12 nights), planted changes 2.3 minutes; the whole run
  39.5 minutes.
- **Night margin.** `CBS_NIGHT_MARGIN_MIN=20` for the real run: the longest measured night (about 4.3
  minutes) times about 4.6, allowing for real seasons with more players tested and more small p-values
  (each costs a 200,000-shuffle rerun). If any real night takes longer than 20 minutes, the write-up says so.
- **Projected runtime.** About 68 worker-minutes per season x 9 seasons over 4 workers: about 2.7 hours with
  the planted changes; allowing real nights twice as long, at most about 5.5 hours, plus up to an hour for
  each no-run window it meets. Under 10 hours, so the night spacing (14 and 28 days) and the 4 workers stay.
- **45 tests, exploratory.** Beside the pre-registered family rule (33 views, upper quantile 1 - 0.025/33),
  the write-up adds a column for 45 tests (1 - 0.05/45, the owner's count of the tests run, since free throws
  and true shooting each try three minimums). That column is labelled "exploratory, added after the rules
  commit, at the owner's request" and changes no verdict.
- **Rehearsal fixes.** None to the analysis code. Added during the rehearsal: `CB_SYNTH_SIZE=full` for the
  timing run (made-up seasons only) and, before it, the lock release registered before its tag is written.

## Amendment 5 (2026-12-24, 09:50)

**Seen by then:** everything. This was written after the #620 results, the review and the owner's
decision of 2026-12-24 had all been seen. It records a code defect and its fix; it changes no test, view,
minimum, night, seed, pass rule or owner-decision view, and the study was **not rerun**.

- **Defect.** `cb_shuffle_p` (`R/change_board.R`) counts a shuffled change as a tie when it is within a
  tolerance of the observed one. The run (source commit `75068a49`) used
  `tol <- 1e-9 * max(obs, 1e-12)`. When a player's true change is exactly 0, `obs` is only rounding noise,
  that tolerance is far too small, and p can come out as small as about 5e-6 (usage 15.32 over
  105.76415094339622 for 31 games, n = 5, seed 20261223: old code 4.999975e-06). Found by the Task 4
  review, after the #620 results had been seen.
- **Fix.** Commit `8d6c88dc`: `tol <- 1e-9 * max(obs, abs(earlier), abs(recent), 1e-12)` (same example: 1).
- **Why it can only raise p.** The new tolerance is never smaller than the old one, so the tie band only
  widens: every shuffle counted as at least as extreme before still is, and some more may be. p can only
  rise, so a listing can only disappear, never appear.
- **Real run.** Of the 1,426 real-run listings in `change_board_stats_listed_real.csv`, 0 have |change|
  below 1e-6 x max(|earlier|, |recent|) and none is exactly 0 (smallest relative change about 0.093).
  None of them is the defect's case.
- **Shuffled and fixed-denominator runs.** Stored as counts only, so their listings cannot be checked the
  same way. Because the fix can only raise p, their counts can only stay the same or fall.
- **Effect on verdicts and the owner's decision.** Lower no-change counts can only make a passing view pass
  more easily and can only raise a real-to-chance ratio. No verdict and no owner-decision view can move in
  the direction of showing more; a view could at most become stronger, not weaker, and none was re-scored.
- **Old beside new.** Results reported are from the old code; the fix cannot lower any p.
- **Owner's condition (2026-12-24).** The owner accepted the fix without a rerun on this condition: the
  write-up must not claim the study's chance figures are exact for the fixed code; they are upper limits
  for it. So, for the fixed code, every chance figure from the shuffled and fixed-denominator runs is an
  upper limit, not an exact value: listings a night, upper ends, single-season means. The ratios of real
  to chance listings (such as "4 times") are therefore lower limits: for the fixed code they can only stay
  the same or rise. The real-run listings are unchanged (0 of 1426 affected). For the owner's rule (real
  at least 4 times fixed-denominator, floor 10), a lower fixed-denominator count only makes a view pass
  more easily, so no shown view can fail because of the fix; hidden views might pass on a rerun but stay
  hidden by the owner's decision, which was made on these figures.
