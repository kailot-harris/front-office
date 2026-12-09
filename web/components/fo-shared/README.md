# fo-shared (synced)

Shared UI for the C1 hub navigation and the E2 detail pattern
(front-office spec `audit/specs/c1-e2-spec-2026-12-08.md`, decision 10).

- **Source:** `C:\Users\kailo\kayceeslices\front-office\fo-shared-ui\`.
- **Copies:** `web/components/fo-shared/` in each sport repo, byte-identical.
- **Sync:** `node scripts/sync-fo-shared-ui.mjs <sport web dir>...` from the front-office folder.
  It also writes `web/lib/fo-shared.json` (sha256 per file).
- **Drift check:** `web/tests/unit/foShared.test.ts` in each sport (runs in CI with vitest),
  and `node scripts/sync-fo-shared-ui.mjs --check <sport web dir>...` across sports.
- **Per sport:** only `web/lib/foSportConfig.ts` (hub contents, sport colour), which is not synced.

Never edit a copy in a sport repo; change the source and re-run the sync.
