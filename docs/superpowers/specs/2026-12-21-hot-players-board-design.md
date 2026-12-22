# Hot Players board: short design

Replaces the Player Trending Board design (NBA_analytics#601) as the thing to build. Approved by the owner 2026-12-21.

## Why
The owner wants to see who is hottest right now compared with the league, not whether a trend will last (owner, 2026-12-21). No Confirmed or Watch tiers, no forecast.

## Approaches
- **A. Rank by z-score against the league, with the player's usual z-score beside it.** Picked by the owner. Mostly stars; the usual column shows who is above their own level.
- **B. Rank by change from the player's own usual.** Finds surprises, but too unsteady under the site's 0.7 rule (about 0.45 in a one-date trial).

## What it shows
- One row per player: name, team, position, average over the window, z-score now, usual z-score, and the difference.
- Windows: last 5, 9 or 18 games. Default 9.
- Stats: points, rebounds, assists, and the three added together. Default: the three added together, as the Players page already does.
- Filters: position, conference, all players or rookies. Every column sorts. Filters hide rows; they never change a z-score.

## How it is worked out
- Players: 15 or more minutes a game over the window, and a game in the last 14 days.
- Now: (player's window average - average of those players) / standard deviation of those players' window averages.
- Usual: the player's average over earlier games this season, put on the same scale. Blank with fewer than 10 earlier games.
- Difference: shown as a description, never ranked by default and never called a trend.
- Lopsided stats, outlier marks and percentiles follow docs/zscore-convention.md in the aggregator.
- Descriptive wording only. Current season only.

## Before it ships
A short reliability check on past seasons, per stat and window. 0.7 or higher: ranked. 0.5 to 0.7: greyed. Below: hidden. Steals and blocks are likely to fail, and threes are close; each joins only if it passes.

## Reused
R/player_trends_core.R for cleaning box scores and duplicate ids. The finished study (#602) stays as a record of why the board makes no claim about future games.
