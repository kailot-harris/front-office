# NBA Change board — design (2026-12-21)

Status: approved by the owner, 2026-12-21 ("Approve"). Builds on the Hot Players board
(kailot-harris/NBA_analytics#611, design `2026-12-21-hot-players-board-design.md`).

## Intent

Owner, 2026-12-21: "Improvement / movement / ∆ board: only show when significant", and
what it is for: "Who's genuinely improved or slumped, not just noise".

The board lists the players whose recent games differ from their own earlier games this
season by more than chance explains. It describes games already played. It says nothing
about later games.

## Goals

- Two lists, **Improved** and **Slumped**, for one stat and one window at a time.
- A player shows only when the change passes a significance test with control for
  checking every player and stat at once.
- The test is **per minute** (owner: "Per minute, show minutes change beside it"). The
  minutes change shows beside each player so a role change stays visible.
- Before launch, a check on 9 past seasons shows the board almost never flags anyone when
  no real change exists.

## Non-goals

- Predicting what a player does next.
- Comparing a player with the league (that is the Hot Players board).
- Testing whether the start date is significant: it describes a change already shown to be
  real, and is labelled approximate.

## Anti-goals (failure even if it works)

- A board full of luck: more than about 1 in 10 listed players there by chance.
- A role change presented as better play (the reason for per minute).
- Any wording that implies cause or a forecast ("because", "will", "breakout").

## Approaches considered

- **Chosen: A lists, B dates the change** (owner, 2026-12-21: "A lists, B dates the
  change", after "I'm curious to see when streaks started"). The fixed-window test
  decides who is listed; for listed players only, the board then estimates when the
  change began.
- **A. Fixed windows.** Last 9 or 18 games against the
  player's earlier games this season, a shuffle test per player and stat, and a
  false-alarm limit across all of them. Plain to explain and to check; a change that began
  long ago is diluted in a 9-game window.
- B. Find when the change started, and list by that. Catches old, long changes, but
  searching every split point needs a much higher bar, so fewer real changes get through,
  and the 9/18 window selector no longer fits. Used here only for the date, not to list.
- C. Probability of a real change from a model. Smooth on small samples, but it is not a
  significance test and rests on modelling choices that are hard to check.

## The test (decided)

For each eligible player, stat and window n (9 or 18):

1. Games this regular season in date order. Recent = the last n games; earlier = all
   games before them.
2. Rate = total of the stat ÷ total minutes, for recent and for earlier. Observed change =
   recent rate − earlier rate, shown per 36 minutes.
3. Shuffle test: shuffle which games count as recent (each game keeps its own stat and
   minutes), recompute the change, and repeat. The p-value is the share of shuffles at
   least as far from zero as observed, both directions, with the usual +1 in numerator and
   denominator.
4. False-alarm limit: Benjamini-Hochberg at 10% over the tests behind one view (one stat
   and one window, all eligible players, about 280 tests). Only tests that pass are
   listed. Improved = positive change, Slumped = negative. (My call, after the builder
   check: the promise the page makes, "about 1 in 10 listed may be luck", is about the
   list a reader is looking at, so the limit is set per list. Pooling all ~3,900 tests
   would demand far more than the reader is told and leave the board nearly always
   empty.)
5. Enough shuffles to reach the bar (my call, after the builder check): 2,000 shuffles
   per test, then 200,000 for any test whose p-value is under 0.01 after the first 2,000.
   With 2,000 alone the smallest possible p-value (1 in 2,001) is above what BH needs for
   the top few players, so the board would be empty by construction.

Stats: the Hot Players seven (`pra`, `pts`, `reb`, `ast`, `fg3m`, `stl`, `blk`).

## When the change started (decided: B dates it; details my calls)

For each listed player, stat and window only:

- Candidate starts: every game from 3 to 40 games back (never leaving fewer than 10
  earlier games).
- Pick the start that best splits the player's per-game rates into a before level and an
  after level, each a minutes-weighted per-minute rate (least squares, weighted by
  minutes). It must be on the same side as the listed change.
- Range: 1,000 resamples of games within each side; the 10th to 90th percentile of the
  chosen start gives "between X and Y".
- Shown as "since about Dec 2 (Nov 25 to Dec 8)", with games since.
- **Check before launch:** in the past seasons, plant a change of the median listed size
  at a known game, and measure how far off the estimated start lands (median and 90th
  percentile, in games). Display rule: median error 3 games or fewer, show the date; 4 to
  7, show the week ("week of Dec 1"); more, show only the month. The owner sees the
  result before launch.

## Eligibility (decided, reused from Hot Players)

- 15+ minutes per game over the recent window, and over the earlier games (my call: a
  player must play real minutes in both stretches, or per-minute rates on a few minutes
  swing wildly).
- A game in the last 14 days.
- At least 10 earlier games.
- The board waits for 150 league regular-season games each season, like Hot Players.

## Validation before launch (stat-study v1.3, its own rules commit)

- **No-change check:** on 9 completed seasons (2019-20 handled as the skill says), shuffle
  each player-season's game order, which removes any real change, then run the board
  every 7 days of the season. Counted per view (one stat, one window): distinct players
  listed in Improved plus Slumped. Pass: averaged over nights, no more than 1 per view in
  every view, and the share of nights with anyone listed is reported with its count.
  A failure is reported to the owner and blocks launch until the owner decides; the
  method may be tightened only by an amendment written before the real-order counts are
  looked at.
- **Can it find anything:** on the real order, report how many players a night would
  have been listed (median and range by month). If it is nearly always zero, the owner
  decides whether to keep the board.
- **Independence:** games next to each other are not independent (a player's minutes and
  role run in streaks). The no-change check above is run a second time with the fake season
  built by shuffling 3-game runs instead of single games (the nightly test itself is
  unchanged and still shuffles single games). If the two runs differ by more than 1
  listed player a night in any view, report it to the owner.
- Second derivation of the nightly list by a separate code path; hand-check of 30 listed
  player-stats per the skill. Seed = the issue number.

Results go to `docs/research/change_board_rules.md` and `.json`. Nothing goes on the site
until the owner sees them.

## Page (decided by the owner unless marked)

- New tab **Change** beside Hot Players (my call on the name; "Movers" is the other
  option).
- Window selector 9 / 18 games (my call: default 18, as it has more games to test with),
  stat selector (default `pra`), position, conference, all players or rookies — the same
  filters as Hot Players.
- Two lists side by side on wide screens, stacked on phones. Columns: player, team,
  earlier rate per 36, recent rate per 36, change per 36, **since** (the estimated start
  and its range), and minutes per game earlier → recent.
- An empty list says so plainly: "No player's points per minute changed by more than
  chance explains over the last 18 games."
- The how-to-read line also says the start date is an estimate.
- One line on how to read it: compared with the player's own earlier games this season;
  per minute; a list of players with real changes, about 1 in 10 of whom may still be
  luck.

## Data and pipeline (decided, follows Hot Players)

- Input: the same cleaned regular-season box (`hp_clean_box`). No new data or fetch.
- New `R/change_board.R` (pure functions) and `build_change_board.R`, writing
  `web/public/data/change_board.json` atomically.
- Its own `tryCatch` stage after Hot Players, isolated in the publish gate the same way
  (keep the last good file, warn when old or another season's).
- Shuffles as in the test (2,000, then 200,000 for p under 0.01), seeded from the date
  so a rebuild is identical. Expected work: about 3,900 tests × 2,000 shuffles plus a few
  hundred × 200,000, vectorised; the builder measures it and keeps the stage under 2
  minutes.

## Constraints

- Current season only on the site. No betting words. Descriptive wording only.
- Atomic writes, worktree only, `npm run prepush` before every push, merge only with
  `tools/merge_when_green.sh`.
- The Hot Players difference code (`HP_SHOW_DIFF`, `hot_players_diff_reliability.R`) is
  not reused for the test; its Amendment 2 results explain why a plain difference is too
  noisy to rank.

## Left to the builder

- Exact JSON shape (follow `hot_players.json`: windows → stats → players).
- Sorting inside each list (by change per 36, largest first).
- Component structure and tests, contract test, manifest entry.
