# ESPN live-feed field inventory: NFL (front-office #249, NFL part)

Captured 2026-12-06 between 00:24Z and 00:27Z (Saturday evening US time). No NFL game was live at capture time, so
every field below was observed in two game states only: **pre** (Sunday 2026-12-06 games, before kickoff) and
**final** (completed games of 2026-11-26 to 2026-12-03). Everything that only happens while a game is in progress is
listed under [Not observed](#not-observed). Statements about live behaviour that come from reading final payloads are
marked **inferred from final payloads, not observed live**.

The injury questions were re-checked with a live capture on Sunday 2026-12-06; see
[Injury signals](#injury-signals) and [Sunday 2026-12-06 injury capture](#sunday-2026-12-06-injury-capture).

Requests: one GET per endpoint at a time, at least 5.5 s apart, plain public endpoints, no keys.

## Endpoints

| Endpoint | URL | Used by the repo |
| --- | --- | --- |
| Scoreboard | `https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard?dates=YYYYMMDD` | `web/lib/live/espnAdapter.ts` (`scoreboardUrl`, `adaptScoreboard`), polled every 15-60 s live |
| Summary | `https://site.api.espn.com/apis/site/v2/sports/football/nfl/summary?event=<id>` | `web/lib/live/espnAdapter.ts` (`summaryUrl`, `adaptSummary`), polled every 30 s live; `tools/refresh_game_details.R` |
| Core plays | `https://sports.core.api.espn.com/v2/sports/football/leagues/nfl/events/<id>/competitions/<id>/plays?limit=1000` | `web/lib/flow/nflArchive.ts` (`corePlaysUrl`, `parseCorePlays`), game-flow archive only, after the game |
| Core competition roster | `https://sports.core.api.espn.com/v2/sports/football/leagues/nfl/events/<id>/competitions/<id>/competitors/<teamId>/roster` | Not used. Probed only for the inactives question below. |

ESPN week numbering: the scoreboard labels 2026-11-26..11-30 as week 12 and 2026-12-03..12-07 as week 13. The only
completed week-13 game at capture time was KC at LAR (event 401873096, 2026-12-03), so the play-by-play sample adds
nine week-12 games to it.

Games captured (summary): 401873096 KC@LAR, 401873080 PHI@DAL, 401873081 CHI@DET, 401873082 KC@BUF,
401873085 BAL@HOU (overtime), 401873086 LV@CLE, 401873088 NYG@IND, 401873091 SEA@SF, 401873093 NE@LAC,
401873094 CAR@TB. Core plays: 401873080, 401873085, 401873093, 401873094, 401873096. Pre-game summary:
401873105 BUF@NE and 401873098 DET@ATL. Scoreboards: 20261126, 20261129, 20261130, 20261203, 20261206.

## Fixtures

All under `web/tests/fixtures/live/espn_inventory/`. Every fixture carries a `_source` string saying what was
captured and what was removed. In every fixture all provider pricing fields were removed at any depth (the
top-level summary blocks of that kind, the competition-level pricing block on scoreboard and summary header, the
scoreboard's top-level `provider` object, and header links that point to pricing pages), plus ticket blocks.

| Fixture | What | Trimmed? |
| --- | --- | --- |
| `espn_inventory/scoreboard_20261206_pre.json` | Scoreboard, all 12 Sunday games pre-kickoff | Pricing, tickets, highlights and headlines removed; otherwise as captured (135 KB) |
| `espn_inventory/scoreboard_20261203_final.json` | Scoreboard, KC@LAR final | Same removals (13 KB) |
| `espn_inventory/summary_401873105_pre.json` | Summary, BUF@NE before kickoff | Pricing, tickets info, `news`, `article` removed; otherwise as captured (56 KB) |
| `espn_inventory/summary_401873080_final.json` | Summary, PHI@DAL final (raw 630 KB) | Pricing, `news`, `article`, `videos`, `standings`, `leaders`, `winprobability` removed; `drives.previous[].team` cut to id and names (logos dropped); `plays[].teamParticipants[]` cut to `id`, `type`, `order`, `timeout`. All 195 plays kept (280 KB) |
| `espn_inventory/core_plays_401873080_final.json` | Core plays, PHI@DAL final (raw 872 KB) | Each item cut to id, sequenceNumber, type, text, scores, period, clock, scoring flags, penalty/turnover flags, review, start, end, statYardage, team, participants, wallclock; `participants[]` cut to `athlete` and `type`. All 196 items kept (287 KB) |
| `espn_inventory/core_roster_401873096_kc_final.json` | Core competition roster, KC in KC@LAR final | As captured (31 KB) |

Existing fixtures that overlap and were not changed: `web/tests/fixtures/live/espn_summary_kc_la_final.json`
(KC@LAR summary, drives and boxscore only), `web/tests/fixtures/flow/espn_summary_car_tb_final.json`,
`web/tests/fixtures/flow/espn_summary_ot_final.json`, `web/tests/fixtures/flow/espn_core_plays_car_tb_final.json`.

`web/tests/unit/live/espnInventoryFixtures.test.ts` checks the pricing blocks are gone (allowlist of keys at every
level where they appeared) and that `adaptScoreboard`, `adaptSummary` and `parseCorePlays` read every fixture.

## Game-state fields per endpoint

"pre" and "final" columns: what was observed. "Live" column: what the repo's adapter expects during play (from its
schema, `web/lib/live/espnAdapter.ts`), which was **not observed** in this capture.

### Scoreboard (`events[]`)

| Field | JSON path | pre | final | Live (not observed) |
| --- | --- | --- | --- | --- |
| status | `events[].status.type.{name,state,completed,detail,shortDetail}` (copy at `competitions[0].status`) | Present: `STATUS_SCHEDULED`, `pre` | Present: `STATUS_FINAL`, `post` | Adapter expects `state: "in"`, plus `STATUS_HALFTIME` / `STATUS_END_PERIOD` for breaks |
| clock | `events[].status.clock` (seconds), `events[].status.displayClock` | Present, `0` / `"0:00"` | Present, `0` / `"0:00"` | Game clock of the current period |
| period | `events[].status.period` | Present, `0` | Present, `4` (`5` for the OT game) | Current quarter |
| score | `events[].competitions[0].competitors[].score` (string); per quarter in `competitors[].linescores[].value` | Present, `"0"`; no `linescores` | Present, with `linescores` | Running score |
| possession | `events[].competitions[0].situation.possession` (team id), `situation.possessionText` | **Absent** (no `situation` block) | **Absent** | Adapter reads both |
| down | `competitions[0].situation.down` | Absent | Absent | Adapter reads 1-4 |
| distance | `competitions[0].situation.distance`, `situation.shortDownDistanceText` | Absent | Absent | Adapter reads both |
| yard line | `competitions[0].situation.yardLine` (yards from the home goal line), `situation.possessionText` ("ATL 41"), `situation.isRedZone` | Absent | Absent | Adapter derives `yardline100` |
| timeouts | `competitions[0].situation.homeTimeouts`, `situation.awayTimeouts` | Absent | Absent | Adapter reads 0-3 |

The scoreboard is the only one of the three endpoints that names remaining timeouts, and only inside `situation`,
which exists only while a game is in progress (not observed today).

### Summary

| Field | JSON path | pre | final | Live (not observed) |
| --- | --- | --- | --- | --- |
| status | `header.competitions[0].status.type.{name,state,completed,detail}` | Present (`STATUS_SCHEDULED`) | Present (`STATUS_FINAL`) | Not read by the adapter (it takes status from the scoreboard) |
| clock | Not in `header.competitions[0].status` (no `clock`/`displayClock` key in either state). Per play: `drives.*.plays[].clock.displayValue` | No plays | Every play has it | Last play's clock lags the game clock; inferred, not observed live |
| period | Not in header status. Per play: `plays[].period.number`; per drive `drives.previous[].start.period` | No plays | Every play | |
| score | `header.competitions[0].competitors[].score` (string), `.linescores[].displayValue`; per play `plays[].homeScore`/`awayScore` | No `score` key, no `linescores` | Present | |
| possession | `header.competitions[0].competitors[].possession` (boolean); per play `plays[].start.team.id`; drive `drives.previous[].team` | `possession: false` for both teams | `false` for both teams | `drives.current` is the drive under way (adapter reads it); absent in all 10 final payloads |
| down | `plays[].start.down`, `plays[].end.down` | No plays | Present on every play | |
| distance | `plays[].start.distance`, `plays[].start.shortDownDistanceText` ("3rd & 4"), `downDistanceText` | No plays | Present | |
| yard line | `plays[].start.yardLine` (home goal line based), `plays[].start.possessionText` ("KC 29") | No plays | Present | |
| timeouts | No remaining-timeout counter anywhere in the summary. Timeouts appear as plays of type `Timeout` with text "Timeout #N by ABBR at MM:SS." | n/a | 78 `Timeout` plays in 10 games, every one with the "#N by ABBR" text | Use the scoreboard `situation` |

Placeholder values in final play-by-play (all 1,864 plays in 10 games carry `start.down`, `start.distance`,
`start.yardLine` and `start.team`; none were null):

- `Kickoff`, `End of Half`, `End of Game`, `End of Regulation`: `start.down` is `0`, no `shortDownDistanceText`, no `possessionText`.
- `End Period`: down 1-4 kept from the next snap, but no `shortDownDistanceText` / `possessionText`.
- `Official Timeout`: `start.down` is `-1` on 58 of 147; 1-4 on the rest.
- 3 `Penalty` plays have `start.down` `0`.

The adapter already maps down outside 1-4 and empty text to null (`intIn`, `nonEmpty`), so these placeholders do not
reach the model. `plays[].teamParticipants[].timeout: true` is set on a `Timeout` play, but on 20 of 78 the flagged
team was not the team named in the text, so it is not a reliable "who called it" field; read the text.

### Core plays (game-flow archive only)

| Field | JSON path | final |
| --- | --- | --- |
| status | Not in the plays list (no event status) | n/a |
| clock | `items[].clock.value` (seconds), `.displayValue` | Present |
| period | `items[].period.number` | Present |
| score | `items[].homeScore`, `items[].awayScore` | Present |
| possession | `items[].team.$ref`, `items[].start.team.$ref` (team id in the path) | Present |
| down / distance | `items[].start.down`, `.distance`, `.shortDownDistanceText` | Present |
| yard line | `items[].start.yardLine`, `.possessionText`, and `items[].start.yardsToEndzone` (already yardline_100 form) | Present |
| timeouts | Not present (only `Timeout` plays, as in the summary) | n/a |
| players | `items[].participants[].athlete.$ref` (ESPN athlete id in the path) and `.type` (role) | Present |

The core plays list carries one play the summary does not (`Coin Toss`): 196 vs 195 for PHI@DAL, 178 vs 177 for
KC@LAR. Pre-game behaviour of this endpoint and whether it updates during play were not observed.

## Injury signals

| Signal | Answer | Evidence |
| --- | --- | --- |
| (a) Passer named reliably in play-by-play | **Yes** (in final payloads; live timeliness not observed) | See below |
| (b) Inactives readable before kickoff | **Yes, partly** (from about T-80 min in the summary, but capped at 5 entries per team, so incomplete) | See below |
| (c) In-game injury status | **Yes** (Questionable, then Out, about 9 min after the team's update; median) | See below |

### (a) Passer in play-by-play

Two sources, measured over finished games. "Pass plays" are plays of type `Pass Reception`, `Pass Incompletion`,
`Passing Touchdown` or `Pass Interception Return`, spikes excluded.

- **Site summary** (`drives.previous[].plays[]`, what the live view polls): plays have **no athlete objects and no
  athlete ids** (`participants` key absent on all 1,864 plays in 10 games). The passer exists only in
  `plays[].text`. Measured with the same name pattern `web/lib/live/qbChange.ts` uses (`parsePassPlay`):
  **606 of 607 pass plays (99.8%)** name the passer in the short form "P.Mahomes pass ...". The one miss (CHI@DET) is
  a `Passing Touchdown` written in scoring-summary form ("... 6 Yd pass from Caleb Williams ..."), full name only.
  Earlier work found 71 of 71 season-2026 quarterbacks' play-text names match nflverse's
  (`docs/live_qb_change_backtest.md`, roster section).
- **Core plays** (`items[].participants[]`, archive only): **318 of 318 pass plays (100%) carry a participant with
  `type: "passer"` and an athlete id** in `athlete.$ref` (5 games). For each, the athlete's box-score name matched
  the name in the play text on 318 of 318.

By play type (core plays, 5 games; text from the same plays):

| Play | Core role for the QB | Text names him |
| --- | --- | --- |
| Pass (318) | `passer` on 318 | 318 |
| Sack (28, type `Sack`) | `passer` on 28 (plus `sackedBy`) | 28 ("X sacked") |
| Scramble (18, text "scrambles"; type `Rush`, or `Penalty` when wiped out) | `rusher`, never `passer` | 18 ("X scrambles") |
| Spike (3, type `Pass Incompletion`) | `passer` on 3 | 3 ("X spiked the ball") |
| Two-point try (3, inside the touchdown play's text) | `patPasser` on 3 | 3 ("TWO-POINT CONVERSION ATTEMPT. X pass to ...") |
| Pass wiped out by a penalty (23, type `Penalty`, "No Play") | `passer` on 22, `patPasser` on 1 (a two-point try) | 23 |

So the passer can be identified on every kind of dropback; the rule in `docs/live_qb_change_backtest.md` that
counts only thrown passes has to exclude sacks, scrambles, spikes, two-point tries and `Penalty` plays itself, which
`parsePassPlay` already does from the text. Reviewed plays: the final text holds both rulings ("... the play was
REVERSED.(Shotgun) ..."); `cleanPlayText` keeps the text after `REVERSED.`.

Not observed: how soon the passer text (summary) or the `passer` participant (core) appears after a snap during a
live game, and whether the core plays feed updates during play at all.

In-game injury mentions: 26 plays in the 10 summaries carry "ABBR-X.Name was injured during the play." in `text`.
This is text only; there is no structured field for it.

### (b) Inactives before kickoff

- The pre-game summaries (401873105, 401873098, captured about 20 h before kickoff) have no roster, depth chart,
  lineup, starters or inactives block. Searched every key and value for inactive/depth/roster/lineup: nothing.
- `injuries[]` is present before kickoff, but it is the **team's current injury list, not a game-day list**:
  exactly 5 entries per team in all 24 team lists across 12 summaries (looks capped at 5), it includes
  `Injured Reserve`, and in final games the entries are dated after the game (e.g. KC@LAR ended 2026-12-04, its
  entries are dated up to 2026-12-05). Path: `injuries[].injuries[].{status, type.name, athlete.id, date}`; here
  `athlete.id` is present and is the ESPN athlete id. `details.fantasyStatus.displayDescription` reads "Inactive"
  for some `Out` players; that is a fantasy status, not the league's inactives list.
- The core competition roster returned **404** for a Sunday game before kickoff (401873105, BUF). After a game
  (401873096, KC) it lists 56 players with `didNotPlay` true for 9, including two backup quarterbacks; it does not
  separate "inactive" from "active but did not play", and `active` was `false` for every entry.
- The official inactives list is released about 90 minutes before kickoff. The 2026-12-06 capture (below) settled
  what ESPN shows in that window:
  - **Summary `injuries[]`**: inactives appear between about **T-83 and T-71 min** for every team captured, as
    `status` "Out" (briefly "Questionable" for a few) with `details.fantasyStatus.abbreviation` **"INACTIVE"**.
    Healthy scratches carry `details.type` "Coach's Decision"; injured ones keep their injury. Entry `date` is about
    T-85 min (the team's release). The list is still **capped at 5 per team**: inactives push out IR and
    Questionable entries, and later in-game injury entries push inactives out again, so the full list of 7 is
    never visible at once. A few inactives were dated later than the release (up to T-59 min).
  - **League injuries feed** (`/football/nfl/injuries`): carries the same `INACTIVE` fantasy status (158 entries at
    the peak, e.g. ARI 7, ATL 6, DET 4), capped at 25 per team, so it holds a team's full inactives list more
    often than the summary does. It updates on the same ~T-85 release.
  - **Core competition roster** inside the window: not captured, still untested.
- So: inactives are readable from about T-80, but no single field marks "inactive" apart from the fantasy status,
  and `status` "Out" is the same value an injured player gets. `injury_scraper.R` reads the league feed's top-level
  `status` only, so it would record a Coach's Decision inactive as "Out" and cannot tell inactive from injured.

### (c) In-game injury status

From the 2026-12-06 capture: **34** injury entries were added during play across the 1 PM games. Lag from the
entry's `date` to the first poll that showed it: median **9 min**, p90 14, max 17 (poll every 5 min, so up to
5 min of that is the poll). Entries arrive as `status` "Questionable"; **7** later flipped to Out. Example:
M. Penix Jr. (ATL) added Questionable at T+29, `fantasyStatus` OUT at T+60, `status` Out at T+65. Two players
were later moved back from Out to Questionable (Penix at T+195, J. Daniels at T+206), so Out is not final.
The play-by-play still names injuries only in text ("was injured during the play").

## Sunday 2026-12-06 injury capture

A local poller saved raw ESPN responses for the 1 PM ET games of 2026-12-06 (kickoff 18:00Z): each game's summary
every 5 min from T-150 to T+240 min, and the league injuries feed every 30 min (47 snapshots). 1,959 responses
in total across NFL and NBA, no fetch errors. The raw files were not committed (about 1 GB); the findings above
come from diffing consecutive snapshots of `injuries[].injuries[]` keyed by team and athlete.

## Live-only behaviour inferred from final payloads

All of the following are **inferred from final payloads, not observed live**:

- Review: a reviewed play stays one play; `plays[].review` holds `{type: "CHALLENGE" | "OFFICIAL" | "OFFICIAL TD",
  upheld, team}` (14 in 10 games) and the text holds the original call and the result. What the feed shows while the
  review is under way is not known.
- Halftime: an `End of Half` play ("END QUARTER 2") with `start.down` 0 and no ball position; the scoreboard status
  the adapter treats as a break is `STATUS_HALFTIME`.
- Quarter breaks: `End Period` plays ("END QUARTER 1/3"); scoreboard break status `STATUS_END_PERIOD`.
- Stoppages: `Official Timeout` (147, often `start.down` -1), `Timeout` (78), `Two-minute warning` (21) are logged as
  plays. Weather or other delays: none appeared as a play type in these 10 games.
- Overtime: BAL@HOU has an `End of Regulation` play and period 5; scoreboard `status.period` 5 after the game.
- Every play has a `wallclock` time (1,864 of 1,864), so time between plays can be measured after the game.

## Not observed

Live game states were not available on the capture date. Each of these needs a capture during a Sunday game:

1. Nulls or missing fields between plays (scoreboard `situation` during dead balls, after a score, during kickoffs
   and extra points).
2. How quickly scoreboard possession, down, distance, yard line and timeouts update after a snap, and whether they
   agree with the summary's latest play.
3. Feed behaviour during a replay review (the in-progress state, before the ruling).
4. Halftime: scoreboard status, clock, period and `situation` during the break.
5. Weather or other delays: status name and clock.
6. End-of-quarter breaks: status and `situation`.
7. `drives.current` in the summary during a drive.
8. Whether the core plays feed updates during play, and how soon the `passer` participant appears.
9. ~~Inactives at T-90 min~~: answered by the 2026-12-06 capture (summary and league injuries feed); the core
   competition roster inside the window is still untested.
10. The scoreboard `situation` block as a whole (absent in pre and final).
