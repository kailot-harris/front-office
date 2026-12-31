# Frozen settings behind the rebuilt forecasts

Listed before any rebuilt past-season forecast was scored. Code: commit `c2e9aabf`. "Unknown" means no record says which seasons the value was chosen on.
**Settings chosen with later seasons in view can flatter the past seasons and hide overconfidence.** So a clean result on past seasons is weaker evidence than a bad one.

| Setting | Value | Where | First committed | Seasons chosen on |
|---|---|---|---|---|
| Blend weights: bottom-up, possession ratings, shots, team profiles | 0.35, 0.25, 0.20, 0.20 | `tools/project_week_predictions.R`, `season_simulator.R` | 2026-10-18 (b4d1c8f8) | unknown |
| Home court, points (0 at neutral sites) | 2.40 | `config.R`, projector, bottom-up engine | 2026-10-17 (d544b5a9) | unknown |
| Game-to-game standard deviation, points | 11.8 | `config.R` | 2026-10-17 (fddbdf52) | published literature; seasons not stated |
| Possession-rating ridge penalty | 3000 | `rapm_engine.R` | 2026-10-21 (1ec78b1a) | **2025-26**, by 5-fold cross-validation; later than every rebuilt season |
| Rotation minutes for possession ratings | 36, 34, 32, 28, 26, 24, 22, 18, 10, 10; at least 5 rated players | `season_simulator.R` | 2026-10-18 (b4d1c8f8) | unknown |
| Bottom-up box formula, per 36 minutes | 0.55 points, 0.60 rebounds, 1.10 assists, 1.40 steals, 1.20 blocks, -1.25 turnovers | `roster_bottom_up_engine.R` | 2026-10-17 (d544b5a9) | unknown |
| Bottom-up season weights | 1.5 latest two, 1.0 before (shifted back with the season) | same | same | unknown |
| Bottom-up limits | over 8 minutes a game; at least 200 minutes; shrink minutes/(minutes+500); half box, half plus-minus; player -5 to 12; team -10.5 to 14.0; unknown player -2.0 and 15 minutes; top 9 players | same | same | unknown |
| Shots: games before this season's shots are used; attempts per bin; rolling window | 10; 200; 15 games | `shot_quality_engine.R` | 2026-10-21 (1ec78b1a) | unknown |
| Shots: fallback make chance by distance | hand-written curve | same | 2026-10-17 (d544b5a9) | unknown; a comment compares it with 2025-26 and 2026-27 shots |
| Shots: share of shooting luck counted | 0.60 | `season_simulator.R` | 2026-10-18 (b4d1c8f8) | unknown |
| Season-level travel | 0.40 per 1,000 miles; 0.25 per time zone; 1.2 altitude | `season_simulator.R` | 2026-10-18 (b4d1c8f8) | unknown |
| Game travel and rest | 0.40 per 1,000 miles; 0.35 or 0.15 per time zone by direction; altitude 1.2, or 2.1 with no rest; second night in a row 1.85 | `fatigue_travel_engine.R` | 2026-10-17 (d544b5a9) | unknown |
| Team profiles | 16 numbers per team, 8 hidden, learning rate 0.01, weight decay 0.0001, 120 passes, times 3.5 points | `team_embeddings.py`, `season_simulator.R` | 2026-10-17 and 10-18 | unknown |

## The rebuild's own choices
| Choice | Value | Chosen on |
|---|---|---|
| Regulars kept from last season's team early on | 1,200 minutes, first 13 days | 2026-27 rosters (matching check, amendments 3 and later) |
| Team-profile seed | 637 | issue number |
| Team-profile seasons | up to eight earlier; schedules on file start in 2015-16, so 2018-19 has three and 2023-24 has eight | files on hand |
| 2019-20 | stops at 11 March 2020 | the shutdown |
