# Matching check: can this season's logged forecasts be rebuilt? (rules)

Skill: stat-study v1.3. Issue: kailot-harris/NBA_analytics#637, step 2. Seed: 637.
Written before any rebuilt forecast was made or compared.

**Question.** If we rebuild each forecast from the data known on its own date, with the code live on that date, do we get close to the forecast that was really logged?

**Unit and population.** One game. All 472 `LOGGED_PREGAME` rows of the 2026-27 log, in 13 batches (17 Oct to 22 Dec 2026). `BACKTEST_*` rows are excluded. No game result is used: the five result columns are dropped when the log is read.

## Pass bar (from the issue; all three needed, point values)
1. Mean absolute difference in home win chance at most 3 percentage points.
2. Mean signed difference (rebuilt minus live) within 1 percentage point, for the home team and for the favored team.
3. Mean absolute rating gap, rebuilt divided by live, between 0.90 and 1.10.

**Primary:** all 472 games with the *games-only* rosters. If that fails after repairs, the eight past seasons are background only and the question goes back to the owner before 1 January.

## Definitions
- **Favored team:** the team the live forecast favored. Choosing it from the live side pulls a noisy rebuild toward "less confident", so the same figure with the rebuild's favorite is reported beside it.
- **Rating gap:** margin minus home court minus schedule term. The first 71 games have no logged margin; there it is `qnorm(p) * 11.8 - 2.4` on both sides.
- **Games-only rosters:** each player is on the team of the last game before the forecast date. Players with no game yet this season are on last season's team, before 2 Nov only. This is the only method past seasons allow, since no past rosters are stored.
- **Best rosters (secondary):** the issue 515 backfill (games plus injury-report listings) up to 13 Dec, then the recorded `roster_history.csv`. Batches made before 08:00 use the previous day's file. The 17 Oct batch uses the 19 Oct file, the earliest.

## Inputs per batch
- Code: the commit in the JSON, unpacked into its own folder outside git. Hard-coded paths to the main folder are rewritten to that folder.
- Games, schedule results: before the batch date only. Player ratings use the 2025-26 possession file, as live did.
- Shots: 2025-26 only through the 17 Nov batch, because the published label said 2025-26 then; 2025-26 plus games before the date from 24 Nov, when it said 2026-27.
- 17 Oct code never reads shot data; it simulates it with a fixed seed. The rebuild does the same.
- Network blocked. The main cache is hashed before and after. Any other simulated fallback stops the run.

## Secondary (reported, not part of the bar)
Best rosters; the 401 games priced by the weekly projector (from 27 Oct) alone; the first 71 alone; each batch; ratio of the standard deviations of the gaps. If the 401 and the 472 disagree on pass or fail, the write-up says so.
Intervals: bootstrap over batches, 2000 resamples (13 blocks, so "optimistic"). They do not decide the bar.

## Checks
Look-ahead: planted future games must not change a roster. Comparison: a planted error must fail each of the three limits.

## Repairs
Allowed by the issue. A repair must bring an input or code step closer to what the live run used, or to what is knowable for past seasons. No number is tuned to shrink the difference. Each is logged below as an amendment with the result before and after.
Candidate named now: players missing for a long time drop out of games-only rosters after 2 Nov, though live rosters kept them.

## Known before these rules
- Issue 515 pilot: rebuilt and recorded 09:00 ratings differed by 0.15, 0.15 and 0.07 points on three December dates, with near-final code and best rosters.
- The 17 Nov study's results on forecast accuracy (log-loss, slopes). None is a rebuilt-versus-logged difference.

## Known limits
- Ratings used on 27 Oct, 3 Nov and 10 Nov may have come from a run hours or days earlier.
- The commit for 22 Oct 05:01 (cb669753) is inferred from commit times.
- `player_box_scores_cache.rds` was re-created on 16 Nov, so earlier batches may have used another copy.

## Amendments
**Amendment 1 (26 Dec 2026, 20:05; before any comparison).** The October travel engine uses a made-up four-game schedule when `schedule_cache.rds` is missing. No code at those commits writes that file, so the live run did the same. Its sample rows use team codes (LAL, DEN) that match none of the priced games, so it adds zero. The runner lets this one fallback through. Seen so far: only that three batches ran, and their engine logs.

**Amendment 2 (26 Dec 2026, 20:01; before any comparison).** The issue 515 rosters have no file for 3 Nov (no games that day), so the best-roster rebuild of that batch uses the 2 Nov file. Seen so far: all 13 games-only batches ran; no difference has been computed. Amendment 1 was written at about 19:57, not 20:05.

**Amendment 3 (26 Dec 2026, about 20:15; after the first comparison was seen).** First version, 472 games: games-only rosters 3.00 points average difference (just over 3), home -0.06, favored -1.24, gap ratio 0.96: **fail**. Best rosters 2.18, -0.23, -0.51, 1.00: pass. Then three repairs, none chosen by trying values against the difference:
1. *Bug.* Games-only rosters before 2 Nov used a player's last team from any of three past seasons. The rules say last season's. Fixed.
2. *Regulars.* After 2 Nov, a player with 1,200 or more minutes last season and no game yet stays on last season's team. Chosen by checking roster membership only: on 23 Nov, 9 of 12 such players were still on that team, against 17 of 42 at 500 minutes. It was chosen on this season's rosters, so it is not independent evidence for past seasons.
3. *Real October rosters (best-roster version only).* The issue 515 files give last season's team to anyone who has not played yet, so they miss summer moves. The 17 and 22 Oct batches now use the main players in the projections file published nearest each run. Later batches keep their files.
