import { defineConfig, devices } from '@playwright/test';

/**
 * Accessibility suite (kailot-harris/MLB-Analytics#130).
 *
 * Runs axe against the built static export in `out/` (run `npm run build`
 * first), served by scripts/serve-static-export.mjs because `next start` does
 * not serve `output: 'export'`. Every top-level route is checked in both the
 * light and the dark colour scheme. Set E2E_BASE_URL to test a running server.
 */
// 3140, not 3100: the other sport repos use 3100, and reuseExistingServer would
// otherwise test whichever site is already listening there.
const PORT = Number(process.env.E2E_PORT ?? 3140);
const baseURL = process.env.E2E_BASE_URL ?? `http://127.0.0.1:${PORT}`;

/**
 * Test-only fixture pages (page.e2e.tsx files under app/, front-office#382) are never in the
 * static export: next.config.mjs compiles them only when FO_E2E_FIXTURES=1. A second
 * server, `next dev` with that variable, serves them for the specs that need them
 * (tests/e2e/standard-scores.spec.ts reads E2E_FIXTURE_BASE_URL). Its own port (3341; NBA
 * uses 3301, WNBA 3101), so it never meets the export server or a sibling repo's suite.
 * It writes web/.next, which the export server does not read.
 */
const FIXTURE_PORT = Number(process.env.E2E_FIXTURE_PORT ?? 3341);
const FIXTURE_BASE_URL = `http://127.0.0.1:${FIXTURE_PORT}${process.env.PAGES_BASE_PATH ?? ''}/mlb`;
if (!process.env.E2E_BASE_URL) process.env.E2E_FIXTURE_BASE_URL ??= FIXTURE_BASE_URL;

export default defineConfig({
  testDir: './tests/e2e',
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 1 : 0,
  // 3 in CI (was 2): the axe run is CPU-light per page and the runner has
  // the cores to spare (front-office#306).
  workers: process.env.CI ? 3 : 4,
  reporter: [['list'], ['html', { outputFolder: 'test-results/playwright-report', open: 'never' }]],
  outputDir: 'test-results/playwright-artifacts',
  timeout: 180_000,
  use: { baseURL, trace: 'retain-on-failure' },
  projects: [
    { name: 'light', use: { ...devices['Desktop Chrome'], viewport: { width: 1440, height: 900 }, colorScheme: 'light' } },
    { name: 'dark', use: { ...devices['Desktop Chrome'], viewport: { width: 1440, height: 900 }, colorScheme: 'dark' },
      // A plain HTTP check: the colour scheme cannot change it, so it runs once.
      testIgnore: /routes-200\.spec\.ts$/ },
  ],
  webServer: process.env.E2E_BASE_URL
    ? undefined
    : [
        {
          command: 'node scripts/serve-static-export.mjs',
          env: { E2E_PORT: String(PORT) },
          url: baseURL,
          reuseExistingServer: !process.env.CI,
          timeout: 120_000,
          stdout: 'pipe',
          stderr: 'pipe',
        },
        {
          command: `npx next dev --port ${FIXTURE_PORT} --hostname 127.0.0.1`,
          env: { FO_E2E_FIXTURES: '1' },
          // The fixture page itself, so its first compile happens before the tests start.
          url: `${FIXTURE_BASE_URL}/e2e-fixtures/standard-scores/`,
          reuseExistingServer: !process.env.CI,
          timeout: 240_000,
          stdout: 'pipe',
          stderr: 'pipe',
        },
      ],
});
