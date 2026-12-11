import { test, expect, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * Freshness and source line on the core pages (front-office#267, humanity rubric D4), drawn by
 * the shared components/fo-shared/DataFreshness.tsx.
 *
 * - Each core page shows "Updated <time> · Source: <source>" in the main area, taken from the
 *   payload's generated_at.
 * - With the clock 56 hours after that time, NBA in season, the line flags itself stale in
 *   words ("2 days old, a daily update was missed"); one hour after, it does not.
 * - The stale line has no serious or critical axe violations in light or dark mode.
 */
const CORE = ['/', '/matchups', '/players', '/diagnostics', '/cap-sheet'];
const LINE = /^Updated \d{4}-\d{2}-\d{2} · Source: \S.*/;
const H = 3_600_000;

async function stampOf(page: Page, route: string) {
  await page.goto(route, { waitUntil: 'load' });
  const line = page.locator('main').getByTestId('data-freshness').first();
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

test('the line flags in-season data older than 26 hours, and only then', async ({ page }) => {
  const { at } = await stampOf(page, '/matchups');

  await page.clock.setFixedTime(new Date(at + H));
  await page.reload({ waitUntil: 'load' });
  const line = page.locator('main').getByTestId('data-freshness').first();
  await expect(line).toHaveAttribute('data-stale', 'false');
  await expect(page.getByTestId('data-freshness-stale')).toHaveCount(0);

  await page.clock.setFixedTime(new Date(at + 56 * H));
  await page.reload({ waitUntil: 'load' });
  await expect(line).toHaveAttribute('data-stale', 'true');
  await expect(line.getByTestId('data-freshness-stale')).toHaveText('2 days old, a daily update was missed');
});

for (const colorScheme of ['light', 'dark'] as const) {
  test(`the stale line passes axe in ${colorScheme} mode`, async ({ page }) => {
    await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
    const { at } = await stampOf(page, '/matchups');
    await page.clock.setFixedTime(new Date(at + 56 * H));
    await page.reload({ waitUntil: 'load' });
    await expect(page.getByTestId('data-freshness-stale').first()).toBeVisible();
    const results = await new AxeBuilder({ page })
      .include('[data-testid="data-freshness"]')
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    const blocking = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
    expect(blocking.map((v) => `${v.id}: ${v.nodes.map((n) => n.failureSummary).join('; ')}`)).toEqual([]);
  });
}
