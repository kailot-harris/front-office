# Rules: arena effect on defensive shot figures (NBA_analytics#626)

Skill: stat-study v1.3. Issue and seed: 626. Date: 2026-12-25. Base: origin/main eb6b68e8. Machine-readable copy: `arena_effect_rules.json`. Research only.

- **Question:** Do a team's defensive shot-zone and accuracy figures agree between its home games and its road games as well as they agree between its odd and even games, and if not, does the team's own home/road gap account for the difference?
- **Unit and population:** team-season; NBA regular season, ESPN play-by-play. All figures and verdicts use seasons_fresh only. 2025-26 (already explored) and 2026-27 (in progress) are shown beside them, never pooled. 2019-20 dropped (shutdown and bubble). Seasons are named by the year they end.
- **Measures:** share of attempts and accuracy in the five published zones, and zone-only expected effective field-goal percentage.
- **Odd/even split:** date order, alternating separately within home and within road games, so both halves hold the same mix of buildings; same games per half as home/road
- **Primary:** r(home, road) minus r(odd, even) of opponents' rim share across team-seasons, values centred within season (`share_rim`).
- **Secondary:**
  1. the same difference for the other ten measures
  2. adj_gain, all eleven: change in r(home, road) after subtracting from the opponents' home figure the team's own home-minus-road gap (centred, times its signal share of variance)
  3. r_gap, all eleven, with intervals: the team's own home-minus-road gap against its opponents'
  4. previous season's own gap against this season's opponents' gap (different games)
  5. the same figures on NBA Stats coordinates for the same games, and r between the two sources' own gaps
  6. 2025-26 player on-floor minus off-floor rim share: size of the change when the building effect is removed
- **Many measures:** eleven measures are read; one is primary. Secondary verdicts are not corrected for the number read.
- **Smallest difference that matters:** 0.1 in r, half the 0.2 distance between the early-read (0.5) and ranked (0.7) bars.
- **Blocks:** franchise, 30 blocks: a building's effect can last across seasons; team-season, 240 blocks. 1000 resamples.
- **Checks:** each of the eight seasons left out in turn; without shots at ESPN's default location, raw (25, 0). Section 11 words need both blocks crossed with every check to agree. The second check applies to ESPN data only; NBA Stats verdicts use the blocks and the seasons left out.
- **Tiers:** Reported for the owner, not applied: a measure's tier from odd/even alone, from the lower of odd/even and home/road, and the same after the adjustment (bars 0.5 and 0.7 at 41 games a half; 36 in 2020-21).
- **What would count:** If the primary difference is worse, the odd/even tier overstates how well the figure describes a team anywhere but its own building. If it cannot be told apart, the published rim share needs no building caveat from this study. The study cannot say whether a gap comes from how shots are recorded or how teams shoot in a building.
- **Shot value:** Two or three points: the recorded attempt value where present (complete from 2024-25), else a make's points, else three if the play text says so or the recorded location is beyond the arc, else two. The text alone misses some threes, unevenly by building (up to 5.9% of misses in one building in 2025-26); with the location, checked against recorded values, at most 0.3% are wrong in any season and 0.7% in any building (0.4% outside 2016-17).
- **Neutral sites:** The files have no venue field; neutral-site games stay with the listed home team. Toronto's 2020-21 home games were in Tampa.
- **Rehearsal:** synthetic only: tests/test_arena_effect.R, and the whole study script on synthetic files (tools/arena_effect_rehearsal.R)
- **Known scores:** all exploratory figures are in the JSON under `known_scores`. The five-zone and finer-zone results on 2025-26 and 2026-27 prompted this study, so its direction was expected.
  - 2023-24: odd/even agreement of opponents' zone shares was scored on a 2023-24 NBA Stats shot file pooled with 2025-26 (no home/road figure). 2023-24 is therefore not fully unseen; the season-left-out check without it is reported.
- **Data:** 20 files, sizes and md5s in the JSON (`data_files`); copied from earlier studies' folders with the owner's permission; nothing fetched.

## Amendment 1 (2026-12-25, 22:42 local)

- **Seen by then:** every result in `arena_effect_study_results.json`, and the independent reviewer's own version of the check below (rim share home/road r 0.42 to 0.56, paint share 0.39 to 0.44).
- **What prompted it:** the review found that the adjustment uses the team's own road shots, which come from the same games as the opponents' road figure it is tested against. Anything both teams share in those games raises the adjusted agreement.
- **Added, exploratory only:** `tools/arena_effect_previous_gap.R` repeats the adjustment with the previous season's own gap, so no game is shared. The multiplier is the slope of this season's own gap on last season's, fitted without the season being adjusted, and never uses opponents' shots.
- **Unchanged:** the analysis code, the rules JSON, every pre-set figure and every verdict.
