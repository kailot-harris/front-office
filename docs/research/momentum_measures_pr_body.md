# Research: WNBA Team Momentum Beyond Elo (kailot-harris/WNBA_analytics#262)

Skill: stat-study v1.3. Source commit: `7d88523`.

## Summary
- **Fit (2019, 2021-2025, n = 1655, mid and late season only):** Adding recent team momentum measures to pregame Elo + season-to-date net rating **cannot be told apart** (baseline RMSE 5.9646 vs. ridge 5.9606, diff 0.0040, 95% CI -0.0619 to 0.0623 across 73 `team_season` blocks; the interval tops out at 0.0623 against the `0.50` smallest difference that matters, ruling out a meaningful gain for this model form; 0 of 154 single features passing BH-FDR; detectable size 0.0621).
- **Disclosed Second Look (2026, v2 n = 438 vs. v1 n = 585):** **cannot be told apart (versions disagree)** (v2 RMSE 6.3587 vs. 6.3015, diff 0.0572, 95% CI -0.1143 to 0.2447 across 15 `team_season` blocks [optimistic]; -0.0317 to 0.1496 across 189 `team_week` blocks; detectable size 0.1795; v1 diff was -0.0061). Since 2026 was scored once in v1, the verdict rests on 2019, 2021-2025 LOSO and the clean test waits for 2027.
- **Recommendation:** Do not rank or wire momentum features into the forecast.

## Verification
- `Rscript tests/test_momentum_measures_lookahead.R`: `PASS`
- `Rscript tools/momentum_measures_render.R --check`: `PASS`
