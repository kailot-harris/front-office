import { defineConfig, devices } from '@playwright/test';

/**
 * End-to-end config for the WNBA Analytics web app.
 *
 * Runs against the PRODUCTION static export (`next build`, then
 * scripts/serve-export.mjs serving out/ under /wnba) rather than
 * `next dev`, because every page here is statically prerendered — dev mode
 * would exercise a different rendering path from the one that ships, and would
 * hide a build-time data error behind an on-demand compile.
 *
 * Set E2E_BASE_URL to point at an already-running server (or a deployment) and
 * the managed webServer is skipped.
 */
const PORT = Number(process.env.E2E_PORT ?? 3100);
const baseURL = process.env.E2E_BASE_URL ?? `http://127.0.0.1:${PORT}`;
// Fixture build server (tests/e2e/fixture-server.mjs); standard-scores.spec.ts reads the same values.
const FIXTURE_PORT = Number(process.env.E2E_FIXTURE_PORT ?? 3101);
const FIXTURE_BASE_URL = `http://127.0.0.1:${FIXTURE_PORT}`;

export default defineConfig({
  testDir: './tests/e2e',
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  // One retry everywhere, not just in CI: browser tests occasionally hit a
  // transient driver-protocol error ("Unterminated string in JSON at position
  // 524288") when many workers share the managed server. A single retry
  // keeps that from failing the gate while a genuine failure still fails twice.
  retries: 1,
  // 3 in CI since the self-hosted host moved to 10 GB of WSL memory and three
  // lock slots (front-office#306). Tests share no state, so more workers only
  // change the order they run in.
  workers: process.env.CI ? 3 : undefined,
  reporter: [
    ['list'],
    ['json', { outputFile: 'test-results/playwright-results.json' }],
    ['html', { outputFolder: 'test-results/playwright-report', open: 'never' }],
  ],
  outputDir: 'test-results/playwright-artifacts',
  timeout: 45_000,
  expect: { timeout: 10_000 },
  use: {
    baseURL,
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
    video: 'off',
  },
  /**
   * Specs are split by project rather than run twice. `mobile.spec.ts` carries
   * its own full route sweep with a real mobile device profile, so running the
   * desktop specs again under a phone viewport would only duplicate work and
   * report the same defects twice.
   */
  projects: [
    {
      name: 'desktop-chromium',
      testIgnore: /mobile\.spec\.ts/,
      use: { ...devices['Desktop Chrome'], viewport: { width: 1440, height: 900 } },
    },
    {
      name: 'mobile-chromium',
      testMatch: /mobile\.spec\.ts/,
      use: { ...devices['Pixel 7'] },
    },
  ],
  webServer: process.env.E2E_BASE_URL
    ? undefined
    : [
        {
          // `next start` cannot serve an `output: 'export'` app.
          command: `node scripts/serve-export.mjs ${PORT}`,
          url: `${baseURL}${process.env.PAGES_BASE_PATH ?? ''}/wnba/`,
          reuseExistingServer: !process.env.CI,
          timeout: 120_000,
          // Not piped: buffering next start's output through the driver is what
          // provokes the protocol error noted above.
          stdout: 'ignore',
          stderr: 'pipe',
        },
        {
          // Test-only fixture pages (front-office#382): a second build with
          // WNBA_E2E_FIXTURES=1, exported to test-results/e2e-fixture-export/ and
          // served on its own port. The real out/ above never contains them.
          command: `node tests/e2e/fixture-server.mjs ${FIXTURE_PORT}`,
          url: `${FIXTURE_BASE_URL}${process.env.PAGES_BASE_PATH ?? ''}/wnba/e2e-fixtures/standard-scores/`,
          reuseExistingServer: !process.env.CI,
          timeout: 600_000,
          stdout: 'ignore',
          stderr: 'pipe',
        },
      ],
});
