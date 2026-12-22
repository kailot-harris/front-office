# Hot Players: reliability check, rules (2026-12-21)

Skill: stat-study v1.3. Written and committed before any figure below is computed.

- **Question:** is a player's average over 5, 9 or 18 games steady enough to rank him against the league?
- **Unit:** player-season. **Population:** NBA regular season, 2016-17 to 2025-26 without 2019-20 (shutdown and bubble). Nine completed seasons. 2026-27 is not read.
- **Method:** for a window of n games, take each player's last 2n games up to a check date and split them odd and even in date order, so each half has n games. Pearson r between the halves, after taking off each season's mean. Players averaging 15+ minutes over the 2n games, with a game in the last 14 days, as on the board.
- **Check dates:** 60, 90, 120 and 150 days after each season's first game. A date needs 100 or more players in a season for that season to count.
- **Primary:** the 9-game window, points + rebounds + assists. **Secondary:** every other pair of window (5, 9, 18) and stat (points, rebounds, assists, the three added together, threes made, steals, blocks).
- **Decision:** the LOWEST r over the check dates decides. 0.7 or higher: ranked. 0.5 to 0.7: early read (greyed, unranked). Below 0.5: hidden. No bar is moved after seeing the results.
- **Interval:** 95%, 1000 resamples of whole players (all their seasons together), at the deciding date.
- **Scale:** the convention's skewness check on n-game averages: a stat uses the square-root scale if the median absolute skewness over seasons, dates and windows is above 1, otherwise the plain scale. Fixed for the season so scores do not jump when a night's skewness crosses 1.
- **Seed:** 20261221 (no issue filed for this design yet).
- **Smallest difference that matters:** n/a (reliability study).
- **Known scores:** a trial on 2026-03-15 with about 4 or 5 games per half gave points 0.78, rebounds 0.78, assists 0.82, threes 0.68, blocks 0.53, steals 0.35. The change from a player's own usual was about 0.45.
- **Limit:** halves are interleaved, so r says how steady the average is, not whether a streak lasts. The difference column is never ranked by default for that reason.
- **Data:** the player box scores already used by NBA_analytics#602 (hoopR, ESPN). Nothing is fetched.

## Amendment 1 (2026-12-21, after the first results were seen)

The first run measured r on plain averages only, but rebounds, assists and blocks are scored on the square-root scale. An independent review pointed this out. The deciding r is now the lower of the two, so the change can only hide a stat, never add one. It changes one verdict: blocks over 9 games go from ranked (0.738 on plain averages) to early read (0.668 on the scale shown). Both figures are in the results file (`r_plain`, `r_shown_scale`).

## Limits to keep in mind

- An 18-game verdict needs 36 games, so it rests on the 90-day and later checks, while the board can show that window from about day 31.
- Threes over 5 games are ranked at 0.723, but the 95% interval reaches down to 0.693.
- The difference column was measured under amendment 2 (`hot_players_diff_reliability.json`): r from 0.135 to 0.444, except 0.532 for points + rebounds + assists over 18 games. So it is shown only there, greyed and unsortable.

## Amendment 2 (2026-12-21, owner asked to measure the difference column; written before it is computed)

Seen by then: only the trial figure above (about 0.45). No difference figure from these nine seasons has been computed.

- **Question:** is the difference (z-score now minus usual z-score) steady enough to sort by?
- **Method:** at each check date, players eligible for a window of n games as in the main check (2n games, 15+ minutes, active) who also have 20 or more earlier games this season. Window games split odd and even (n each), earlier games split odd and even (10 or more each). Each half's difference is (window average - earlier average) / spread of the window averages across players that season and date, on the stat's scale, as the board computes it. Pearson r between the two halves' differences after taking off each season's mean.
- **Decision:** as the main check: lowest r over the check dates (100+ players a date), the lower of the plain and shown scale, same bars (0.7 ranked, 0.5 early read), same interval, same seed. Only for window and stat pairs that are ranked, since the difference exists only there.
- **What it changes on the page:** ranked: the column sorts. Early read: shown greyed, does not sort. Hidden: the column is not shown for that window and stat.
- **Limit:** 20 earlier games plus 2n window games means the 18-game check rests on later dates only (56 games).
