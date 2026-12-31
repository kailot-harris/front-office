# Rules: shot rating correction, accuracy and calibration

Skill: stat-study v1.3. Written before any outcome was scored. The machine-readable copy is `shot_engine_accuracy_rules.json`.

- **skill:** stat-study v1.3
- **issue:** none; follows kailot-harris/NBA_analytics#632, whose number is the seed
- **seed:** 632
- **question:** Do game forecasts get more accurate or better calibrated when missed corner threes are valued as threes in the shot rating?
- **unit:** game
- **population:** 2026-27 games logged before tip with every forecast component stored and a final result (primary); 2025-26 regular season (secondary)
- **primary:** mean log-loss, corrected shot rating minus current shot rating, 2026-27 logged games
- **smallest_difference:** {"log_loss": 0.002, "brier": 0.001, "why": "the bar already used for a one-component swap in the rapm_blend study"}
- **secondary:** ["Brier, primary games", "average win chance minus win share, calibration slope, five-group calibration error, both ratings, primary games", "mean absolute margin error and picks that change winner, primary games", "all of the above on 2025-26, seeded backtest margin plus 0.12 x rating gap, both teams with 15+ earlier games", "no shot rating at all against each rating, both seasons"]
- **blocks:** ["calendar week", "home team"]
- **checks:** ["all games", "without the 2026-11-17 run (older pipeline)", "each week left out in turn (primary)"]
- **n_boot:** 2000
- **arms:** {"current": "logged forecast unchanged", "corrected": "logged margin + 0.20 x 0.60 x (corrected minus current rating gap, home minus away)", "sigma": "held at the logged value"}
- **cutoff:** games that tipped 12+ hours before the forecast run; 2025-26: games on earlier dates
- **known_scores:** ["the site and the rapm_blend study have scored the current forecast on most of these games; no score of the corrected rating exists or was seen", "sizes of the forecast change (mean 0.13 pts, max 0.46) were seen while validating the rebuild, without outcomes"]
- **not_blind:** production weights were set with 2025-26 results available
- **base:** origin/main; engine versions are origin/main (current) and cf9e0fdc, the head of unmerged #632 (corrected)

An answer: better, worse or cannot be told apart, by the section 11 table, every block choice crossed with every check. A result whose whole interval sits inside plus or minus the smallest difference is also described as too small to matter.

## Amendment 1 (2026-12-26, 13:43)

Before any score. The logged 2025-26 backtest margins use one fixed set of team ratings applied after the season, so they contain hindsight. The 2025-26 base becomes: each team's average scoring margin in earlier games that season, shrunk by 10 games of zero, home minus away, plus 2.40; sigma 11.8; both teams with 15+ earlier games; regular season. The originally named seeded base is still reported beside it. Added input: `box_scores_cache.rds`, 1271496 bytes, md5 05719cb36b5fd4edab06669096d36f94. Nothing else changes; the primary comparison is unchanged.
