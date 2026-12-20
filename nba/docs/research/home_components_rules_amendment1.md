# Home components study (NBA_analytics#568): rules note, amendment 1

Written 2026-12-19 before the run it governs. Committed before that run. This is a method change made after results were seen: the second review of PR kailot-harris/NBA_analytics#576 (orchestrator session, head 53ddf155) raised it after the first re-run had shown the margin's change as "cannot be told apart (checks disagree)".

## What was raised, and whether it holds
The home team-season block added after the first review resamples each team's home games alone. When home teams are resampled, the average strength of the sampled home teams moves, and that moves the home-minus-road margin. In the real schedule each team plays as many road games as home games, so team strength cancels in the league margin. The home-only block therefore adds team-strength variation that is not uncertainty about home advantage. I agree with this argument: the point estimate has every team on both sides equally often, a home-only resample does not.

## The fourth block (fixed here)
- Unit: one team-season. A block holds that team's home games and its road games in that season.
- A game belongs to two blocks: its home team's (as a home game) and its road team's (as a road game).
- Statistic: for a resample, the home and road totals of every count are summed over the drawn blocks, each block contributing all its games (home and road games alike, each game as recorded: home side and road side), and divided by the number of game-rows drawn. The parts are then computed with `hc_components()` exactly as for the point estimate. On the full sample (each block drawn once) this equals the point estimate, since every game is counted twice. Within a block a strong team adds to the home side in its home games and to the road side in its road games, so its strength cancels as it does in the real schedule.
- Seasons are resampled independently, as for the other blocks; before/after changes draw one replicate per season. 1000 resamples, seed 568 (the existing seed; the new block's draws come after the existing ones in the same stream, so the game, date and home-only results do not change).
- Function: `hc_boot_pair()` in `R/home_components.R`.

## Which blocks decide the words (fixed here)
- For the margin and for every part, the verdict words come from three blocks: game, date, and the team-season home-and-road block. The rule in `hc_verdict()` is unchanged.
- The home-only team-season block stays in the tables and the JSON, labelled "includes team-strength variation", and does not enter the verdict.
- Why: game and date blocks hold a game's two sides together; the home-and-road team-season block holds a team's games together while keeping both sides. Each leaves team strength cancelled as in the real schedule. The home-only block does not.
- This choice is made before the fourth block's result is seen and is not to be changed by it. If the fourth block gives intervals that exclude zero, the words may become "shrank"; if not, they stay "cannot be told apart". Both are reported.

## Trend
The trend's slope words use the same three blocks. The home-only block's trend intervals stay in the JSON, labelled the same way.

## Seen before this run
All results of the first version (9e052454) and of the re-run at 31148ff8, including the home-only block's intervals: margin change -0.97, game -1.67 to -0.28, date -1.60 to -0.28, home-only team-season -2.51 to 0.62. The reviewer's approximate Python check of a home-and-road block gave about -1.39 to -0.57 (not R-verified); seen before this run.
