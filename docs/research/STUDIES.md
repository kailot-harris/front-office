# Studies in this repo


One row per study, newest first. Started with the study of issue 484; earlier write-ups in this folder are not back-filled here.

| Date | Issue | Question | Verdict phrase | Strength | Skill |
|---|---|---|---|---|---|
| 2026-12-29 | kailot-harris/NFL_analytics#527 | How much of a team's turnover margin carries over, and do forecasts improve with turnover luck taken out? | do not rank (14 turnover measures); main forecast comparison "cannot be told apart" (detectable 0.00033 Brier); of 19 others, ratings half alone without either turnover "worse, by less than the difference that matters", two "checks disagree" | 861 team-seasons, 1999-2025; 6,218 games scored, 2003-2025, all seen before; second derivation by separate code agrees; 0 of 120 hand-read plays wrong | stat-study v1.3 |
| 2026-12-29 | kailot-harris/NFL_analytics#528 | Do the ratings forecast better with lopsided late plays left out or counted for less? | "cannot be told apart (checks disagree)", too few to judge (detectable 0.00059 Brier); the plays stay counted as the no-change default | 5,953 regular-season games, seasons 2003-2025, all seen before; four definitions and seven versions tried; second derivation by separate code agrees | stat-study v1.3 |
| 2026-12-28 | kailot-harris/NFL_analytics#517 | Do the ratings forecast better with playoff games counted, or with regular-season games only? | "cannot be told apart"; today's rule stays as the no-change default | 6,218 games, 265 of them playoff games, seasons 2003-2025, all seen before; second derivation by separate code agrees | stat-study v1.3 |
| 2026-12-27 | kailot-harris/NFL_analytics#498 | Does leaving out the home term at neutral sites change how good the pre-game win chances were? | "cannot be told apart (checks disagree)"; adopted as a correction, not as a gain | 110 neutral games of 6,444, seasons 2003-2026, all seen before; second derivation from the forecast margins agrees | stat-study v1.3 |
| 2026-12-25 | kailot-harris/NFL_analytics#484 | Does a fitted rest, schedule and travel term improve the forecast on seasons it had not seen? | "cannot be told apart (checks disagree)"; do not adopt | 4,023 games, 17 seasons; second derivation agrees; quarterback adjustment not independent of the harness file | stat-study v1.3 |
