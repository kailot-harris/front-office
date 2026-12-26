# Studies in this repo (one line each)

Date | Issue | Question | Verdict | Strength | Skill
---|---|---|---|---|---
2026-12-21 | NBA_analytics#613 | Change board: does it stay quiet when nothing changed, and how well does it date a change? | Show (no-change mean at most 0.19 a view-night against a bar of 1; dates shown as dates, median error 1 game); owner decides | Nine seasons, 1,400 no-change view-nights; season-block intervals optimistic (9 blocks); 124 listed planted changes; hand-check 29 of 30 correct | stat-study v1.3
2026-12-22 | NBA_analytics#261 | Does gradually blending 2026-27 possessions into 2025-26 RAPM improve game forecasts? | cannot be told apart (95% week-block CI -0.0074 to +0.0049 log-loss) | 220 pre-game logged games (6 week blocks, optimistic); automated check 30 of 30 verified | stat-study v1.3
2026-12-25 | NBA_analytics#626 | Do team defensive shot-zone figures hold up between home and road games as well as between odd and even games? | Do not rank rim share, paint share or rim accuracy as published: rim share home/road r is worse than odd/even r (-0.41, 95% franchise-block CI -0.56 to -0.26) | Eight seasons, 240 team-seasons, 30 franchise blocks; hand-check (agent) 60 of 60 correct; cannot separate recording from play | stat-study v1.3
