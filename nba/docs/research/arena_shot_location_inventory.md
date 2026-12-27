# Where the site uses recorded shot location (issue 627, question 6)

Written 2026-12-25 by reading the code at commit eb6b68e8. No figure was computed and nothing was
changed. "Exposed" means the published number is built from recorded shot coordinates, so a difference
in how an arena records them would pass into it. It does not say how large that would be.

## Exposed

| Feature | Built by | Published in / shown on | How location enters |
|---|---|---|---|
| Team shot defence: opponent shot shares and accuracy by zone | `build_team_shot_defence.R`, `R/team_shot_defence.R` | `team_shot_defence/`; team pages and Defense | Five zones from `classify_shot_zone()`; rim ends at 4 ft. Shares belong to issue 626. |
| Player rim-share shift (`rimDeterrenceIndex`) | `build_defense_dataset.R:195`, `player_rim_shift()` in `R/defensive_onoff.R` | `defensive_metrics.json`; Defense, player pages | Opponent rim share with the player on the floor minus off it, inside the same games. Both sides come from the same arenas, though the mix of arenas can differ between them. |
| Team shot quality (expected eFG%, gap, ranks) | `R/team_shot_quality.R`, called by `build_momentum_dataset.R` | `momentum_board.json`; Momentum | League make rate for each zone and shot type. A shot recorded in another zone gets another expected rate. |
| Momentum shot mix and "luck check" flag | `shot_game_profile()`, `build_momentum_dataset.R:427` | `momentum_board.json`; Momentum | Rim is a two within 4 ft (`RIM_MAX_FT`); expected eFG% uses 1 ft distance bins. |
| Shot-quality rating variant, and the forecasts that use it | `shot_quality_engine.R`, then `season_simulator.R:359` | Variants page; season and game forecasts through the ensemble (base weight 0.20) | Actual minus expected points over 15 games, from 1 ft distance bins, times 0.60. |
| Player shot charts and hot/cold zones | `build_shot_chart_dataset.R`, `web/lib/shotChartUtils.ts` | `shots/`, `shots_metadata.json`; Shots, player pages | 14 zones, with cuts at 4.2, 23.5 and 27.5 ft. About half of a player's games are in one arena. |
| Rotation splits: rim, mid and three attempts by lineup | `build_rotation_events.R` (`shot_zone()`), `web/lib/rotationSplits.ts` | `rotations/`; Rotations | Rim is a two within 4.2 ft. Threes come from the shot's value, so only rim against mid is exposed. |
| Shot graphics | `tools/gif_shot_profile_shift.R`, `tools/gif_player_shot_chart.R`, `tools/gif_clutch_shot_worm.R` | Gallery | Plot recorded positions. |
| Shot chart helper | `tools/plot_shot_chart.R` | Not tied to one page | Draws whatever shot locations it is given (added after the review). |

## Partly exposed

| Feature | Built by | Note |
|---|---|---|
| Clutch rim and mid-range splits | `build_clutch_dataset.R:330` | Rim is a two within 4.5 ft or a layup, dunk, tip, hook or putback by type. The distance uses `coordinate_x` and `coordinate_y`, not the raw columns every other builder uses. See follow-ups. |
| Live win probability | `R/live_wp.R:94`, `web/lib/live/possession.ts` | Uses the distance in the play text only to spot heaves and shots of 35 ft or more. |

## Not exposed

- RAPM and possession ratings: no coordinates in `rapm_engine.R` or `build_stint_dataset.R`.
- Player play style: `rim_fg` is two-point percentage and `rim_protection` is blocks and rebounds
  (`build_player_dna_dataset.R:227`, `:237`); dunks come from the play type.
- Win Probability Added, game details, tactical events, rotation cards: no coordinates found.
- Whether a shot counted as a two or a three in team shot defence, team shot quality and the rotation
  splits, which read `points_attempted`. The shot charts and `shot_quality_engine.R` differ: they also
  call any shot recorded at 23.5 ft or more a three.

## Research tools that read location

`tools/defensive_reliability_study.R` (NBA Stats coordinates), `tools/adjusted_defence_study.R`,
`tools/end_of_period_three_study.R`, `tools/flagrant_three_study.R`, `R/home_components.R`
(only to recognise missed threes).

## Follow-ups noticed, not acted on

1. The minimum sample for `rimDeterrenceIndex` comes from the reliability study, which used NBA Stats
   coordinates; the published value uses ESPN coordinates. If the two sources record location differently,
   the minimum may not carry over.
2. `build_clutch_dataset.R:330` measures distance from the origin of `coordinate_x`/`coordinate_y`. If that
   origin is not the basket, the 4.5 ft test does not measure distance to the rim, and the split rests on the
   play type. Not checked against data.
3. `shot_quality_engine.R:294` writes signal labels worded as betting advice into a cache file. Whether they
   reach a published file was not checked.
