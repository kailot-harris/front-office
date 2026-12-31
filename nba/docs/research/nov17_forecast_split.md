# What changed around 17 November 2026 in the NBA forecasts: result

Skill: stat-study v1.3 for wording, blocks and verdicts. Rules: `nov17_forecast_split_rules.md`
(551fc4d9, amended before any score). Script commit 2678309a. Figures: `nov17/results.json`, `nov17/run.log`.
The split was noticed before this check, so nothing here confirms it on fresh data.

**Answer.** Not the timing, and not mainly a code change. Mid-December code, replayed on the same games, shows
almost the same drop. Forecasts were worse after mid-November; a gradual slide is not shown, and changes to shared inputs were not tested. One season cannot separate ageing
ratings from anything else that changes with the calendar, and chance is not ruled out.

## 1. Timing: clean
- 448 of 448 stamps are before the scheduled start; the closest is 6.8 hours. None removed.
- 415 have a second witness from before the start (published file in git, or a dated log backup).
  Of the other 33, 31 had no commit of the published file between stamp and start. The last two (Jazz at
  Grizzlies, Pacers at Pelicans, 21 Oct) were in the log that morning (46 rows counted, 44 matched), but a
  team-name mismatch made the site show a different, unlogged figure.
- No probability differs from the one in any dated backup.

## 2. Code: not the main explanation
354 games with both forecasts (205 early, 149 late). Log-loss, lower is better:

| | early | late | drop (95%, 49 date blocks) |
|---|---|---|---|
| Logged | 0.596 | 0.729 | 0.133 (0.036 to 0.223) |
| Fixed code (B) | 0.602 | 0.731 | 0.129 (0.047 to 0.210) |

- Primary: the logged drop minus the fixed-code drop is 0.004 (-0.015 to 0.023; 49 date blocks),
  (-0.020 to 0.024; 8 week blocks, optimistic): **cannot be told apart** in every check; detectable size about 0.022.
- The fixed code's drop is 97% of the logged drop.
- Travel/rest term, the only number-changing piece added on 15 Nov: removing it changes late log-loss by
  -0.001 (-0.011 to 0.009; 34 date blocks): cannot be told apart.
- The formula did change on 27 October (one rating source to four), three weeks before the drop.

## 3. Age: worse later in the period, as a step or a slope
- Fixed-code log-loss rises 0.118 per 30 days (0.048 to 0.192; 51 date blocks), (0.055 to 0.227; 8 week
  blocks, optimistic); above zero in every check, but see the review note: it mostly restates the 17 November drop.
- Late in the period, this season's margins so far add information the forecast lacks: 0.124 per point
  (0.047 to 0.227; 24 date blocks, optimistic). Early: 0.064 (-0.009 to 0.155; 27). The two were not compared.
  This is an in-sample fit, not a tested fix.
- These are the same games on which the drop was noticed. Injuries also build up over a season, and the
  forecast ignores them (`project_all_30_teams()` does not pass injuries to the ratings).

## 4. Chance: not ruled out
Scanning every split date, 7.5% of 2,000 shuffles of whole dates gave a calibration-slope change at least
as large as the biggest one seen (0.70, at 16 November).

## Not checked
Input files dated 16 Nov (bulk restore) were not compared with earlier copies; none
exist. The replay covers games to 12 December only. Headlines were recomputed by
`tools/nov17_second_derivation.py`, sharing no functions with the main script (same input files).

## Review, 26 December 2026
An independent reviewer recomputed the headline figures from the CSVs and they match. Corrections, the first three made above:
- The trend mostly restates the drop: within each period the fixed-code slope is -0.026 (-0.22 to 0.17) early and -0.059 (-0.33 to 0.21) late, and a single step fits slightly better than a line.
- "Today's code" was mid-December code.
- Changes to inputs shared by both versions were not tested.
- The rules asked for the trend without the 17-25 October batches and it was not run. The reviewer ran it: 0.148 (0.062 to 0.240).
- "Early" and "late" go by logging time: 14 later games logged on 18 October count as early. Split by game date, the difference of drops is 0.002 (-0.019 to 0.024).
- Left out before: differences within a batch of up to 36.7 points, and a range of -0.004 to 0.010 when each team is left out.
- The population runs to 25 December, not 23 December as the rules say.
- The season-margin figures are per point of log-odds on a shrunk margin; the reviewer did not recheck them.
