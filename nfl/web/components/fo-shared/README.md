# fo-shared (synced)

Shared UI for the C1 hub navigation, the E2 detail pattern
(front-office spec `audit/specs/c1-e2-spec-2026-12-08.md`, decision 10) and My Teams
(front-office#312).

- **Source:** `shared-ui/` in the front-office repo (kailot-harris/front-office). It moved
  there from the unversioned `front-office/fo-shared-ui/` folder on 2026-12-09.
- **Copies:** `web/components/fo-shared/` (with its `live/` subfolder) in each sport repo, byte-identical.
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

## Live win probability (#352)

- `live/wp/`: the NBA and NFL live win-probability models, moved here from each sport's
  `web/lib/live/` so the sport cards and the landing page show the same number for the same
  game state. Plain ES-module JavaScript with hand-written `.d.ts` files and no package imports,
  so the landing page can load them without a build step (like `liveBudget.js`).
  - `nbaLiveWp.js`: NBA score, clock, possession and injury terms (`liveHomeWp`,
    `pregameMargin`, `computeInjuryAdjustment`, ...).
  - `nflLiveWp.js`: NFL score and clock. `nflSituationWp.js`: the situation-aware model from
    `live_wp_model.json`, with `parseLiveWpModel` (a hand-written check that accepts exactly
    what the sport's zod schema accepted).
  - `wnbaLiveWp.js` (#401): the NBA formula with the WNBA clock (four 10-minute quarters,
    5-minute overtime); score, clock and possession terms. No injury term. The WNBA pipeline
    writes its per-game curves with the same arithmetic (WNBA `R/live_wp.R`).
  - `common.js`: the parts the sports share (`normCdf`, `normInv`, `pregameMargin`, ...).
  - Import by path, per sport: `@/components/fo-shared/live/wp/nbaLiveWp` (both sport modules
    export `liveHomeWp`, so they are not in `index.ts`).
- **No made-up numbers:** a missing input (lead, period, clock, margin, sigma) gives `null`, and
  the card shows no figure. The arithmetic is otherwise the sport code's, unchanged.
- **Parity:** `live/wp/_fixtures/parity.json` holds game states with the outputs of the sport
  TypeScript (commits in its `source`); the WNBA cases, which had no TypeScript before, are
  pinned to `wnbaLiveWp.js` and cross-checked against WNBA `R/live_wp.R` (`source.wnba`). `node --test tools/test_live_wp_parity.mjs` checks this
  folder; `_test/liveWpParity.test.ts`, synced to `web/tests/unit/`, checks each sport's copy.
  A fixture value never changes unless the sport model changes on purpose.

## Live win-probability sparkline (#353)

- `live/wpHistory.js`: history the browser collects from its own polls, one point per poll
  (no extra ESPN calls). The last 10 minutes, in `sessionStorage` under
  `fo-wp-history:<sport>:<gameId>`. `appendPoint`, `readHistory`, `dropGame` (call it once the
  game is published final) and `describe(points, label)`, the text equivalent ("BOS win
  probability moved from 54% to 71% over the last 10 min"), null under 3 points. Blocked or
  full storage keeps nothing and never throws. Tests: `node --test tools/test_wp_history.mjs`.
- `WpSparkline.tsx`: `<WpSparkline points={points} teamLabel="BOS" />`. Under 3 points it shows
  "collecting…"; otherwise an SVG line (`role="img"`, labelled by the `describe()` text, which
  is also in the page for screen readers). Colours are `--fo-*` tokens only. Component test:
  `_test/WpSparkline.test.tsx`, synced to `web/tests/components/` (jsdom).
- `shared-ui/live/**` is synced to `web/components/fo-shared/live/**`, subfolders included.

## Percentiles and z-scores (#382, ZS-2.1)

Display side of the ZS-1 convention (`docs/zscore-convention.md` sections 3 and 4). No sport page
uses these yet; each phase issue wires them in.

- `standardScores.ts` (no React): ordinal ("92nd"), z type in words, the outlier test
  `|round(z, 2)| >= outlier_abs_z`, the tooltip lines, `percentileHeaderLabel()` for the column
  header ("Percentile among guards, 2026-27"), and `readStandardScore(row, block, stat, opts)`, which
  pulls one stat's props from a row and its file's `standard_scores` block (snake_case,
  camelCase or nested `{ value, percentile_league, ... }`; `opts.path` for nested, `opts.position`
  makes the position group the headline and adds the league line).
- `PercentileCell.tsx`: value plus ordinal for `ranked`; muted value, "early read" and the sample
  for `early_read`; the value only for `hidden`, `pending_335`, no status or a null percentile.
  The peer group goes in the column header, not the cell. The percentile is never flipped.
- `StandardScoreTooltip.tsx`: a real button; opens on hover, focus and tap, closes on Escape and blur.
- `OutlierMarker.tsx`: diamond outline, arrow and "Outlier" (`compact` drops the word; the accessible
  name always has it). Shape and text, so it holds in greyscale, print and forced colours.
- Test: `_test/StandardScores.test.tsx`, synced to `web/tests/components/` (jsdom).
- `standardScores.ts` also holds `compareNullsLast` and `leaderCardStatus`, which every sport's
  `lib/standardScoreDisplay.ts` used to copy. The rest of that file stays per sport (stat lists,
  peer labels, row types and methodology wording differ); each re-exports these two.

## Score view switcher (#383 to #386)

Moved here from the four sports' `web/components/` once all four were live with no launch date.
Import both by path (`@/components/fo-shared/ScoreViewContext`), not through `index.ts`: they are
client components, and the sports already import them by one path each.

- `ScoreViewContext.tsx`: `ScoreViewProvider` (one per page), `useScoreView()`
  (`{ view, setView, enabled, pageStyles }`), the `fo:score-view` localStorage key,
  `SCORE_VIEW_LAUNCH` (null: live; the `launch` prop still takes a date for tests),
  `ZScoreCell`, `ScoreCell`, `StaticScoreText` (plain text for a row that is itself a
  button; NBA Clutch and Defense) and `useNearViewport`.
- `ScoreViewSwitcher.tsx`: the Raw / Percentile / z-score radio group. Its colours are
  Tailwind arbitrary values on `--fo-*` tokens (`text-[color:var(--fo-text-muted)]`), because the
  sports' Tailwind token names differ; `bg-accent-600` is defined by all four.
- Each sport's raw view decides what it adds (NBA, WNBA and MLB show the outlier marker where
  the old pill was; NFL adds nothing), so that stays in the sport's page code.

## Site search (#318, SS-2)

- `SiteSearch.tsx`: the search in each sport app's header. Each layout renders
  `<SiteSearchHeader sport="nba" siteBase={process.env.PAGES_BASE_PATH ?? ''} />` once, first in
  the content column (beside the sidebar, not in it). A "Search" button, or "/" anywhere except a
  text field, opens a panel (a full-width sheet under 768px); the index is fetched the first time
  it opens. Up/Down, Enter, Esc as on the landing page. Every result is a plain `<a href>`, so a
  result in another sport opens that app.
- `siteSearchIndex.ts` (no React): matching and ranking, the landing search's
  (`assets/landing/search.js`) plus one rule: inside each group, followed teams, then the app's own
  sport, then the others. Reads `search-index.json` at the site root (SS-1, #317;
  `tools/build_search_index.mjs`). Named apart from `SiteSearch.tsx` because Windows and macOS
  file systems ignore case.
- Tests: `node --test tools/test_site_search.mjs` (same results as the landing search with no
  current sport, on the index built from the mirrors; not yet in CI, which needs a workflow
  change); `_test/SiteSearch.test.tsx`, synced to `web/tests/components/` (jsdom); and each
  sport's `tests/e2e/site-search.spec.ts` (its own file, not synced).

## Freshness and source line (#267, D4)

- `freshness.js` (no React, no imports; types in `freshness.d.ts`): `payloadGeneratedAt(...payloads)`
  (latest `generated_at` / `generatedAt`, array rows included), `formatUpdatedStamp()`
  ("2026-12-08", the UTC date only; the full stamp stays in `<time dateTime>`), `freshnessState()`, `describeAge()`.
- `STALE_AFTER_HOURS` is 26, the limit of the live-site freshness alert (`tools/check_live_freshness.mjs`,
  #411). Off-season (`season_state` "offseason" in the sport's `landing_digest.json`) is never stale.
- `DataFreshness.tsx`: `<DataFreshness generatedAt source seasonState />` under the page's h1, in the main
  area. Renders nothing without a usable `generated_at`. Always shows `"Updated <date> · Source: <source>"`
  with no visitor-facing age note or late-date tinting (front-office#449). Each sport keeps one thin wrapper
  that passes its season state and its source names; pages keep calling the wrapper.
- Tests: `node --test tools/test_freshness.mjs`; `_test/FreshnessLine.test.tsx`, synced to `web/tests/components/`.
- The live-feed fallback line is `LIVE_UNAVAILABLE` in `liveBudget.js` (#268), the same words on every sport
  and on the landing page.

## Team page sections

`TeamPageLayout.tsx` places the fixed sections in order (standing, schedule, roster, cap,
coach, rotations, model-vs-reality). Any other id is a sport's own section: it renders
after the fixed ones, in the order given, in the same frame with
`data-testid="team-section-<id>"` (for example NBA's Shot defence could pass
`{ id: 'shot-defence', ... }` instead of rendering after the layout).

Never edit a copy in a sport repo; change the source and re-run the sync.

## Game flow components (#434, epic #419)

- `live/flow/` holds the shared flow layer (#429: archive format, producer, replay maths,
  sport list) and, from #434, its React side. Sport-neutral: the sport passes its own chart
  position (`gameSec`), replay steps (`burstOf` through `burstEnds`), period marks and a label
  for where a play sits; nothing here knows a sport's clock or innings.
  - `FlowChart.tsx`: the stored win-probability curve (score margin when the archive has none),
    with a cursor, click or drag to jump, arrow keys to step.
  - `GameFlowReplay.tsx`: score, win probability, play text, play/pause, step and 1x/2x over
    the chart; `renderStats(index)` adds the sport's own figures for the current play.
  - `stopStreaks.js`: consecutive possessions in which one defense keeps the other side from
    scoring, read from the `nba` / `wnba` play block (other sports give none). With `runLabels`
    on, a basketball replay adds them to its list of runs.
  - `useFlowArchive.ts`: fetches `<basePath>/data/flow/<gameId>.json` when the tab opens and
    checks it with `archive.js parseArchive`, or the sport's own `parse` (module-level, so stable)
    when it narrows the format. Callers pass their basePath (no `@/` imports here).
  - `GameFlowReplay`, `GameFlowTab` and `useFlowArchive` are generic over the archive type, so a
    sport's narrower archive (e.g. NBA plays with an `nba` block) types its callbacks.
  - `GameFlowTab.tsx`: loading, "No replay archived for this game." and error states around
    the sport's `renderArchive(archive)`.
- Styles use only `--fo-*` tokens in scoped `<style>` blocks; icons are inline SVG.
- Test: `_test/GameFlowReplay.test.tsx` (jsdom), on one real archive,
  `live/flow/_fixtures/mlb_flow_824056.json`.
- `--landing` copies `live/**`, so these files also appear under `assets/shared-live/flow/`;
  the landing page does not load them.

## Why the model said this (#320, WM-1)

- `reasonShape.ts`: the per-game input shape (`ModelReasons`: `game_id`, `generated_at`,
  `home_team`, `away_team`, `home_win_probability`, `unit` (`points` or `log_odds`), `factors`
  largest first, each `{ key, label, favors: 'home'|'away', size, description }`, optional
  `model_label`, optional `second` (another model's breakdown: `title`, `intro`, its own
  `home_win_probability`, `unit`, `factors`, `model_label`) and `missing_note`) and pure helpers: `signedFactor` (a home-perspective signed value as a factor;
  zero is left out), `orderReasonFactors`, `modelReasonsHeadline`, `formatReasonSize`. No React.
- `ModelReasons.tsx`: `<ModelReasonsBlock reasons methodologyHref teamName? />`. Headline, the top
  4 factors as bars (away left, home right), the rest behind a native `<details>` "Show all", what
  the bars measure, `generated_at` and the methodology link. Null or no factors renders one line,
  "No breakdown for this game." `second` renders as its own h4 section under the first, with its
  own headline and number; the two are never merged. Chances print with one decimal, as the
  panel headers do. No hooks. Anchor id `why-the-model` for `?section=why` links.
  The whole block is a native `<details>` drawer, closed to its title line (plus the biggest
  factor when it fits) until opened; a panel handling `?section=why` sets
  `#why-the-model > details` open before it scrolls.
- Each sport owns its adapter (NBA `web/lib/modelReasons.ts`: the main forecast's
  `margin_waterfall` points first, then `xgboost_shap.factors` as `second`, owner decision
  2026-12-12 "show and contextualize both"; NFL `web/lib/modelReasons.ts` from the waterfall steps in
  `week_attribution/<season>_<week>.json` or `games/<id>.json`), including the plain labels for raw
  feature names. Component test: `_test/ModelReasons.test.tsx` (jsdom).

## Browser settings (NBA_analytics#643)

- `settingsKeys.js` (no React, no imports; types in `settingsKeys.d.ts`): every browser-storage key the
  shared code uses, with its default, allowed values, `<html>` attribute and whether a reset clears it.
  Add a key here first, then run `node tools/build_fo_settings.mjs`.
- `assets/fo-settings.js` is the store, `window.foSettings`: `get(key)`, `set(key, value)`, `reset()`, and the
  `fo-settings-change` event on `window` (`detail` is `{ key, value }`; `key` is null when any setting may have
  changed). It is a plain blocking `<script>` in `<head>`, after the theme CSS, and puts the stored choices on
  `<html>` before first paint. Its key list is a generated copy of `settingsKeys.js`.
- "Not set" reads as `''`, except the theme (`marquee`), the color temperature (`6500`) and the score view
  (`raw`). Setting a key to its default, `''` or null removes it from storage.
- `useFoSetting.ts`: `const density = useFoSetting('fo-density')`. Change a setting with
  `window.foSettings?.set(key, value)`.
- `assets/fo-switcher.js` only wires the footer controls to the store.
- `ScoreViewContext` follows `fo-settings-change`. `DetailPanel` and each sport's sidebar read their key once,
  when they mount, so a reset reaches them on the next page load.
- `SettingsPanel.tsx` (NBA_analytics#644): the gear in `SiteSearchHeader` and the panel it opens. The gear
  stays invisible, with its space kept, until `window.foSettings` exists. The panel is drawn at the end of
  `<body>`, not in the header. Add a setting's row only in the release that makes the setting work.
- The landing page, `/guide/` and `/how-it-works/` use `assets/fo-settings-panel.js`, the same panel without
  React: change the two together. `SETTINGS_CSS` in `SettingsPanel.tsx` is repeated in `assets/site-header.css`,
  and `node tools/check_site_header_drift.mjs` fails when they differ.
- Tests: `node --test tools/test_fo_settings.mjs` (store, key list, and a scan that fails on an unlisted key),
  `node --test tools/test_fo_settings_browser.mjs` (needs playwright), and `_test/useFoSetting.test.tsx` and
  `_test/SettingsPanel.test.tsx`, synced to `web/tests/components/`.
