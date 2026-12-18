# Fourth-quarter study: rules fixed before results (NBA_analytics#556)

Skill: stat-study v1.2. Written from `Q4_PHASE=rules Rscript tools/fourth_quarter_study.R`,
which reads fit seasons only and computes no points-per-possession figure. Machine-readable
copy: `docs/research/fourth_quarter_rules.json`. The commit that adds this note is the
point after which no rule changes; the holdout seasons (2024-25, 2025-26) had not been
loaded or summarised when it was made (the 2024-25 file was downloaded and checksummed only).

## Seasons
- Candidates: end years 2002-2019 and 2021-2024 (2019-20 dropped by rule; no with/without run).
- Usable rule: at least 900 regular-season games, and at most 2% of them dropped by the
  game checks below. Fit seasons that pass: **2006-07 to 2011-12, 2013-14, 2017-18,
  2018-19, 2020-21 to 2023-24** (13 seasons, 390 team-seasons).
- Not usable: 2001-02 to 2005-06 (6.7% to 17% of games fail the checks, almost all because the
  running score goes down in play order), 2012-13 (435 of 1,227 games fail), 2014-15 (47, 3.8%),
  2015-16 (658), 2016-17 (31, 2.5%). The threshold was set before these counts were seen
  and was lowered once, from 1,000 to 900 games, so the 66-game 2011-12 season counts;
  that change was made on game counts only.

## Game checks (a game failing any is dropped and counted)
- Running score never decreases in play order (after `pbp_apply_play_order()`).
- Final running score equals points summed from scoring plays by side. Made free throws
  count 1: the release carries `score_value` 0 on about 44,000-47,000 made free throws a
  season in 2012-13 to 2018-19, which is a release defect, not a scoring one.
- At least 90% of action plays carry a team that is home or away; all four quarters present.
- All-Star, Rising Stars and other non-league sides (teams with fewer than 20 regular-season
  games) are dropped, one game a season.

## Possession count
`R/live_possession.R` rules, vectorised in `R/fourth_quarter.R` and tested equal to
`possession_states()` on the shared fixture and 3,000 random plays. A possession starts when
the side holding the ball changes; an offensive rebound continues it; when a period opens with
a play that hands the ball over, the acting side's possession is counted too. Regulation only.

Check against the box-score estimate FGA + 0.44 FTA + TOV - OREB, fit seasons: the event count
is 733,491 fourth-quarter team possessions against an estimate of 701,995 (about one more per
team per quarter); mean absolute difference 1.50 per team-game, 72% within 2. On a seeded
200-game sample: 1.55, 72%, correlation 0.78. Home and away fourth-quarter counts are equal in
7,600 games, differ by 1 in 7,871 and by 2 in 1.

## Garbage time (none existed in the repo; proposed here)
Fourth quarter only. From the first play where, before the play, the margin is at least
**25 with more than 9:00 left, 20 from 9:00 to more than 6:00, or 15 at 6:00 or less**, the rest
of that fourth quarter is dropped (possessions that start there and points scored there).
Sensitivity rules: wider 20/15/10, narrower 30/25/20. On fit seasons the main rule removes a
median 27% of a team-season's fourth-quarter possessions (range 15% to 45%); per-season and
per-team counts are in the JSON and `fourth_quarter_garbage_by_team.csv`.

## Margin buckets
Margin at the start of the fourth quarter, from the team's side. Buckets 0-5, 6-10, 11-15, 16+
as proposed. Merge rule: a cut's bucket is thin when fewer than 30 team-seasons have at least 3
games in each half under either split; the outermost thin bucket merges inward. No bucket was
thin (smallest: trailing 11-15, 189 team-seasons under first/second half). Team-games per bucket
are in the JSON. Tied games (margin 0) are in "all games" only.

## Measures, stability and verdict
- Points per possession, regulation fourth quarter, garbage time dropped: offence, defence, net.
- Opponent adjustment: subtract the first-three-quarters points per possession the opponent
  allowed (offence) or scored (defence) over its regular season, minus the league's,
  possession-weighted. Built from quarters 1-3 only.
- Same-games first-three-quarters figures and the lift (Q4 net minus Q1-3 net) alongside.
- Stability: first vs second half of the team-season by date (owner), and odd vs even cell
  games in date order (skill). Plain Pearson r at full halves; team-seasons need at least 3 games
  per half; at least 30 team-seasons; 95% interval from 1,000 team-season bootstrap resamples;
  Spearman-Brown shown and labelled. Reliability curve at 1 to 41 games per half.
- Verdict per cut and bucket, on raw net: tier of each split (rank >= 0.7, early read 0.5 to
  < 0.7, do not rank < 0.5). Same tier: that is the verdict. Different: both shown, the stated
  verdict is the lower tier, labelled "checks disagree". Adjusted figures shown beside, not
  deciding. Fewer than 30 team-seasons: too few to judge.
- Seed 556; 1,000 resamples; game bootstrap for league and team-season intervals.

## Hand-check sample
30 fit-season fourth quarters (seed 556) exported to `fourth_quarter_handcheck_games.csv` and
`fourth_quarter_handcheck_plays.csv` for reading against the play text.
