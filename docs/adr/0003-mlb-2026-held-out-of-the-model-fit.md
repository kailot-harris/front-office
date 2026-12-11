# The 2026 MLB season is held out of the fit that produces its flow archives

Status: Accepted (owner, 2026-12-11)
Applies to: MLB-Analytics, front-office (aggregator)
Source: kailot-harris/front-office#419

## Decision
The owner answered "Y, backfill 2026" (MLB flow archives are backfilled from the 2026 season) and "Y, hold out 2026" to: fit the MLB model only on seasons before 2026, backfill 2026 with that model, and refit with 2026 included before opening day 2027 for live use (spec interview, 2026-12-11, #419).

Why: a model fitted on 2026 and then shown back on 2026 looks more accurate than it is. Holding 2026 out makes the backfilled archives an honest record of what the model would have said, and a fair test for "Model vs reality" (#300).

## Not yet confirmed by the owner
- The 2026 archives keep the held-out model after the 2027 refit and are never regenerated with it (agent's reading of the decision, written into #436).
- Each archive records which model version made it (agent's proposal in #436).

## Enforced by
- front-office: MLB backfill and holdout report, to be added by kailot-harris/front-office#434
- front-office: model version on each archive, to be added by kailot-harris/front-office#436
