# The 2026 MLB season is held out of the fit that produces its flow archives

Status: Accepted (owner, 2026-12-11)
Applies to: MLB-Analytics, front-office (aggregator); the model-version field applies to all four sports
Source: kailot-harris/front-office#419

## Decision
The owner answered "Y, backfill 2026" (MLB flow archives are backfilled from the 2026 season) and "Y, hold out 2026" to: fit the MLB model only on seasons before 2026, backfill 2026 with that model, and refit with 2026 included before opening day 2027 for live use (spec interview, 2026-12-11, #419).

Asked the same day whether the 2026 archives stay as they are after the refit and are never regenerated with it, the owner answered "y". Asked whether every flow archive records which model version made it, the owner answered "y". The version field is part of the shared archive format, so NBA, NFL and WNBA archives carry it too.

Why: a model fitted on 2026 and then shown back on 2026 looks more accurate than it is. Holding 2026 out makes the backfilled archives an honest record of what the model would have said, and a fair test for "Model vs reality" (#300). The version field stops archives from the held-out and refitted models being mixed up.

## Enforced by
- front-office: model-version field in the shared archive format, to be added by kailot-harris/front-office#429
- front-office: MLB backfill and holdout report, to be added by kailot-harris/front-office#434
- front-office: refit that leaves the 2026 archives untouched, kailot-harris/front-office#436
