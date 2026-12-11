import { defineConfig, devices } from '@playwright/test';
import { specsDeferredToFullTier } from './tests/e2e/routes';

/**
 * End-to-end config for the NBA Analytics web app.
 *
 * Runs against the PRODUCTION export in `out/` rather than `next dev`, because
 * every page here is statically prerendered — dev mode would exercise a
 * different rendering path from the one that ships, and would hide a build-time
 * data error behind an on-demand compile.
 *
 * The server is scripts/serve-static-export.mjs, not `next start`: this app
 * builds with `output: 'export'`, which `next start` refuses to serve outright.
 * It used to be launched here anyway, so the managed webServer exited on boot
 * and Playwright reported a passing stage having run zero tests.
 *
 * Set E2E_BASE_URL to point at an already-running server (or a deployment) and
 * the managed webServer is skipped.
 */
const PORT = Number(process.env.E2E_PORT ?? 3100);
const baseURL = process.env.E2E_BASE_URL ?? `http://127.0.0.1:${PORT}`;

// On a pull request (E2E_SCOPE=core) feature specs the PR does not touch wait
// for the full tier, and the phone project runs only when mobile.spec.ts is
// kept (front-office#306). Full scope runs everything.
const deferredSpecs = specsDeferredToFullTier();
const deferredGlobs = deferredSpecs.map((spec) => `**/${spec}`);
if (deferredSpecs.length) {
  console.log(`[e2e] Pull request tier: ${deferredSpecs.length} feature specs wait for the full tier: ${deferredSpecs.join(', ')}`);
}

/**
 * Test-only fixture pages (page.e2e.tsx files under app/, front-office#382) are never in the
 * static export: next.config.mjs compiles them only when FO_E2E_FIXTURES=1. A second
 * server, `next dev` with that variable, serves them for the specs that need them
 * (tests/e2e/standard-scores.spec.ts reads E2E_FIXTURE_BASE_URL). Its own port, so it
 * never meets the export server. On CI both ports are picked free at run time (the
 * "Pick free ports" step in .github/workflows/ci.yml), so a second suite on the shared
 * runner host cannot hold them. It writes web/.next, which the export server does not read.
 */
const FIXTURE_PORT = Number(process.env.E2E_FIXTURE_PORT ?? 3301);
const FIXTURE_BASE_URL = `http://127.0.0.1:${FIXTURE_PORT}${process.env.PAGES_BASE_PATH ?? ''}/nba`;
if (!process.env.E2E_BASE_URL) process.env.E2E_FIXTURE_BASE_URL ??= FIXTURE_BASE_URL;

export default defineConfig({
  testDir: './tests/e2e',
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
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
  projects: [
    {
      name: 'desktop-chromium',
      testIgnore: [/mobile\.spec\.ts/, ...deferredGlobs],
      use: { ...devices['Desktop Chrome'], viewport: { width: 1440, height: 900 } },
    },
    {
      name: 'mobile-chromium',
      testMatch: /mobile\.spec\.ts/,
      testIgnore: deferredGlobs,
      use: { ...devices['Pixel 7'] },
    },
  ],
  webServer: process.env.E2E_BASE_URL
    ? undefined
    : [
        {
          command: `node scripts/serve-static-export.mjs`,
          env: { E2E_PORT: String(PORT) },
          url: baseURL,
          reuseExistingServer: !process.env.CI,
          timeout: 120_000,
          // Piped, not ignored: if the export is missing the server says so on
          // stdout and exits 1, and that message is the whole diagnosis.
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
