# Clutch and matchup-defence reliability (front-office#383)

Skill: stat-study v1.3. Source commit: `3b3d5c01b7cbf9939b147663bb0ce3fbd950d5d1`. Rules commit: `6481f44824dc18aa991b11edcdf03a3f1a1cbed5`. Script: `tools/clutch_reliability_study.R`, run 2027-01-01.
Base: `origin/main`. Rules: `docs/research/clutch_reliability_rules.md` / `_rules.json`; five amendments, two before any score and three after.
This study sets which clutch and matchup figures the site may rank. The statuses are applied in the same pull request, after the owner approves it.

## Answer

**Study verdict:** rank clutch usage and point-of-attack navigation; treat the unassisted share of clutch makes as an early read; do not rank the other 12 figures.

A figure is steady when a player's odd games and even games agree. Agreement is measured by a correlation, r; the bars are under Question. Each bracket gives r, its interval and the player-seasons behind it.

- **Clutch usage** can be ranked from 6 (r 0.74, 0.72 to 0.77; 1783) clutch games. The site publishes it only for players with 20 or more clutch shots, so a percentile compares those players; among them alone the bar is reached at 7 games.
- **Point-of-attack navigation** can be ranked from 60 (r 0.74, 0.71 to 0.76; 1423) matchup events. Part of that is position: among players at the same position it takes 100, and agreement there does not hold steadily above the bar.
- **Unassisted share of clutch makes** is an early read from 10 (r 0.63, 0.55 to 0.71; 250) clutch field goals made.
- **Clutch shooting, efficiency, turnovers and defensive win probability** did not reach the early-read bar at any sample measured. Neither did matchup versatility or the unassisted shot creation index, whose highest r was 0.48. Of the three win probability figures, the one that counts only a player's own events came nearest, at 0.41. Those figures describe what happened; this study does not show that they separate players.

### Owner decision, 2027-01-01

Separate from the study's verdict above, which stays as measured. The owner chose stricter minimums for both ranked figures:

- **Clutch usage: ranked from 7 clutch games,** not 6 (r 0.78, 0.76 to 0.80; 1611 player-seasons). The site scores only players with enough clutch shots, and among them agreement first reaches the ranking level at this minimum.
- **Point-of-attack navigation: ranked from 100 matchup events,** not 60 (r 0.84, 0.81 to 0.87; 354 player-seasons). Among players at the same position, agreement first reaches the ranking level at this minimum, and one minimum serves both the league and the position percentile.

**Settings after the decision:** 2 ranked, 1 early read, 12 hidden, the same counts as in the study. Navigation has no scores on the site until the published file carries each player's matchup events; the first scheduled defence build with this change adds them. The decision is in `docs/research/clutch_reliability_owner_decisions.json`, and the site's builders read it from there.

## Question

Are a player's clutch and matchup-defence figures steady enough within a season to rank him on them? Unit: player-season, NBA regular season. Seasons are named by the year they end.

- **Primary:** for each figure, the correlation across player-seasons between the two halves of a season (split-half r), at n units in each half.
- **Bars:** rank at r 0.7 or more, early read from 0.5, do not rank below that. The minimum is the first n that reaches the bar. It is n, not twice n.
- **Secondary:** first n units against the rest of the season; the same within position; the Spearman-Brown figure; the matchup figures with the site's own prior.
- **Checks:** with 2020 added; each season left out in turn. A check that gives another status is shown and does not change it.
- **Known before the rules:** no reliability figure for any of these statistics. Row counts and the three-point rule had been checked.

## Data

ESPN play-by-play and player box scores, copied from an earlier study's folder on this machine; nothing was fetched. Files and md5 hashes are in the rules JSON, and the script stops if one differs.

- Seasons scored: 2018, 2019, 2021, 2022, 2023, 2024, 2025, 2026. 2020 is left out (shutdown and bubble) and added back in one check. The season in progress is not read.
- The feed's regular season includes 15 games of All-Star-type teams, 3 with a clutch play (66 clutch shots, 349 matchup events). They were found by the review and are still in the results; see Checks.
- 4478 player-seasons, 9703 games, 4679 of them with a clutch play.
- 60291 clutch shots and 424723 matchup events (blocks, steals and shooting fouls with a known opponent).
- Clutch means the site's definition: fourth quarter or overtime, five minutes or less left, score within five before the play.

## Method

Each player's games are put in date order; odd games make one half and even games the other. Each half takes whole games until it holds n units. Every figure, including the player's own season baseline in the two "minus own" figures, uses that half's games only. Two inputs are shared between halves, both in the matchup figures: the league's season-high steal rate, which scales the navigation score, and the opponents' positions, which come from the whole season. Points with fewer than 30 player-seasons are left empty.

Intervals are percentile bootstrap at the usual ninety-five percent level, 1000 resamples of player-seasons, seed 383. The block is the player-season, 4478 of them. A player can appear in several seasons, so the intervals may be a little narrow.

The matchup figures are measured without the prior the site adds, which would make the halves agree by construction. The navigation score is also measured without its defensive plus-minus term, a small part of the score and a whole-season fit that cannot be split.

The defensive win probability figures are measured twice: with the production function as corrected by kailot-harris/NBA_analytics#739, which sets the status, and as the site showed them before that correction, kept as a record only (see Data quality). The whole study was run again with the corrected function (the rules' last amendment). Its rules were written with the first run's results known, those of the corrected figures included; the bars, grids and seasons did not change, and neither did any curve.

## Verification

- **Second derivation:** `tools/clutch_reliability_second.R` recounts shots, turnovers and matchups from the raw play-by-play and shares only the play-order function with the study. For the win probability figures it starts from the study's per-game values. 33 points checked, largest difference 0.0000, 0 with a different number of players.
- **Against production:** each season's per-game win probability tables add up to the production function's own totals (largest gap 0.0050, rounding). Production gives a total only to players with enough clutch games, so 234 to 255 of 443 to 491 players a season could be compared. For 2026, 190190 of 190190 production lineup rows were rebuilt exactly, from the feed as it was before the site's newer free-throw rule; the study itself uses the current rule.
- **Hand-check:** `clutch_reliability_handcheck.csv`, read by the agent session that ran the study, not the owner: 60 of 60 seeded clutch shots read, 0 with the wrong result, zone or assist, 0 unclear. The reader compared play text and shot type, not video.
- **Tests:** `tests/test_clutch_reliability.R`, on synthetic games.
- **Render check:** `Rscript tools/clutch_reliability_render.R --check` passes; `--selftest` shows it failing on planted errors.
- **Independent review:** `docs/research/clutch_reliability_review.md`.
- **Look-ahead test and holdout:** not applicable; nothing is predicted or tuned.

## Data quality

Over the scored seasons:

- Duplicate play numbers 0; plays with no clock 0, no score 0; clutch shots with no location 0, no shooter 0; missing box-score values 0.
- 317 player-games had a play credited but no minutes in the box score and were dropped. 42 matchup events were dropped for having no opponent position. 2 clutch games had no usable lineup.
- The stored play number is out of order for about one play in a hundred in 2020, 2025 and 2026. The feed's own order is used, as the site does.
- **The defensive win probability figures were computed wrongly until kailot-harris/NBA_analytics#739.** `R/clutch_dwpa.R` read the margin before a play without its sign and compared it with a signed margin after the play, so when the home team trailed, ordinary plays counted as large swings. The rows marked "before the fix" are those figures.

## Findings

r is at the n where it was highest, with its interval. The two "first n" columns give r, interval and player-seasons at that n.

| Figure | Counted in | Highest r, at n | Player-seasons | First n at early read | First n at rank | Verdict |
|---|---|---|---|---|---|---|
| Clutch true shooting | clutch field-goal attempts | 0.15 (-0.02 to 0.31) at 30 | 134 | not reached | not reached | do not rank |
| Clutch points per possession | clutch field-goal attempts | 0.15 (-0.02 to 0.31) at 30 | 134 | not reached | not reached | do not rank |
| Clutch minus own true shooting | clutch field-goal attempts | 0.08 (-0.09 to 0.22) at 30 | 134 | not reached | not reached | do not rank |
| Unassisted shot creation index | clutch field-goal attempts | 0.48 (0.34 to 0.60) at 30 | 134 | not reached | not reached | do not rank |
| Clutch minus own turnover rate | clutch field-goal attempts | 0.25 (0.11 to 0.39) at 30 | 134 | not reached | not reached | do not rank |
| Clutch usage | clutch games | 0.90 (0.83 to 0.95) at 20 | 36 | 3 (r 0.53, 0.50 to 0.56; 2431) | 6 (r 0.74, 0.72 to 0.77; 1783) | rank |
| Unassisted share of clutch makes | clutch field goals made | 0.67 (0.49 to 0.79) at 15 | 82 | 10 (r 0.63, 0.55 to 0.71; 250) | not reached | early read |
| Clutch rim accuracy | clutch rim attempts | 0.10 (-0.05 to 0.24) at 10 | 159 | not reached | not reached | do not rank |
| Clutch mid-range accuracy | clutch mid-range attempts | 0.24 (0.02 to 0.48) at 15 | 56 | not reached | not reached | do not rank |
| Clutch three-point accuracy | clutch three-point attempts | 0.06 (-0.19 to 0.32) at 15 | 55 | not reached | not reached | do not rank |
| Defensive win probability, hybrid | clutch games | 0.21 (-0.01 to 0.40) at 18 | 103 | not reached | not reached | do not rank |
| Defensive win probability, on court | clutch games | 0.03 (-0.01 to 0.07) at 2 | 2721 | not reached | not reached | do not rank |
| Defensive win probability, events | clutch games | 0.41 (0.27 to 0.55) at 17 | 176 | not reached | not reached | do not rank |
| Matchup versatility | matchup events | 0.37 (0.24 to 0.49) at 110 | 237 | not reached | not reached | do not rank |
| Point-of-attack navigation | matchup events | 0.90 (0.81 to 0.95) at 140 | 48 | 30 (r 0.57, 0.54 to 0.60; 2594) | 60 (r 0.74, 0.71 to 0.76; 1423) | rank |
| Hybrid, before the fix | clutch games | 0.19 (-0.08 to 0.46) at 20 | 36 | not reached | not reached | do not rank |
| On court, before the fix | clutch games | 0.15 (-0.10 to 0.41) at 20 | 36 | not reached | not reached | do not rank |
| Events, before the fix | clutch games | 0.29 (0.01 to 0.56) at 20 | 36 | not reached | not reached | do not rank |
| Versatility with the site's prior | matchup events | 0.56 (0.53 to 0.58) at 10 | 3426 | 10 (r 0.56, 0.53 to 0.58; 3426) | not reached | early read |
| Navigation with the site's prior | matchup events | 0.91 (0.83 to 0.96) at 140 | 48 | 10 (r 0.54, 0.52 to 0.57; 3426) | 40 (r 0.74, 0.72 to 0.76; 2213) | rank |

### Checks

Each cell gives the verdict the check alone would give, with its highest r.

| Figure | Verdict | Rest of season | Within position | With 2020 | Each season left out |
|---|---|---|---|---|---|
| Clutch true shooting | do not rank | do not rank (0.40) | do not rank (0.12) | do not rank (0.18) | do not rank |
| Clutch points per possession | do not rank | do not rank (0.40) | do not rank (0.12) | do not rank (0.18) | do not rank |
| Clutch minus own true shooting | do not rank | do not rank (0.33) | do not rank (0.07) | do not rank (0.11) | do not rank |
| Unassisted shot creation index | do not rank | early read (0.63) | do not rank (0.43) | do not rank (0.48) | early read or do not rank |
| Clutch minus own turnover rate | do not rank | do not rank (0.13) | do not rank (0.29) | do not rank (0.28) | do not rank |
| Clutch usage | rank | rank (0.87) | rank (0.91) | rank (0.88) | rank |
| Unassisted share of clutch makes | early read | rank (0.74) | early read (0.56) | early read (0.67) | early read |
| Clutch rim accuracy | do not rank | do not rank (0.06) | do not rank (0.17) | do not rank (0.11) | do not rank |
| Clutch mid-range accuracy | do not rank | do not rank (0.41) | do not rank (0.27) | do not rank (0.22) | do not rank |
| Clutch three-point accuracy | do not rank | do not rank (0.02) | do not rank (0.10) | do not rank (0.01) | do not rank |
| Defensive win probability, hybrid | do not rank | do not rank (0.21) | do not rank (0.20) | do not rank (0.23) | do not rank |
| Defensive win probability, on court | do not rank | do not rank (0.02) | do not rank (0.03) | do not rank (0.03) | do not rank |
| Defensive win probability, events | do not rank | do not rank (0.26) | do not rank (0.41) | do not rank (0.38) | do not rank |
| Matchup versatility | do not rank | do not rank (0.44) | do not rank (0.19) | do not rank (0.38) | do not rank |
| Point-of-attack navigation | rank | rank (0.82) | rank (0.78) | rank (0.90) | rank |

More checks were added after the review, with the results already known (the third amendment). They are exploratory and set no status; `tools/clutch_reliability_checks.R` runs them.

- **Clutch usage among the players the site scores** (1070 player-seasons with 20 or more clutch shots): r is 0.694 at 6 games (1045 player-seasons) and 0.732 at 7 (1024).
- **Without the All-Star-type games:** the three minimums stay at 6 clutch games, 60 matchup events and 10 clutch makes. Navigation within position moves to 110 events.
- **Navigation on a fixed steal-rate scale:** r is 0.707 at 60 events (1423), so the shared season high does not make the result.

Navigation within position is the weak point: r is 0.61 at 60 events, reaches the bar at 100, and is back to 0.61 at 130 (89 player-seasons).

### Detail

The Spearman-Brown figure estimates agreement for a sample twice as large. It is shown for reference and sets no status.

| Figure | Highest r, at n | Spearman-Brown | Largest n measured (player-seasons) | Halves with no figure |
|---|---|---|---|---|
| Clutch true shooting | 0.15 at 30 | 0.27 | 40 (44) | 0 |
| Clutch points per possession | 0.15 at 30 | 0.27 | 40 (44) | 0 |
| Clutch minus own true shooting | 0.08 at 30 | 0.14 | 40 (44) | 0 |
| Unassisted shot creation index | 0.48 at 30 | 0.65 | 40 (44) | 0 |
| Clutch minus own turnover rate | 0.25 at 30 | 0.41 | 40 (44) | 0 |
| Clutch usage | 0.90 at 20 | 0.95 | 20 (36) | 0 |
| Unassisted share of clutch makes | 0.67 at 15 | 0.80 | 15 (82) | 0 |
| Clutch rim accuracy | 0.10 at 10 | 0.18 | 15 (40) | 0 |
| Clutch mid-range accuracy | 0.24 at 15 | 0.39 | 15 (56) | 0 |
| Clutch three-point accuracy | 0.06 at 15 | 0.11 | 15 (55) | 0 |
| Defensive win probability, hybrid | 0.21 at 18 | 0.34 | 20 (36) | 1 |
| Defensive win probability, on court | 0.03 at 2 | 0.06 | 20 (36) | 1 |
| Defensive win probability, events | 0.41 at 17 | 0.59 | 20 (36) | 0 |
| Matchup versatility | 0.37 at 110 | 0.54 | 140 (48) | 0 |
| Point-of-attack navigation | 0.90 at 140 | 0.95 | 140 (48) | 0 |

### The games floor on the clutch page

`tools/study_clutch_def_floor.R`, the earlier study behind the 5-game floor for clutch defensive win probability, was run again with the corrected function on the 2026-27 season. Among the 181 players with 8 or more clutch games, r between odd and even games was:

| Figure | Before the fix | After the fix |
|---|---|---|
| Hybrid | 0.027 | 0.112 |
| On court | 0.006 | 0.169 |
| Events | 0.023 | 0.185 |

The same players pass the floor as before. The floor decides who is listed; it does not show that the figure is steady enough to rank. This season is in progress and sets no status here.

## What could be shown

- **Clutch usage:** percentile and z-score from 7 clutch games (owner decision above), among players with 20 or more clutch shots.
- **Point-of-attack navigation:** percentile and z-score from 100 matchup events (owner decision above). The published file does not carry that count yet, so these scores start by themselves with the first scheduled defence build that includes this change. One minimum serves both the league and the position percentile. Within a position, agreement drops back under the bar at 130 events, on 89 player-seasons, so the position percentile stays the weaker of the two.
- **Unassisted share of clutch makes:** greyed as an early read, with its sample count, from 10 makes.
- **Everything else:** the raw figure only, with no percentile or z-score.

## Limits

- Few players reach the larger samples, and those who do are the ones trusted late in close games. Agreement among them may not hold for everyone.
- Clutch attempts stand in for possessions, which the published file does not carry.
- The navigation score is measured without one of its terms, so the published score could be steadier or less steady than shown.
- Earlier studies in the sports repos differ on two points that apply here. The NBA rotation floor study put its bars on the Spearman-Brown r, which gives a minimum of twice the sample; this study puts them on the plain split-half r, as the owner decided, and shows both. Some NFL studies used the current season only; this one pools completed seasons.
- A figure can be steady and still say little about skill; this study measures steadiness only.

## Not checked

- Video of any play.
- The season in progress, apart from the games-floor study, and the playoffs.
- The win probability model itself. The study checks how steady the figures are, not whether the model behind them is right.
- The second derivation does not rebuild lineups or the intervals.
- No person has read the hand-check sample; an agent did.
- Fabrication guard: passes with no violation. It scanned the builders this change touches (`build_clutch_dataset.R`, `build_defense_dataset.R`, `tools/attach_clutch_defense_standard_scores.R`, `tools/build_leader_methodology.R`). It does not scan the study script, its library, the second derivation or the renderer.

## Reproduce

`Rscript tools/clutch_reliability_study.R` from the repo root. `CLR_ROOT` and `CLR_CACHE` point at the data; `CLR_N_BOOT` shrinks the resamples for a smoke run.
