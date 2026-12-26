# Arena effect on defensive shot figures (NBA_analytics#626)

Skill: stat-study v1.3. Source commit: `29fc651456efc6b0259b6423e48b6feff5b4058d`. Rules commit: `29fc651456efc6b0259b6423e48b6feff5b4058d`. Script: `tools/arena_effect_study.R`.
Base: `main`. Rules: `docs/research/arena_effect_rules.md` / `_rules.json`; one amendment (an exploratory check added after the results were seen).
Research only: nothing here changes the pipeline or the site.

## Answer

Where opponents shoot near the basket looks like a steady team trait until home and road games are compared; then much of the agreement goes away. (Here r is the correlation across teams between two halves of a season; higher means closer agreement.) A team's opponents' rim share agrees well between its odd and even games (r 0.82) and much less between its home and road games (r 0.42). The difference is -0.41 (95% interval -0.56 to -0.26; 30 franchise blocks, 240 team-seasons): **worse**. The paint share (-0.48, -0.58 to -0.36: worse) and expected eFG% from zones (-0.38, -0.46 to -0.26: worse) show the same pattern; rim accuracy shows it too (-0.19, -0.31 to -0.06: worse, by less than the difference that matters). The three shares farther from the basket do not get that verdict.

The home team's own shots show the same building gap as its opponents' shots (rim share r 0.83, 0.72 to 0.88). Taking that gap out raises the home/road agreement of rim share to 0.63 (better, by less than the difference that matters) and of paint share to 0.59 (better, by less than the difference that matters), but that adjustment shares road games with the figure it is tested on, which raises the result. In an exploratory check with no shared games, rim share goes from 0.42 to 0.55 (0.43 to 0.67) and paint share from 0.39 to 0.44 (0.33 to 0.55). So an adjusted rim share might do as an early read; paint share does not reach that bar.

**Study verdict:** on home/road agreement, do not rank opponents' rim share, paint share or rim accuracy as published. The study cannot say whether the gap comes from how a building records shots or from how teams shoot there.

## Question

Do a team's defensive shot-zone and accuracy figures agree between its home and road games as well as between its odd and even games, and if not, does the team's own home/road gap account for the difference? Unit: team-season, NBA regular season. Seasons are named by the year they end.

- **Primary:** r(home, road) minus r(odd, even) for opponents' rim share, centred within season.
- **Secondary:** the same for ten other measures; the change after the adjustment; the team's own gap against its opponents'; the previous season's gap; the same on NBA Stats locations; the size of the change to player rim shift. These are not corrected for the number read.
- **Smallest difference that matters:** 0.1 in r, half the distance between the early-read and ranked bars.
- **Blocks:** franchise (30) and team-season (240). **Checks:** each season left out in turn, and without shots at ESPN's default location.
- **Rehearsal:** synthetic data only.
- **Known before the rules:** the exploration of the 2026 and 2027 seasons prompted this study, so the direction was expected. Odd/even figures had also been seen on a file that included 2024. All are listed in the rules JSON.

## Data

ESPN play-by-play and, for the same games, NBA Stats shot files, both copied from earlier studies' folders with the owner's permission; nothing was fetched. Files and their md5 hashes are in the rules JSON; the script stops if one differs.

- Seasons scored: 2017, 2018, 2019, 2021, 2022, 2023, 2024, 2025. 2020 is dropped (shutdown and bubble).
- 1703861 shots in 9688 games.
- Seasons after the rules' eight are shown beside the results, never pooled.
- Neutral-site games stay with the listed home team (the files name no venue). Toronto's 2021 home games were in Tampa.

## Method

Zones are the five the site uses. The odd/even split alternates by date within home games and within road games, so each half has the same mix of buildings and, within a game or two, the same number of games as a home or road half.

The adjustment takes the team's own share at home minus its own share on the road, centres it within the season, multiplies by the part of its variance that is not chance, and subtracts the result from what opponents did in that building. It never uses the opponents' shots on the road. It does use the team's own road shots, from the same games as the opponents' road figure it is tested against, so anything both teams share in those games (a building's habits, the pace) raises the adjusted agreement. The exploratory check below removes that overlap.

Intervals: 95% percentile bootstrap, 1000 resamples, seed 626. Tables show franchise blocks; the verdicts use both block choices and every check.

## Verification

- **Second derivation:** `tools/arena_effect_second_derivation.R` starts from the raw ESPN files and shares no function with `R/arena_effect.R` (only `readRDS` and `cor`). It covers rim and paint share: 12 figures, largest difference 0.0000. With `--plant` (rim limit moved in one season) it fails, as it should.
- **Hand-check:** `arena_effect_handcheck.csv`, read by the agent session that ran the study, not the owner, with a note per shot; 30 seeded shots from the scored seasons and 30 from the season in progress; 60 read, 0 with the wrong points or zone. The reader compared play text, shot type and recorded location, not video.
- **Tests:** `tests/test_arena_effect.R`, with planted building effects and planted errors; `tools/arena_effect_rehearsal.R` runs the whole script on synthetic files.
- **Render check:** `Rscript tools/arena_effect_render.R --check` passes; `--selftest` shows it failing on planted errors.
- **Independent review:** `docs/research/arena_effect_review.md`.
- **Look-ahead test and holdout:** not applicable; nothing is predicted or tuned.

## Data quality

- 2432 shots from exhibition teams dropped; no shot lacked a zone.
- Shots at ESPN's default location: 3.4% to 7.0% of a season. Without them the primary difference is -0.40; rim accuracy moves more, from -0.19 to -0.27.
- One scored season is four games short of a full schedule and two have one game more; the results JSON lists games by season.
- NBA Stats games matched to ESPN games by the score pattern of both teams: 9639 of 9690.
- Two or three points come from the recorded points where there are any, else the make's points, the play text and the location; error rates are in the rules.

## Findings

### Home/road against odd/even agreement

Intervals: 95%, 30 franchise blocks. The last column is the smallest difference the data could tell from zero.

| Measure | r odd/even | r home/road | Difference | Verdict | Detectable |
|---|---|---|---|---|---|
| Rim share | 0.82 | 0.42 | -0.41 (-0.56 to -0.26) | worse | 0.15 |
| Paint share (outside the rim zone) | 0.85 | 0.37 | -0.48 (-0.58 to -0.36) | worse | 0.11 |
| Mid-range share | 0.62 | 0.58 | -0.04 (-0.11 to 0.04) | cannot be told apart | 0.08 |
| Corner three share | 0.80 | 0.74 | -0.05 (-0.11 to 0.02) | cannot be told apart (checks disagree) | 0.06 |
| Above-the-break three share | 0.73 | 0.69 | -0.04 (-0.11 to 0.02) | cannot be told apart | 0.07 |
| Rim accuracy | 0.56 | 0.37 | -0.19 (-0.31 to -0.06) | worse, by less than the difference that matters | 0.13 |
| Paint accuracy | 0.26 | 0.13 | -0.14 (-0.27 to 0.00) | cannot be told apart (checks disagree) | 0.13 |
| Mid-range accuracy | 0.16 | 0.24 | +0.08 (-0.03 to 0.21) | cannot be told apart (checks disagree) | 0.12 |
| Corner three accuracy | 0.17 | 0.06 | -0.11 (-0.22 to 0.00) | cannot be told apart (checks disagree) | 0.12 |
| Above-the-break three accuracy | 0.22 | 0.11 | -0.10 (-0.25 to 0.04) | cannot be told apart (checks disagree) | 0.14 |
| Expected eFG% from zones only | 0.84 | 0.46 | -0.38 (-0.46 to -0.26) | worse | 0.10 |

The primary difference stays below zero in all 20 pre-set checks; the interval end nearest zero in any of them is -0.23.

### The team's own gap, and the adjustment

"Own gap r" compares the team's own home-minus-road gap with its opponents' gap in the same games. "Previous season" uses the own gap from the season before, so no game is shared (180 team-seasons).

| Measure | Own gap r | Previous season | r home/road, adjusted | Change | Verdict | Detectable |
|---|---|---|---|---|---|---|
| Rim share | 0.83 (0.72 to 0.88) | 0.68 (0.51 to 0.77) | 0.63 | +0.22 (0.10 to 0.34) | better, by less than the difference that matters | 0.12 |
| Paint share (outside the rim zone) | 0.85 (0.78 to 0.90) | 0.65 (0.49 to 0.76) | 0.59 | +0.22 (0.13 to 0.30) | better, by less than the difference that matters | 0.09 |
| Mid-range share | 0.54 (0.39 to 0.63) | 0.41 (0.27 to 0.52) | 0.70 | +0.12 (0.06 to 0.17) | better, by less than the difference that matters | 0.06 |
| Corner three share | 0.43 (0.25 to 0.55) | 0.39 (0.19 to 0.52) | 0.78 | +0.04 (0.01 to 0.08) | cannot be told apart (checks disagree) | 0.03 |
| Above-the-break three share | 0.29 (0.14 to 0.42) | 0.22 (0.05 to 0.37) | 0.71 | +0.02 (0.00 to 0.06) | cannot be told apart | 0.03 |
| Rim accuracy | 0.43 (0.24 to 0.57) | 0.36 (0.14 to 0.54) | 0.41 | +0.05 (0.00 to 0.11) | cannot be told apart (checks disagree) | 0.06 |
| Paint accuracy | 0.36 (0.22 to 0.48) | 0.28 (0.12 to 0.42) | 0.18 | +0.06 (0.00 to 0.15) | cannot be told apart (checks disagree) | 0.08 |
| Mid-range accuracy | 0.01 (-0.10 to 0.12) | 0.10 (-0.06 to 0.25) | 0.25 | +0.01 (-0.01 to 0.03) | cannot be told apart | 0.02 |
| Corner three accuracy | 0.13 (0.00 to 0.25) | -0.19 (-0.33 to -0.06) | 0.07 | +0.01 (0.00 to 0.04) | cannot be told apart | 0.03 |
| Above-the-break three accuracy | 0.01 (-0.12 to 0.14) | -0.04 (-0.20 to 0.12) | 0.11 | -0.00 (-0.02 to 0.00) | cannot be told apart | 0.01 |
| Expected eFG% from zones only | 0.86 (0.78 to 0.91) | 0.70 (0.55 to 0.80) | 0.72 | +0.26 (0.17 to 0.35) | better | 0.09 |

Taking the gap out moves a team's season rim share by 1.0 percentage points on average and at most 5.4; paint share by 0.9 and at most 4.5.

### Exploratory: the adjustment with no shared games

Added after the results were seen (see the amendment in the rules), so it carries no verdict. It uses the previous season's own gap in place of this season's, on 180 team-seasons (30 franchise blocks). Buildings can change between seasons, so it may understate a good adjustment, as the main version overstates one.

| Measure | r home/road before | After | Change |
|---|---|---|---|
| Rim share | 0.42 | 0.55 (0.43 to 0.67) | +0.13 (0.04 to 0.23) |
| Paint share (outside the rim zone) | 0.39 | 0.44 (0.33 to 0.55) | +0.06 (-0.02 to 0.12) |
| Mid-range share | 0.57 | 0.65 (0.58 to 0.71) | +0.08 (0.04 to 0.11) |
| Corner three share | 0.74 | 0.76 (0.69 to 0.81) | +0.02 (-0.02 to 0.06) |
| Above-the-break three share | 0.68 | 0.69 (0.59 to 0.77) | +0.00 (-0.01 to 0.02) |
| Rim accuracy | 0.37 | 0.41 (0.25 to 0.55) | +0.04 (-0.02 to 0.09) |
| Expected eFG% from zones only | 0.46 | 0.61 (0.53 to 0.70) | +0.15 (0.07 to 0.23) |

### Rim share by season

| Season | r odd/even | r home/road | Own gap r | r home/road, adjusted |
|---|---|---|---|---|
| 2017 | 0.79 | 0.68 | 0.75 | 0.82 |
| 2018 | 0.69 | 0.49 | 0.59 | 0.52 |
| 2019 | 0.89 | 0.60 | 0.78 | 0.75 |
| 2021 | 0.87 | 0.28 | 0.80 | 0.41 |
| 2022 | 0.83 | 0.62 | 0.80 | 0.70 |
| 2023 | 0.87 | 0.34 | 0.83 | 0.58 |
| 2024 | 0.75 | 0.24 | 0.94 | 0.71 |
| 2025 | 0.87 | 0.36 | 0.91 | 0.73 |
| 2026 (explored before the rules) | 0.89 | 0.37 | 0.86 | 0.78 |
| 2027 (in progress) | 0.74 | 0.16 | 0.82 | 0.58 |

### Tiers under each test (for the owner, not applied)

Tiers use the point figures only and carry no uncertainty; several sit close to a bar. The adjusted column uses the main adjustment, with its shared road games, so read it as an upper limit. Adjusted mid-range share agrees more closely home to road than odd to even (+0.08, 0.02 to 0.14; 30 franchise blocks), another sign that the adjusted r runs high.

| Measure | Odd/even alone | Lower of odd/even and home/road | Same, adjusted |
|---|---|---|---|
| Rim share | ranked | hidden | early read |
| Paint share (outside the rim zone) | ranked | hidden | early read |
| Mid-range share | early read | early read | early read |
| Corner three share | ranked | ranked | ranked |
| Above-the-break three share | ranked | early read | ranked |
| Rim accuracy | early read | hidden | hidden |
| Paint accuracy | hidden | hidden | hidden |
| Mid-range accuracy | hidden | hidden | hidden |
| Corner three accuracy | hidden | hidden | hidden |
| Above-the-break three accuracy | hidden | hidden | hidden |
| Expected eFG% from zones only | ranked | hidden | ranked |

### NBA Stats locations, same games

The pattern is not particular to ESPN's coordinates. The last column compares the two sources' own gaps: they agree so closely that both may carry the same original recording. This rules out a fault in ESPN's conversion, not a recording habit both sources share.

| Measure | r odd/even | r home/road | Difference | Verdict | Detectable | r between sources |
|---|---|---|---|---|---|---|
| Rim share | 0.84 | 0.39 | -0.45 (-0.60 to -0.31) | worse | 0.15 | 0.98 |
| Paint share (outside the rim zone) | 0.85 | 0.34 | -0.51 (-0.62 to -0.38) | worse | 0.12 | 0.98 |
| Mid-range share | 0.62 | 0.56 | -0.06 (-0.14 to 0.03) | cannot be told apart | 0.08 | 0.97 |
| Corner three share | 0.83 | 0.76 | -0.07 (-0.14 to 0.00) | cannot be told apart (checks disagree) | 0.07 | 0.99 |
| Above-the-break three share | 0.75 | 0.68 | -0.07 (-0.14 to 0.00) | cannot be told apart (checks disagree) | 0.07 | 0.99 |
| Rim accuracy | 0.59 | 0.32 | -0.27 (-0.41 to -0.12) | worse, by less than the difference that matters | 0.15 | 0.97 |
| Paint accuracy | 0.33 | 0.11 | -0.22 (-0.33 to -0.11) | worse, by less than the difference that matters | 0.12 | 0.94 |
| Mid-range accuracy | 0.08 | 0.21 | +0.13 (0.02 to 0.26) | cannot be told apart (checks disagree) | 0.12 | 0.95 |
| Corner three accuracy | 0.19 | 0.07 | -0.12 (-0.22 to -0.01) | cannot be told apart (checks disagree) | 0.12 | 0.99 |
| Above-the-break three accuracy | 0.24 | 0.13 | -0.11 (-0.25 to 0.02) | cannot be told apart (checks disagree) | 0.13 | 0.99 |
| Expected eFG% from zones only | 0.86 | 0.44 | -0.42 (-0.51 to -0.30) | worse | 0.11 | 0.98 |

### Player rim shift, 2026

Player on-floor minus off-floor rim share barely moves when the gap is taken out: across 445 players with 500 or more shots faced, r between the two versions is 0.993 and the largest change is 1.7 percentage points (standard deviation of the shift itself: 2.4). On and off minutes share the same buildings.

## What could be shown

Recommendations for the owner, not changes:

- Hide team rim and paint shares on the site. On `main` they are still shown, mostly as ranked; a separate open pull request holds them back, and rim accuracy with them.
- Rim share could come back adjusted, as an early read at most, after a test on games the adjustment has not used. Paint share should stay hidden.
- Rim accuracy: on the lower of the two tests it is below the early-read bar, with or without the adjustment.
- Add a home/road check beside odd/even in the skill for any figure built from shot locations.
- Mid-range and three-point shares need no change to their tier on the odd/even test; the lower-of-both table shows where a stricter rule would move one.

## Limits

- The study measures a gap by building. It does not separate recording from play: a team and its opponents could both shoot differently in one arena.
- Home and road defence can differ for other reasons, which also lower home/road agreement.
- The arena shot-location study found that the site's conversion of ESPN positions probably puts the hoop about a foot too far up the court. That moves which shots count as rim shots. A later rough rerun of rim and paint share with the hoop moved, not committed and not reviewed, gave the same picture: good odd/even agreement, weak home/road agreement.
- For the same reason, the point called ESPN's default location is probably the hoop itself, so the check that drops it may remove real shots at the rim.
- The main adjustment shares road games with the figure it is tested on, so its gains are too large by an amount this study can only estimate. The check with no shared games was added after the results were seen.
- Adjusted agreement for rim share is still lower than odd/even agreement by -0.19 (-0.28 to -0.10; 30 franchise blocks), so the gap found here does not account for all of the difference.
- Expected eFG% here uses zones only; it is not the site's shot-quality figure.

## Not checked

- Video of any shot, or who recorded it.
- The site's own shot-quality figure (`R/team_shot_quality.R`), beyond the zone-only version.
- Neutral-site games separately.
- The second derivation does not cover the accuracy measures, expected eFG%, the outer zones, the intervals or the NBA Stats figures.
- Playoffs.
- The live site; the tiers it shows were read from the files on `main`.
- Fabrication guard: run and passed, but this study's files are not scanned (it covers pipeline, build and site-writer scripts only).

## Reproduce

`Rscript tools/arena_effect_study.R` from the repo root, with the data files in `cache/arena/`. `ARENA_N_BOOT` shrinks the resamples for a smoke run.
