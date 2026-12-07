# ESPN live feed field inventory (NBA) - front-office#249

What ESPN's public, unauthenticated endpoints carry for an NBA game while it
is being played, measured from real payloads rather than from documentation.
This is the NBA half of front-office#249; the NFL half lives in the NFL repo.

**Bottom line for the live win-probability model**

- Score, clock, period and status are available live from both the
  scoreboard and the summary. The scoreboard was never behind the summary on
  score in the captures; the summary lagged the scoreboard by one 30 s poll on
  7 of 101 live polls.
- **Possession is not published as a field.** Every possession flag observed
  was `false`. Possession has to be derived from the play-by-play (as
  `web/lib/live/possession.ts` already does).
- Timeouts remaining and team fouls are only in the summary header and the
  core `situation` resource, never in the scoreboard.
- Injury signals (re-checked with a capture of 7 games on 2026-12-06):
  **late scratch before tip-off: Yes**, in the summary injury list within
  minutes. **In-game ruled-out status: No explicit status**; the one in-game
  case seen showed only as Day-To-Day. See "Injury signals" below.

## How the data was captured

- Captured 2026-12-05/06 UTC with a read-only poller, one request per endpoint
  about every 30 s.
- Event 401909452 (BOS @ DET, tip-off 00:43Z): pre-game from 00:23Z, tip-off,
  then live through the 1st and 2nd quarters, halftime and the start of the 3rd
  quarter (to 11:13 left in Q3, 01:59Z). There is one gap with no polls,
  01:04Z to 01:10Z (3:10 left in Q1 to the end-of-Q1 break). The game had not
  ended when capture stopped, so no final state was captured.
- Event 401909453 (MEM @ POR, tip-off 03:00Z): pre-game summaries only, every
  5 minutes from 00:24Z to 01:04Z.
- Endpoints (all GET, no key):
  - scoreboard: `site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=YYYYMMDD`
  - summary: `site.api.espn.com/apis/site/v2/sports/basketball/nba/summary?event={id}`
  - core: `sports.core.api.espn.com/v2/sports/basketball/leagues/nba/events/{id}/competitions/{id}/situation`
    and `.../status`
- The app (`web/lib/live/espnAdapter.ts`, and `archive-flow.mjs` through
  `feedBase`) reads only the site API scoreboard and summary. The core API is
  not used anywhere in the app; it is listed here for completeness.
- "Lag" below compares a scoreboard and a summary fetched 1-3 s apart in the
  same poll. With 30 s polling, a mismatch means the slower endpoint was at
  least one update behind at that instant; it does not measure lag below 30 s.

## Game states observed

| State | `status.type.name` (id) | `status.type.state` | Observed? | Clock / period shown | Fixtures |
|---|---|---|---|---|---|
| Pre-game | `STATUS_SCHEDULED` (1) | `pre` | yes, both events | scoreboard `0.0`, period 0; summary header has no clock or period | `nba_401909452_pre_scoreboard.json`, `nba_401909452_pre_summary.json`, `nba_401909453_pre_summary.json` |
| Tip-off | scoreboard `STATUS_IN_PROGRESS`, summary still `STATUS_SCHEDULED` | `in` / `pre` | yes (00:43:42Z) | scoreboard 11:56 P1; summary `0.0`, period 0 | `nba_401909452_tipoff_scoreboard.json`, `nba_401909452_tipoff_summary.json` |
| In play | `STATUS_IN_PROGRESS` (2) | `in` | yes, Q1, Q2, start of Q3 | running | `nba_401909452_q1_timeout_*.json` |
| Timeout | `STATUS_IN_PROGRESS` (no separate state) | `in` | yes, 5 "Full Timeout" plays (one was the challenge) | frozen | `nba_401909452_q1_timeout_scoreboard.json`, `nba_401909452_q1_timeout_summary.json` |
| Coach's challenge / review | `STATUS_IN_PROGRESS` (no separate state) | `in` | yes, one challenge (Q2 7:05) | frozen | none (same shape as the timeout fixtures) |
| End of quarter (Q1) | `STATUS_END_PERIOD` (22) | `in` | yes, 01:10:39Z to 01:13:10Z | `displayClock` `"0.1"`, period 1 | `nba_401909452_q1_end_summary.json` |
| End of quarter (Q2) | went straight to `STATUS_HALFTIME` | - | no `STATUS_END_PERIOD` poll seen for Q2 | - | - |
| End of quarter (Q3, Q4) | - | - | not observed | - | - |
| Halftime | `STATUS_HALFTIME` (23) | `in` | yes, 01:40:25Z to 01:56:03Z | `0.0`, period 2 | `nba_401909452_halftime_scoreboard.json`, `nba_401909452_halftime_summary.json` |
| Overtime | - | - | not observed | - | - |
| Delay / postponement / suspension | - | - | not observed | - | - |
| Final | - | `post` | not observed (game still live when capture stopped) | - | - |

Note that end of quarter and halftime keep `state` = `in`; only
`type.name` / `type.id` tell them apart from play. A consumer that checks
`state === 'in'` alone treats end of quarter and halftime as play.

## Field inventory

Paths are relative to the payload root. `[]` means "each element". In the
scoreboard every path is under `events[i]` for the event in question;
`comp` means `competitions[0]`.

### Scoreboard (`/scoreboard`)

| Signal | JSON path | Pre-game | Live (in play) | Stoppages / end of quarter | Notes |
|---|---|---|---|---|---|
| Score | `comp.competitors[].score` (string) | present, `"0"` | present | present | Never behind the summary in any live poll. |
| Score by quarter | `comp.competitors[].linescores[]` {`value`, `period`} | absent | present from tip-off | present | One entry per started period. |
| Clock | `status.clock` (seconds, number), `status.displayClock` (string) | present, `0.0` / `"0.0"` | present | frozen while the clock is stopped | Only endpoint besides core with a numeric clock. |
| Period | `status.period` | present, `0` | present | present | |
| Status | `status.type.name`, `status.type.state`, `status.type.detail` | `STATUS_SCHEDULED` / `pre` | `STATUS_IN_PROGRESS` / `in` | see "Game states observed" | First endpoint to flip to live at tip-off. |
| Possession | none | absent | absent | absent | No possession field anywhere in the scoreboard. |
| Timeouts | none | absent | absent | absent | No timeout or team-foul fields in the scoreboard. |
| Last play | `comp.situation.lastPlay` {`id`, `type.text`, `text`, `scoreValue`, `team.id`, `probability`, `athletesInvolved[]`} | `situation` absent | present | present | `comp.situation` holds only `lastPlay` (no down/distance-style fields, no possession, no timeouts). `probability` is ESPN's own win probability. |

### Summary (`/summary?event=`)

| Signal | JSON path | Pre-game | Live (in play) | Stoppages / end of quarter | Notes |
|---|---|---|---|---|---|
| Score | `header.competitions[0].competitors[].score` (string) | absent | present | present | Behind the scoreboard on 7 of 101 live polls, always by one poll. |
| Clock | `header.competitions[0].status.displayClock` (string only) | absent | present | frozen while stopped | No numeric `clock` field in the summary header on any live poll; parse `displayClock`. |
| Period | `header.competitions[0].status.period` | absent | present | present | `displayPeriod` ("1st") also present live. |
| Status | `header.competitions[0].status.type.name` / `.state` | `STATUS_SCHEDULED` / `pre` | `STATUS_IN_PROGRESS` / `in` | see "Game states observed" | Still `STATUS_SCHEDULED`, period 0 at the tip-off poll (see lag). |
| Possession | `header.competitions[0].competitors[].possession` | present, `false` | present, **always `false`** | present, `false` | `header.competitions[0].possessionArrowAvailable` is `false`. The flag is never set for NBA; treat it as "no possession field". |
| Timeouts | `header.competitions[0].competitors[].timeoutsRemaining`, `.timeoutsUsed` | absent | present (7 each at tip-off) | present | `header.competitions[0].timeoutsAvailable` is `true` live. `timeoutsUsed` reset to 0 at the start of Q3 while `timeoutsRemaining` carried over (home: used 2 / remaining 4 at halftime, used 0 / remaining 4 in Q3), so use `timeoutsRemaining`. |
| Team fouls | `header.competitions[0].competitors[].fouls` {`teamFouls`, `teamFoulsCurrent`, `foulsToGive`, `bonusState`} | absent | present | present | `teamFoulsCurrent` resets each quarter; `bonusState` read `DOUBLE` at halftime for DET. |
| Play-by-play | `plays[]` {`id`, `sequenceNumber`, `period.number`, `clock.displayValue`, `awayScore`, `homeScore`, `type.text`, `text`, `team.id`, `participants[]`, `wallclock`, `scoringPlay`, `scoreValue`, `coordinate`} | **key absent** | present from the tip-off poll (jump ball) | present; quarter ends add an "End Period" play | See "Nulls and gaps between plays". |
| Win probability | `winprobability[]` {`playId`, `homeWinPercentage`, `tiePercentage`} | present, empty | one entry per play | present | ESPN's own model; not a provider pricing field, kept in the fixtures. |
| Players | `boxscore.players[].statistics[].athletes[]` {`active`, `starter`, `didNotPlay`, `reason`, `ejected`, `stats[]`} | absent (`boxscore` has only `teams`) | present | present | `active` = on the floor right now (exactly 5 per team true live). See "Injury signals". |
| Injury report | `injuries[].injuries[]` {`status`, `date`, `type.name`, `details.returnDate`, `details.type`, `details.detail`} | present | present, unchanged | present, unchanged | See "Injury signals". |

### Core API (`sports.core.api.espn.com`, not used by the app)

| Signal | JSON path | Pre-game | Live | Stoppages / end of quarter | Notes |
|---|---|---|---|---|---|
| Score | not in `situation` or `status` | - | - | - | Lives in separate per-competitor resources, not captured. |
| Clock | `status.clock`, `status.displayClock` | `0.0` | present | present | Same shape as the scoreboard `status`. |
| Period | `status.period` | `0` | present | present | |
| Status | `status.type.name` / `.state` | `STATUS_SCHEDULED` | `STATUS_IN_PROGRESS` | `STATUS_END_PERIOD` etc. | |
| Possession | none | absent | absent | absent | `situation` has no possession field. |
| Timeouts | `situation.homeTimeouts` / `awayTimeouts` {`timeoutsCurrent`, `timeoutsRemainingCurrent`} | absent (`situation` is just its own `$ref`) | present | present | `timeoutsRemainingCurrent` matched the summary header on 20 of 21 compared polls; on the other, core showed a just-called timeout before the summary did. |
| Team fouls | `situation.homeFouls` / `awayFouls` | absent | present | present | Same shape as the summary `fouls`. |
| Last play | `situation.lastPlay.$ref` | absent | present (a link, one more request to resolve) | present | |

## Lag between scoreboard and summary (event 401909452)

Each row compares the scoreboard and summary fetched in the same poll (1-3 s
apart), over every poll where the scoreboard said `STATUS_IN_PROGRESS`
(Q1 to early Q3, 101 polls).

| Signal | Scoreboard path | Summary path | Polls that agreed | When they disagreed |
|---|---|---|---|---|
| Score | `comp.competitors[].score` | `header.competitions[0].competitors[].score` | 94 / 101 | All 7: summary one update behind; next poll agreed. Scoreboard never behind. |
| Clock | `status.displayClock` | `header.competitions[0].status.displayClock` | 85 / 101 | 12 times the summary was 2-18 s of game clock behind; 3 times it was ahead (by 2, 7 and 26 s). Plus the tip-off poll. |
| Period | `status.period` | `header.competitions[0].status.period` | 100 / 101 | Only the tip-off poll (1 vs 0). |
| Status | `status.type.name` | `header.competitions[0].status.type.name` | 100 / 101 | Only the tip-off poll: scoreboard `STATUS_IN_PROGRESS` 11:56 while the summary header still said `STATUS_SCHEDULED`, period 0, even though the same summary already had the jump-ball play and the starting lineups. |
| Last play | `comp.situation.lastPlay.id` | newest `plays[]` entry | 73 / 101 | Either side could be ahead. |
| Possession | none | `competitors[].possession` | - | Always `false`; nothing to compare. |
| Timeouts | none | `competitors[].timeoutsRemaining` | - | Scoreboard has no timeouts. |

During end of quarter (6 polls) and halftime (32 polls) the two endpoints
agreed on every field above, and both flipped to `STATUS_IN_PROGRESS`, Q3 on
the same poll. The core `status` resource was sometimes ahead of the
scoreboard (for example 0:34.9 vs 1:00 late in Q2), but it is not used by the
app and was polled less often, so no rate is given.

## Nulls and gaps between plays

- No live poll had a missing or null score, period, `displayClock`,
  `possession`, `timeoutsRemaining`, `timeoutsUsed` or `fouls` in the summary
  header, and the scoreboard `situation.lastPlay` was present on every live
  poll. The gaps are in the play stream, not in the header fields.
- **Placeholder plays are rewritten in place.** A shot often first appears as
  type "No Shot (Default Shot)" and is replaced one or two polls later, with
  the same `id`, by the real type ("Jump Shot", "Layup Shot", ...). Other
  observed in-place edits: "Personal Foul" became "Shooting Foul", "Hook Shot"
  became "Running Dunk Shot", "Layup Shot" became "Floating Jump Shot" about
  5 game-minutes later, and play clocks moved by 1 s (9:44 to 9:45). 20 such
  edits in Q1 alone. Other short-lived types seen: "No Violation", "No
  Turnover".
- **Plays are deleted and back-filled.** Published plays were removed later
  (a Q2 "Personal Foul", a Q1 "Bad Pass Turnover" removed during halftime),
  and Q1 plays were inserted late: two at Q1 3:59 during Q2, and two at Q1
  0:13.9 during halftime, about 37 minutes after the quarter ended. The play
  count went 208, 210, 209 across three halftime polls. A model that caches
  plays must re-read the whole list, not append.
- **`sequenceNumber` has gaps** (4, 7, 8, 9, 11, ...) and the feed order is not
  always sorted by `sequenceNumber` (2 polls in Q1). Use feed order, as the
  adapter does, and key plays by `id`.
- Not every play has athletes: `participants` was missing on 10 of 73 Q1
  plays (team rebounds, timeouts, end of period). `team`, `wallclock`,
  `scoringPlay`, `scoreValue` and `coordinate` were on every play.
- The scoreboard `lastPlay` and the summary's newest play were the same play
  on only 30 of 42 live polls; either side could be ahead.
- Three Boston players with `didNotPlay: true` were dropped from
  `boxscore.players` between two polls mid-Q1 (00:58:51Z to 00:59:21Z) with no
  play, injury entry or reason explaining it. Do not treat the box score
  roster as stable.

## Stoppages: timeouts, reviews, quarter ends, halftime, delays

- **Timeouts (observed, 5 "Full Timeout" plays, one of them the challenge below).** No status change: `STATUS_IN_PROGRESS`, clock
  frozen (Q1 6:45 for about 3 min). The only signals are a "Full Timeout" play
  and `timeoutsRemaining` dropping by one in the summary header and core
  `situation`. Fixture: `nba_401909452_q1_timeout_summary.json`.
- **Review / coach's challenge (observed, 1).** At Q2 7:05 Detroit
  challenged. The status stayed `STATUS_IN_PROGRESS` with the clock frozen at
  7:05 from 01:23:46Z to about 01:27:17Z. For the first 2.5 minutes the feed
  showed only a "Full Timeout" play and Detroit's `timeoutsRemaining` down by
  one; a "Coach's Challenge (Overturned)" play (text: team retains its
  timeout) appeared about 2.5 minutes later. `timeoutsRemaining` did not go
  back up in the following polls. There is no review state or review flag.
  Referee-initiated replay reviews: not observed.
- **Unexplained stoppage (observed, 1).** Q1 clock stuck at 3:10/3:11 for
  about 4 minutes of wall-clock (plays at 01:01:05Z and 01:04:56Z) with no
  timeout, review or other play explaining it. The feed gives no way to tell
  a review, injury or delay apart from a slow scorer; the cause is unknown.
- **End of quarter (Q1 observed; Q2 partly; Q3/Q4 not observed).** After Q1
  both endpoints showed `STATUS_END_PERIOD` with `displayClock` `"0.1"`
  (while the "End Period" play said `0.0`) and period 1 for at least 2.5
  minutes, then `STATUS_IN_PROGRESS` P2 11:57. Q2 went from 0:01.7 straight to
  `STATUS_HALFTIME` within one poll; no `STATUS_END_PERIOD` poll was seen.
- **Halftime (observed).** `STATUS_HALFTIME` (id 23, state still `in`),
  `displayClock` `"0.0"`, period 2, for about 16 minutes. Score, timeouts and
  fouls stayed present. Plays kept being corrected during halftime (see
  above). Both endpoints returned to `STATUS_IN_PROGRESS` P3 on the same poll.
- **Overtime: not observed. Delays, postponements, suspensions: not
  observed. Final state: not observed.**

## Injury signals

| Signal the model wants | Answer | Evidence |
|---|---|---|
| (a) Late scratch visible before tip-off | **Yes** | `injuries[].injuries[]` in the summary. On 2026-12-06, four game-time decisions flipped to Out before tip-off and each showed within one or two 3-minute polls of the update: J. McDaniels (MIN, Day-To-Day/GTD to Out, seen T-92 min), O. Anunoby (NY, seen T-87, dated 21:30Z, seen about 3 min later), D. Murray (PHX, fantasy GTD to OUT at T-67) and M. Thomas (CLE, fantasy OUT at T-48, `status` Out at T-42). `details.fantasyStatus.abbreviation` can change a few minutes before `status`. Players cleared to play are simply dropped from the list (HOU T-23, MIL T-47, CLE T-42); there is no "available" status. The `date` is not always updated with the change (Murray kept a date from the day before). No pre-game lineup: `boxscore.players` appears only at tip-off. |
| (b) In-game ruled-out status visible live | **No explicit status** (only one in-game case seen) | The only in-game case in 7 games: L. Doncic (LAL) was added at T+110 as `status` Day-To-Day, fantasy GTD, `type` "Undisclosed", dated 01:46Z and seen about 4 min later, then dropped at T+141; he finished the game (37 min). No entry went to Out during play in any game. `boxscore...athletes[].reason` read "COACH'S DECISION" for all 105 players with a reason (first shown T+11 to T+13), so it carries no injury meaning; `active` only means on the floor now. No play text mentioned an injury. A player ruled out mid-game was not seen, so whether ESPN marks one as Out live is still unknown. |

The earlier captures (2026-12-05/06, two games, no status changes) had left
both questions "Unclear".

### Sunday 2026-12-06 injury capture

A local poller saved the summary of all 7 NBA games of 2026-12-06 every 3 min
from T-120 min to tip-off and every 2 min in play (to about T+210), and the
league injuries feed every 10 min. The raw files (about 1 GB, NFL included)
were not committed; the findings come from diffing consecutive snapshots of
`injuries[].injuries[]` keyed by team and athlete. Per-team summary lists held
0 to 5 entries, so the summary list may be capped at 5 as the NFL one is.
`injury_scraper.R` reads the league feed's top-level `status` only, so a
player moved from Day-To-Day to Out appears there as Out, but the fantasy
status that sometimes moves first is not read.

## Fixtures

Committed under `web/tests/fixtures/live/espn_inventory/` and checked by
`web/tests/unit/live/espnInventoryFixtures.test.ts` (no provider pricing keys;
scoreboards parse with `adaptScoreboard`; live summaries parse with
`adaptSummary` with no skipped plays; pre-game summaries have no `plays` key,
so `adaptSummary` returns its "summary has no plays list" result).

| File | Event / state | Captured (UTC) |
|---|---|---|
| `espn_inventory/nba_401909452_pre_scoreboard.json` | BOS @ DET, pre-game scoreboard | 2026-12-06 00:23:58 |
| `espn_inventory/nba_401909452_pre_summary.json` | BOS @ DET, last pre-game summary | 2026-12-06 00:43:11 |
| `espn_inventory/nba_401909452_tipoff_scoreboard.json` | tip-off: scoreboard already live | 2026-12-06 00:43:42 |
| `espn_inventory/nba_401909452_tipoff_summary.json` | tip-off: summary header still scheduled | 2026-12-06 00:43:42 |
| `espn_inventory/nba_401909452_q1_timeout_scoreboard.json` | mid-Q1 during a full timeout | 2026-12-06 00:52:47 |
| `espn_inventory/nba_401909452_q1_timeout_summary.json` | mid-Q1 during a full timeout | 2026-12-06 00:52:47 |
| `espn_inventory/nba_401909452_q1_core_situation.json` | core `situation`, Q1 3:10 | 2026-12-06 01:04:44 |
| `espn_inventory/nba_401909452_q1_core_status.json` | core `status`, Q1 3:10 | 2026-12-06 01:04:44 |
| `espn_inventory/nba_401909452_q1_end_summary.json` | end of Q1 (`STATUS_END_PERIOD`) | 2026-12-06 01:11:10 |
| `espn_inventory/nba_401909452_halftime_scoreboard.json` | halftime | 2026-12-06 01:40:25 |
| `espn_inventory/nba_401909452_halftime_summary.json` | halftime | 2026-12-06 01:40:25 |
| `espn_inventory/nba_401909453_pre_summary.json` | MEM @ POR, pre-game summary (injury report) | 2026-12-06 01:04:39 |

How every fixture was trimmed (same script for all):

- Provider pricing fields removed at every depth: the summary top-level
  pricing blocks, `header.competitions[0]` and scoreboard `competitions[]`
  pricing blocks, the pre-game projection block, the top-level scoreboard
  `provider` object and `meta.picker_topic`.
- Dropped as irrelevant bulk: summary `news`, `article`, `videos`,
  `standings`, `lastFiveGames`, `seasonseries`, `leaders`, `broadcasts`,
  `ticketsInfo`; scoreboard `leagues` and per-competition `tickets`,
  `highlights`, `broadcast(s)`, `geoBroadcasts`, `leaders`, `headlines`,
  `venue`; and every `links`, `logo(s)`, `images`, `headshot` and `flag` key.
- Scoreboards keep only event 401909452 (`events[]` filtered).
- Any summary over 300 KB would keep only its last 80 plays; no fixture
  reached that size, so no plays were cut.
- Everything else is byte-for-byte what ESPN sent, re-indented.
