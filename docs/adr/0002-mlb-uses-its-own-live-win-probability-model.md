# MLB's live win probability comes from the site's own model, not an outside feed

Status: Accepted (owner, 2026-12-11)
Applies to: MLB-Analytics, front-office (aggregator)
Source: kailot-harris/front-office#419

## Decision
Asked "Should MLB's live model be our own, fitted in R from past play-by-play?", the owner answered "Y, our own model" (spec interview, 2026-12-11, #419).

The model is a win-expectancy table by inning, which half, outs, men on base and score difference, fitted in R and shifted by the site's pre-game prediction. That is the same approach as the NBA and NFL models, which parity in computation (0001) requires. Showing ESPN's or another provider's numbers would make MLB the only sport not using the site's own method.

## Not yet confirmed by the owner
- The historical play-by-play source and the seasons fitted on are left to the builder (#433). The Statcast pitch cache (`mlb_ingest.R`) is one candidate, but not its win-expectancy columns.

## Enforced by
- front-office: `docs/win-probability-added.md`, MLB row (do not use `wpaTotal` in `clutch_leverage_metrics.json`, MLB's own win-probability feed, or Statcast win-expectancy columns)
- front-office: `assets/shared-live/wp/mlbLiveWp.js`, to be added by kailot-harris/front-office#433

## Considered options
- Use ESPN's MLB win probability. Rejected: not the site's method, and the "How this is computed" link would point to a third party. Likely to be suggested again because it is much less work.
