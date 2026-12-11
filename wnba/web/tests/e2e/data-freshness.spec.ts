import { test, expect, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * Freshness and source line on the core pages (front-office#267, humanity rubric D4), drawn by
 * components/DataStamp.tsx, a wrapper of the shared components/fo-shared/DataFreshness.tsx.
 *
 * - Each core page shows "Updated <time> · Source: <source>" in the main area, taken from the
 *   payload's own stamp.
 * - WNBA is off-season (landing_digest.json season_state "offseason"), so even 56 hours after
 *   that time the line is not flagged stale: nothing is published daily off-season, the same rule
 *   as the live-site freshness alert (front-office#411).
 * - The line has no serious or critical axe violations in light or dark mode.
 */
// WNBA's export is served under /wnba (and PAGES_BASE_PATH), as in the other WNBA specs.
const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;
const CORE = ['/', '/matchups/', '/players/', '/diagnostics/', '/offseason/'];
const ID = 'data-stamp';
const LINE = /^Updated \d{4}-\d{2}-\d{2} · Source: \S.*/;
const H = 3_600_000;

async function stampOf(page: Page, route: string) {
  await page.goto(`${BASE}${route}`, { waitUntil: 'load' });
  const line = page.locator('main').getByTestId(ID).first();
  await expect(line).toBeVisible();
  const iso = await line.locator('time').getAttribute('datetime');
  expect(iso, 'the line carries its machine-readable time').toBeTruthy();
  return { line, at: Date.parse(iso as string) };
}

for (const route of CORE) {
  test(`${route} shows the freshness and source line in the main area`, async ({ page }) => {
    const { line, at } = await stampOf(page, route);
    expect(Number.isNaN(at)).toBe(false);
    await expect(line).toHaveText(LINE);
  });
}

test('off-season data is never flagged stale', async ({ page }) => {
  const { at } = await stampOf(page, '/matchups/');
  await page.clock.setFixedTime(new Date(at + 56 * H));
  await page.reload({ waitUntil: 'load' });
  const line = page.locator('main').getByTestId(ID).first();
  await expect(line).toBeVisible();
  await expect(line).toHaveAttribute('data-stale', 'false');
  await expect(page.getByTestId(`${ID}-stale`)).toHaveCount(0);
});

for (const colorScheme of ['light', 'dark'] as const) {
  test(`the line passes axe in ${colorScheme} mode`, async ({ page }) => {
    await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
    await stampOf(page, '/matchups/');
    const results = await new AxeBuilder({ page })
      .include(`[data-testid="${ID}"]`)
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    const blocking = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
    expect(blocking.map((v) => `${v.id}: ${v.nodes.map((n) => n.failureSummary).join('; ')}`)).toEqual([]);
  });
}
