# fo-shared (synced)

Shared UI for the C1 hub navigation, the E2 detail pattern
(front-office spec `audit/specs/c1-e2-spec-2026-12-08.md`, decision 10) and My Teams
(front-office#312).

- **Source:** `shared-ui/` in the front-office repo (kailot-harris/front-office). It moved
  there from the unversioned `front-office/fo-shared-ui/` folder on 2026-12-09.
- **Copies:** `web/components/fo-shared/` in each sport repo, byte-identical.
- **Sync:** `node tools/sync-fo-shared-ui.mjs <sport web dir>...` from the front-office repo,
  into sport-repo checkouts (never into front-office's own `mlb/ nba/ nfl/ wnba/` mirrors).
  It also writes `web/lib/fo-shared.json` (sha256 per file).
- **Drift check:** `web/tests/unit/foShared.test.ts` in each sport (runs in CI with vitest),
  `node tools/sync-fo-shared-ui.mjs --check <sport web dir>...` (copies match this folder) and
  `--mirrors` (the four sport copies agree with each other) in front-office CI.
- **Release order** for a change here: see the header of `tools/sync-fo-shared-ui.mjs`.
- **Per sport:** only `web/lib/foSportConfig.ts` (hub contents, sport colour), which is not synced.

## My Teams (#312)

- `myTeams.ts`: the `fo-teams` localStorage value, `{"v":1,"teams":[{"sport":"nba","team":"BOS"}]}`,
  plus `teams_index.json` loading. No React, so it is also tested from plain Node.
- `useMyTeams.ts`: the hook (read, follow, unfollow, toggle, move, setTeams; syncs across tabs).
- `FollowButton.tsx`, `FollowedHighlight.tsx` (row and chart-point highlight), `TeamPicker.tsx`.
- The landing and guide pages use the plain-JS twin `assets/fo-my-teams.js`, which must keep the
  same format; `node --test tools/test_fo_my_teams.mjs` checks both sides agree.

## Forecast ledger figures (#297)

- `ledgerStats.ts`: turns a sport's `forecast_ledger.json` into the Track record (SB-6, #299)
  and Model vs reality (SB-7, #300) figures, and later the scoreboard's (SB-9, #301). No React.
  Definitions match each sport's `projections_diagnostics.json` genuine block.
- Minimums (owner, 2026-12-09): 50 genuine results before the Track record headline shows,
  10 finished games before a team's section shows.
- `TrackRecord.tsx`: the Model hub "Track record" tab (SB-6, #299). Withdrawn from all four sites on 2026-12-10 (owner) pending major improvements: no sport has the page or the tab now; the component and `ledgerStats.ts` stay for the rework. Each sport adds a server page
  `web/app/track-record/page.tsx` that reads `public/data/forecast_ledger.json` and renders
  `<TrackRecordTab ledger sportLabel methodologyHref />`, plus one `{ label: 'Track record', href: '/track-record' }`
  tab in its `model` hub in `lib/foSportConfig.ts`. `ledgerSeasonStatus()` decides the out-of-season state.
  Component test: `_test/TrackRecord.test.tsx`, synced to `web/tests/components/` (jsdom); it also checks the
  sport's own ledger against its `projections_diagnostics.json` genuine block.
- `ModelVsReality.tsx` (SB-7, #300): the team page section. The page calls
  `modelVsReality(ledger, team)` and passes the section only when that is not null; the
  component formats the figures and links each miss to the sport's game page (`gameHref`).
- Tests: `node --test tools/test_ledger_stats.mjs` (not yet in CI: adding it means a workflow
  change, which needs the owner).

## Team page sections

`TeamPageLayout.tsx` places the fixed sections in order (standing, schedule, roster, cap,
coach, rotations, model-vs-reality). Any other id is a sport's own section: it renders
after the fixed ones, in the order given, in the same frame with
`data-testid="team-section-<id>"` (for example NBA's Shot defence could pass
`{ id: 'shot-defence', ... }` instead of rendering after the layout).

Never edit a copy in a sport repo; change the source and re-run the sync.
