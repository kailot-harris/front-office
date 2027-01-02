# Are WNBA clutch and defensive figures steady enough to rank players on? (front-office#384)

Skill: stat-study v1.3. Source commit: `1b9f8aef8f086fcb9c7c9e09f1f8486b57724a88`. Rules commit: `85dcfb9d368ad5a02f6fdc623c67c8e397948ea9`. Script: `tools/clutch_defense_reliability_study.R`, run 2027-01-01.

Base: `origin/main`. Rules and three dated amendments: `docs/research/clutch_defense_reliability_rules.md`. Extends the leader-card study in `docs/research/leader_reliability_study.md`.

## Answer

**Study verdict:** 7 published figures: 0 rank, 3 early read, 4 do not rank. No clutch or defensive figure is steady enough for a percentile and z-score yet.

- **Early read: clutch points per game, from 14 games played** (r 0.52, 0.45 to 0.58; 575 player-seasons). It fell short of the bar in 20% of resamples, and leaving out 2025 drops it to "do not rank". Games with no clutch play count, with no points.
- **Early read: opponents' shooting at the rim while she is on the floor, from 1000 rim shots** (r 0.51, 0.31 to 0.67; 46 players). **This one is fragile.** It clears the bar only at the largest sample, fell short in 40% of resamples, and most checks put it at "do not rank".
- **Early read: shot-position mix (`versatilityScore`), from 1000 opponent shots.** **Also fragile.** With shooters' positions matched by name it is r 0.54, 0.43 to 0.65; 130 players, and that sets the status. It falls back under the bar at larger samples (0.39 and 0.44). The published form agrees more (r 0.78, 0.70 to 0.84; 130 players), but that is not a strength: the site gives many past shooters a default position, so the score largely records which seasons she played.
- **Do not rank:** clutch shooting %, clutch points per attempt, rim attempts kept down, and defensive regularized plus-minus. None reached the early-read bar at any sample size.

"Early read" means the site may show the figure greyed, with its sample count, and without a percentile.

### Owner decision, 2027-01-01

Separate from the study's verdict above, which stays as measured. The owner chose not to show the two fragile figures as early reads:

- **Rim shooting allowed: hidden.** It reached the early-read level only at the largest sample measured, and most of the study's other checks left it below that level. (11 of 14 checks put it at "do not rank".)
- **Shot-position mix (`versatilityScore`): hidden.** Much of its agreement comes from players being given a default position, and with all positions found by name it fell back below the early-read level at larger samples.
- **Clutch points stay an early read** from 14 games played.

**Shown on the site after the decision:** 0 rank, 1 early read, 6 hidden. The decision is in `docs/research/clutch_defense_reliability_owner_decisions.json`, and the site's builders read it from there.

## Question

Are a WNBA player's clutch and defensive figures steady enough to rank her on them?

- **Primary:** the agreement (Pearson r) between two halves of a player's games, at n units in each half, and the first n that reaches each bar.
- **Bars:** rank at r of 0.7 or more, early read from 0.5, otherwise do not rank. The minimum shown is n per half, not twice n.
- **Known before the rules were set:** the leader-card study had already hidden defensive plus-minus by single season; the matching NBA and NFL studies had hidden most clutch figures. No result from this study's own tables had been seen.

## Data

ESPN play-by-play and box scores (through the wehoop package) and WNBA Stats possession and shot files already held for the daily pipeline. Nothing was fetched. The script stops if a file is missing or its md5 differs from the rules file.

- Regular seasons 2019 and 2021 to 2025 (WNBA teams only). 2020 (single-site season) and 2026 (the files stop in September) enter only in checks.
- Clutch: 11866 clutch plays by 726 player-seasons, in 686 of the 1381 games read. Clutch time is the last five minutes of the fourth quarter or overtime with the score within five points.
- Defense: 217602 possessions and 187725 shots, 69868 of them (37%) at the rim.

## Method

Each player's games are put in order; odd games make one half and even games the other. Each half takes whole games until it holds n units. Defensive plus-minus differs: it is fitted on all games of each half, and a player counts at n if both halves hold at least n. Every figure uses that half's games only. Points with fewer than 30 players are left empty.

- **Clutch figures** are tested by player-season, as the site publishes them. Clutch points are measured per game: at the same number of games, a total and a per-game figure order players the same way.
- **Defensive figures** are career figures on the site (all seasons pooled), so the career figure is tested. The single-season form is a check.
- **Position average removed.** Guards, forwards and centers have different averages, which alone would make the halves agree. The position average (and season average for clutch) is taken off each half first; the result without that step is a check.
- **Second forms.** The site's clutch shooting figures count free throws as shots, and its shot-position mix uses a default position for shooters it cannot identify. Each was also measured in a corrected form, and the lower of the two results sets the status. The minimum is the first n at which both forms reached the bar.

Intervals are percentile bootstrap at the usual ninety-five percent level, 1000 resamples of players (player-seasons for clutch), seed 384. The count is in the table.

### Changes after the rules

- **Amendment 1**, before any score: details of the script.
- **Amendment 2**, after the first results: the rules did not say which minimum applies when the second form lowers a status. The later of the two is now used. This moved the `versatilityScore` minimum from 250 to 1000 shots; no status changed.
- **Amendment 3**, after the results: one exploratory check (shots matched to the shooter's own team), which changes no status.

## Verification

- **Against production:** the study's tables were rebuilt as the site builds them and compared with the builders' own output: 116 clutch players, 201 defensive players and 206 plus-minus players, with no difference.
- **Second derivation:** `tools/clutch_defense_reliability_second.R` recomputes 25 curve points from the raw files without the study's functions or saved tables. Largest difference 0.0000; player counts differ at 0 points. Shared: the same raw files and the production ridge settings. A planted error was caught.
- **Hand-check:** 90 of 90 drawn rows read (60 late-game plays and 30 shots matched to possessions); 0 wrong. The reader was the agent session that ran the study, not a person and not an independent reader.
- **Render check:** every figure here comes from the results file; `tools/clutch_defense_reliability_render.R --check` fails on a typed number, and its `--selftest` shows each check failing on a planted error.
- **Independent review:** `docs/research/clutch_defense_reliability_review.md`.
- **Look-ahead test and holdout:** not applicable; nothing is predicted.

## Data quality

- **Defenders missing:** 29911 of 217602 possessions (13.7%) name fewer than five defenders. They are used with the defenders they name, except in defensive plus-minus, whose fit drops them.
- **Free throws counted as shots:** the feed marks free throws as shooting plays, so the published clutch shooting % is a mix of free throws and field goals.
- **Free-throw points:** the 2019 feed gives made free throws no points; the study counts one each.
- **Shooter positions:** the site's player list covers 2026 only, and a shooter not on it is counted as a small forward. The position used differs from the box-score position for 30389 of 186343 shots (16%).
- **Own-team shots:** clocks are in whole seconds, so 3592 of 187725 shots (1.9%), and 3.0% of rim shots, are matched to the neighbouring possession and counted against the shooter's own team.
- **Player names:** 421 of 429 players in the defensive files were matched to a box-score position. The others are left out of the curves.

## Findings

Columns with an interval read "r (interval) at n" or "n (r, interval; players)".

| Figure | Counted in | Highest r | Players there | First n at early read | First n at rank | Final verdict |
|---|---|---|---:|---|---|---|
| Clutch points per game (`clutchPoints`) | games | 0.53 (0.45 to 0.60) at 16 | 438 | 14 (r 0.52, 0.45 to 0.58; 575) | not reached | early read |
| Rim shooting allowed while on the floor (`rimDfgDelta`) | rim shots while on the floor | 0.51 (0.31 to 0.67) at 1,000 | 46 | 1000 (r 0.51, 0.31 to 0.67; 46) | not reached | early read |
| Shot-position mix, as published (`versatilityScore`) | opponent shots while on the floor | 0.78 (0.70 to 0.84) at 1,000 | 130 | 250 (r 0.56, 0.47 to 0.64; 238) | 750 (r 0.76, 0.69 to 0.83; 154) | early read |
| Shot-position mix, positions matched by name (second form) (`versatilityScore_named`) | opponent shots while on the floor | 0.62 (0.48 to 0.73) at 1,500 | 97 | 1000 (r 0.54, 0.43 to 0.65; 130) | not reached | early read |
| Rim attempts kept down (`rimDeterrenceIndex`) | defensive possessions | 0.18 (-0.11 to 0.52) at 3,000 | 52 | not reached | not reached | do not rank |
| Defensive regularized plus-minus (`dRapm`) | possessions per side | 0.27 (0.10 to 0.42) at 1,000 | 136 | not reached | not reached | do not rank |
| Clutch shooting %, as published (`clutchFgPct`) | shots and free throws in clutch time | 0.29 (-0.01 to 0.53) at 20 | 47 | not reached | not reached | do not rank |
| Clutch shooting %, field goals only (second form) (`clutchFgPct_fg`) | field-goal attempts in clutch time | 0.22 (0.03 to 0.41) at 10 | 105 | not reached | not reached | do not rank |
| Clutch points per attempt, as published (`clutchPpp`) | shots and free throws in clutch time | 0.11 (-0.24 to 0.41) at 20 | 47 | not reached | not reached | do not rank |
| Clutch points per attempt, field goals only (second form) (`clutchPpp_fg`) | field-goal attempts in clutch time | 0.17 (-0.03 to 0.37) at 10 | 105 | not reached | not reached | do not rank |

The final verdict of a published figure is the lower of its two forms.

### Checks

Verdict under each change, with the highest r in brackets. "Not run" means the check does not apply.

| Figure | Primary | Rest of games | Position average kept | Each season left out (range) | With 2020 | With 2026 | Single season | Centers / forwards / guards alone |
|---|---|---|---|---|---|---|---|---|
| `clutchPoints` | early read | early read (0.58) | early read (0.53) | early read or do not rank (0.50 to 0.54) | early read (0.53) | early read (0.54) | not run | early read (0.56) / early read (0.57) / early read (0.51) |
| `rimDfgDelta` | early read | do not rank (0.20) | do not rank (0.48) | early read or do not rank (0.47 to 0.69) | do not rank (0.49) | do not rank (0.47) | do not rank (0.43) | do not rank (0.08) / do not rank (0.46) / do not rank (0.46) |
| `versatilityScore` | rank | early read (0.58) | rank (0.76) | early read or rank (0.62 to 0.81) | rank (0.78) | rank (0.82) | do not rank (0.12) | do not rank (0.47) / rank (0.74) / rank (0.82) |
| `versatilityScore_named` | early read | do not rank (0.25) | early read (0.62) | early read or do not rank (0.44 to 0.65) | early read (0.54) | early read (0.56) | do not rank (0.21) | do not rank (0.10) / early read (0.62) / early read (0.60) |
| `rimDeterrenceIndex` | do not rank | do not rank (0.00) | do not rank (0.19) | do not rank (0.06 to 0.18) | do not rank (0.16) | do not rank (0.22) | do not rank (0.04) | do not rank (-0.08) / do not rank (0.09) / do not rank (0.05) |
| `dRapm` | do not rank | not run | do not rank (0.28) | do not rank (0.14 to 0.31) | do not rank (0.29) | do not rank (0.28) | not run | do not rank (0.41) / do not rank (0.34) / do not rank (0.24) |
| `clutchFgPct` | do not rank | do not rank (0.27) | do not rank (0.20) | do not rank (0.12 to 0.36) | do not rank (0.29) | do not rank (0.21) | not run | do not rank (-0.08) / do not rank (0.05) / do not rank (0.15) |
| `clutchFgPct_fg` | do not rank | do not rank (0.24) | do not rank (0.29) | do not rank (0.17 to 0.27) | do not rank (0.22) | do not rank (0.25) | not run | do not rank (0.03) / do not rank (-0.04) / do not rank (0.21) |
| `clutchPpp` | do not rank | do not rank (0.25) | do not rank (0.10) | do not rank (0.09 to 0.23) | do not rank (0.11) | do not rank (0.15) | not run | do not rank (-0.12) / do not rank (-0.00) / do not rank (0.16) |
| `clutchPpp_fg` | do not rank | do not rank (0.15) | do not rank (0.21) | do not rank (0.10 to 0.21) | do not rank (0.17) | do not rank (0.21) | not run | do not rank (-0.03) / do not rank (-0.09) / do not rank (0.17) |

Checks that give another answer than the primary:

- **Clutch points:** "do not rank" without 2025. All other checks agree.
- **Rim shooting allowed:** "do not rank" for the rest of the games, with the position average kept, with 2020 or 2026 added, by single season, for each position alone, and without any one of 2019, 2021, 2024.
- **Shot-position mix, as published:** "early read" for the rest of the games and without 2019; "do not rank" by single season and for centers alone.
- **Shot-position mix, by name:** "do not rank" for the rest of the games, by single season, for centers alone, and without any one of 2019, 2022, 2023.
- **Rim attempts kept down:** the site counts her missed games as off the floor. That form reaches 0.48, also "do not rank".

**Exploratory (not in the rules):** with own-team shots removed, rim shooting allowed falls from 0.507 to 0.476 at 1000 rim shots and would be "do not rank" (highest 0.491). The shot-position mix barely moves (0.777 to 0.772; by name 0.545 to 0.549).

**Exploratory checks by the independent reviewer (not in the rules; no status changes).** Figures: `docs/research/clutch_defense_reliability_review_checks.json`.

- **Rim shooting allowed, other ways to split the games:** over 200 random splits at 1000 rim shots the mean r is 0.40 (middle ninety percent 0.23 to 0.58). Only 18% of them reach the early-read bar.
- **Clutch points, other ways to split the games:** over 40 random splits at 14 games the mean r is 0.51 (range 0.42 to 0.57), and 50% reach the bar.
- **Shot-position mix, default positions:** the default covers 46% of shots in 2019 and 6% in 2025. A player's share of such shots has a split-half r of 0.91 and a correlation of -0.94 with the published score. With it removed, the published form falls from 0.78 to 0.15.
- **Shot-position mix, seasons played:** with the league's shooter mix of her seasons removed, r is -0.15 as published and 0.39 by name, both "do not rank".

### Detail

Spearman-Brown is the agreement expected from both halves together; it does not set a status.

| Figure | Spearman-Brown at the highest r | Largest n (players) | Interval of first n at early read | Resamples short of early read | Halves with no figure |
|---|---:|---|---|---:|---:|
| `clutchPoints` | 0.69 | 16 (438) | 8 to not reached | 20% | 0 |
| `rimDfgDelta` | 0.67 | 1,000 (46) | 400 to not reached | 40% | 28 |
| `versatilityScore` | 0.87 | 3,000 (41) | 100 to 500 | 0% | 27 |
| `versatilityScore_named` | 0.76 | 3,000 (41) | 500 to 2000 | 2% | 27 |
| `rimDeterrenceIndex` | 0.30 | 4,000 (30) | 3000 to not reached | 97% | 17 |
| `dRapm` | 0.42 | 3,500 (31) | 3000 to not reached | 95% | 21 |
| `clutchFgPct` | 0.45 | 20 (47) | 20 to not reached | 95% | 0 |
| `clutchFgPct_fg` | 0.36 | 15 (33) | not reached | 100% | 0 |
| `clutchPpp` | 0.20 | 20 (47) | not reached | 99% | 0 |
| `clutchPpp_fg` | 0.29 | 15 (33) | not reached | 100% | 0 |

## What could be shown

- Clutch points as an early read, greyed, with the sample count. The two fragile defensive figures stay hidden by the owner decision above. Neither page has a score view today.
- A clutch-points early read needs the number of games played per player, which that page's data does not hold yet. It should show points per game; the page now shows a season total.

## Limits

- "While on the floor" describes five players together. It does not show what one defender did.
- The defensive results are for career samples. By single season none of the three shot-based figures reaches a bar.
- A player appears in several seasons of the clutch figures, so those intervals may be a little narrow.
- The checks for one position alone end below 1000 rim shots, where the full group first reaches the bar, so they could not have confirmed it.
- Few players reach the largest defensive samples, and they are long-serving regulars.

## Not checked

- No person or independent reader has read the hand-check sample; the session that ran the study did.
- Whether names in the defensive files were matched to the right player beyond the site's own list, which agrees for 234 of 234 shared players.
- The playoffs.
- Fabrication guard: 0 violations. 5 hits in the study script, all seeded draws that write no site data, are covered by an owner-approved entry in the front-office list. Files under `docs/research` are not scanned by it.

## Reproduce

`Rscript tools/clutch_defense_reliability_study.R` from the repo root. `CDR_ROOT` points at the folder that holds the data; `CDR_N_BOOT` shrinks the resamples for a smoke run.
