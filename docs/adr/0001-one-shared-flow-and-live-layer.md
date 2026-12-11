# All four sports use one shared Game flow, Replay and live-view layer

Status: Accepted (owner, 2026-12-11)
Applies to: front-office (aggregator), NBA_analytics, NFL_analytics, WNBA_analytics, MLB-Analytics
Source: kailot-harris/front-office#419

## Decision
"We need to build the infrastructure so there can be parity in computation mechanics and ui" (owner, 2026-12-11, #419).

In the spec interview the same day, the owner answered "Y, shared layer" to: build one shared flow/live layer and move NBA and NFL onto it. On order: "we can do both nfl and nba now". On switching over: "Y, match first", meaning no sport's old flow code is removed until the shared layer reproduces that sport's archived and live win probability within rounding. On where it lives, the owner answered "Y, keep it in shared-live" (2026-12-11): the layer sits next to the shared WP models in `assets/shared-live/` and is copied into each sport repo the same way `fo-shared` is. On the sport list the landing page reads, the owner answered "Y, three flags" (2026-12-11): it records, per sport, model present, archives present and match check passed, and a sport gets Replay and live win probability only when all three are true.

Why: the four sports must work the same way and not be special-cased. Per-sport copies of the flow code would drift, which is the problem the epic exists to end.

## Enforced by
- front-office: match-check harness and sport list, to be added by kailot-harris/front-office#429
- front-office: `assets/landing/digest.js` `REPLAY_SPORTS` and `LIVE_WP`, to be replaced by the sport list in kailot-harris/front-office#435

## Considered options
- Port NBA's flow code into each sport repo and adapt it there. Rejected: four copies that drift.
- Build the layer new with WNBA first and leave NBA/NFL until their offseasons. Rejected: the owner chose to move NBA and NFL now, with the match check as the guard. This accepts that the NFL move overlaps the playoffs and #287.
