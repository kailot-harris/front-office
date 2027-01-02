# Clutch and defense reliability: rules

Skill: stat-study v1.3. Issue: kailot-harris/front-office#384. Seed: 384. Written 2027-01-01, before any outcome was scored.
Base: `origin/main 7f43abd27c62f1fcc0486f3449d0aee21394896a`. Machine form, with every file's size and md5 and every grid: `clutch_defense_reliability_rules.json`.

**Question.** Are a WNBA player's clutch and defensive figures steady enough to rank her on them?

**Unit.** Clutch figures: player-season; defensive figures: player, over all seasons pooled, as the site publishes them. The defensive figures on the site are career figures: they pool every season in the files, so the career figure is the one tested. By single season is a check.

**Population.** WNBA regular season, WNBA teams only (no exhibition teams). Seasons 2019 and 2021 to 2025. 2020 (bubble season), added back in one check. 2026 (the file stops on 2026-09-12), added in one check.

**Halves.** Games in date order (defensive files have no date: game id order); odd = half A, even = half B, counted over the games in which the player has a row in the table. Each half is walked in whole games until its cumulative units reach n. Defensive RAPM: the league's games are numbered in game id order, one ridge fit on the odd and one on the even games, and n is the smallest of the player's four offensive and defensive possession counts.

**Statistics.**

| Statistic | Counted in | Figure in each half |
|---|---|---|
| `clutchFgPct` | clutch_attempts | as published: made shooting plays / shooting plays x 100 in clutch time; the feed counts free throws as shooting plays |
| `clutchPpp` | clutch_attempts | as published: points / shooting plays in clutch time, free throws included in both |
| `clutchPoints` | games | clutch points per game played (at a fixed number of games a total and a per-game figure order players the same way) |
| `clutchFgPct_fg` | clutch_fga | made field goals / field-goal attempts x 100; free throws left out |
| `clutchPpp_fg` | clutch_fga | points on field goals / field-goal attempts; free throws left out |
| `rimDfgDelta` | rim_shots | made / attempted shots of 4 feet or less while on the floor x 100, minus the league figure (a constant) |
| `rimDeterrenceIndex` | defensive_possessions | max(0, team rim attempts per 100 possessions with him off the floor minus the same with him on), same half's games |
| `versatilityScore` | defended_shots | entropy of the shooter-position shares of shots taken while on the floor / log 5 x 100; shooter positions as published (a shooter missing from the id crosswalk counts as SF) |
| `versatilityScore_named` | defended_shots | the same with shooter positions matched by player name instead of the crosswalk; shooters without a match left out |
| `dRapm` | possessions_per_side | defensive coefficient x -100 of the production ridge fit, fitted on each half's games |

**Clutch time.** Fourth quarter or overtime, 5:00 or less on the clock, score within 5 after the play (as build_clutch_dataset.r). Points: a made free throw = 1 point, another made shot = score_value (the 2019 feed gives made free throws a score_value of 0).

**Rim deterrence.** Each game counts the team's possessions and rim attempts in the games she played. The site also counts the team's games she missed, and the team she played most for; that form is a check, by threshold of possessions per half.

**Centring.** The site gives a percentile among the league and among guards, forwards or centers. Without centring, the position averages alone would make the halves agree. So the primary r is taken after subtracting the position-group mean from each half. Position: the one most often given in the box scores; defensive files are matched to it by player name, and players without a match are counted and left out of the centred curve.

**Primary.** Split-half Pearson r by n units per half after subtracting the position-group mean (G, F, C; and season for player-seasons) from each half, and the first grid value at which it reaches each bar. 1000 resamples of players (player-seasons for clutch). Points with under 30 players are left empty. Bars: 0.7 ranked, 0.5 early read, below 0.5 everywhere hidden. The minimum is n, not 2n.

**Secondary.**
- plain r without centring
- rest-of-sample r (first n units against the remaining games)
- Spearman-Brown figure at 2n
- defensive figures by player-season
- the two field-goal-only clutch figures
- versatility with shooter positions matched by name

**Checks.**
- uncentred r
- rest of sample
- each season left out in turn
- 2020 added
- 2026 to date added
- each position alone
- player-season form of the three shot-based defensive figures
- rim deterrence with the site's own team totals (team games she missed count as off the floor)

**How the status is set.**
- The primary curve gives the status and the minimum.
- clutchFgPct and clutchPpp: ranked or early read only if the field-goal-only figure also reaches that bar; otherwise the lower of the two.
- rimDeterrenceIndex: the lower status of the primary and the site-total form.
- versatilityScore: the lower status of the published and the name-matched form.
- Other checks are reported and do not change a status; one that gives a different status is named.

**Already known.**
- leader_reliability_study_results.json (issue 267): field-goal % r 0.56 at 100 attempts, 3-point % 0.04 at 50, defensive RAPM by single season r 0.14 to 0.18 up to 500 possessions per side and 0.31 at 1,000 (hidden)
- NBA study front-office#383: clutch efficiency figures hidden (highest r 0.15 to 0.48), versatility hidden (0.37)
- NFL study front-office#386: clutch figures hidden
- No figure from this study's own tables has been seen; row counts, missing values and box-score agreement have

**Smallest difference.** n/a (reliability study).

**Rehearsal.** Synthetic tables (tests/test_clutch_defense_reliability.R) and a walk through the script with every measured total replaced by random numbers, kept outside the repository.

**Data.** ESPN play-by-play and box scores through wehoop; WNBA Stats possessions and shots; files already held for the daily pipeline; nothing fetched. The script fetches nothing and stops if a file is missing or its md5 differs. Missing and dropped rows are counted and reported.

## Amendment 1 (2027-01-01, 15:20 EST)

Written before any score: no split-half figure has been computed or printed. Seen by now: row counts, missing values, name matches.

1. **Matching players by name.** The WNBA Stats files (possessions, shots) hold surnames only, so "matched by player name" means surname, team and season against the box scores. A surname shared by two players on one team in one season matches nobody there, and a player whose seasons point to two people matches nobody. Of 429 players in those files 421 match, 6 share a surname with a teammate, 1 points to two people and 1 has no match. Where the site's id crosswalk (2026 players only) also covers a player, the two agree for 234 of 234. The 8 others are counted, left out of the centred curves, and left out as shooters in `versatilityScore_named`.
2. **2026 possessions.** The possession file for 2026 is partial: 13,543 of that season's shots match no possession, none in 2019 to 2025. This touches only the "2026 to date added" check.
3. **Rim deterrence, site-total form.** Halves: the league's regular-season games in game id order, odd against even. Each half counts all her possessions and rim attempts in those games, and every game of the team she defended most shots for (over the seasons used), whether she played or not. Points: players with at least n possessions in both halves.
4. **Defensive RAPM.** The two halves are one model fit each, so there is no rest-of-sample form. A season is left out, or added, by refitting both halves without or with it. The 1000 resamples draw players from the fitted halves; the fits are not repeated.
5. **Defensive figures over pooled seasons.** A season is left out, or added, by removing or adding its games before they are numbered and split.

## Amendment 2 (2027-01-01, 15:35 EST)

Written after the full run was seen (results committed in `8bf650f`, source commit `3726717`).

**Minimum when a second form lowers the status.** The rules take the lower status of two forms and the minimum from the primary curve. They do not say what happens when the second form reaches the bar later than the primary. That is the case for `versatilityScore`: the published form reaches the early-read bar at 250 defended shots, the name-matched form at 1,000. A minimum of 250 would show a figure at a count where the form that set its status is still under the bar. The minimum is now the first n at which both forms have reached the bar.

- Old result: `versatilityScore` early read from 250 defended shots.
- New result: `versatilityScore` early read from 1,000 defended shots.
- No curve, status or other minimum changes. The old minimum stays in the results file as `primary_only_minimum`.

## Amendment 3 (2027-01-01, 15:45 EST)

Written after the full run and Amendment 2 were seen (results committed in `fbbe00d`, source commit `1b9f8ae`), and after the new figures below were seen.

**Added check (exploratory): shots given to the shooter's own team.** The site gives each shot to a possession by the clock, in whole seconds. At the change of a possession some shots land in the neighbouring one, where the shooter's own team is defending. That is 3,592 of 187,725 shots and 2,065 of 69,868 rim shots. `tools/clutch_defense_reliability_second.R` with `CDR_DROP_OWN=1` leaves them out and recomputes the three shot figures. The numbers are in `clutch_defense_reliability_own_team_check.csv`.

- `rimDfgDelta` at 1,000 rim shots: old 0.507, without those shots 0.476. Without them no point reaches 0.5 and it would be hidden.
- `versatilityScore` at 1,000 defended shots: old 0.777, without 0.772. Matched by name: old 0.545, without 0.549. Same status.
- `rimDeterrenceIndex`: hidden either way.

This check was not in the rules, so it changes no status. The write-up reports it beside the `rimDfgDelta` result.
