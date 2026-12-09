import { test, expect, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * My Teams in the WNBA app (front-office#315, MT-4; shared code front-office#312).
 * Storage is the shared `fo-teams` value: {"v":1,"teams":[{"sport":"wnba","team":"LV"}]}.
 */
const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;
const FOLLOW_LV = JSON.stringify({ v: 1, teams: [{ sport: 'wnba', team: 'LV' }] });

/** Seed fo-teams before any page script runs (null = no teams followed). */
async function seed(page: Page, value: string | null) {
  await page.addInitScript((v) => {
    try {
      if (v === null) window.localStorage.removeItem('fo-teams');
      else window.localStorage.setItem('fo-teams', v);
    } catch {
      /* storage blocked: the page treats it as no teams */
    }
  }, value);
}

/** React errors (hydration mismatches #418/#425 and friends) and uncaught page errors. */
function collectErrors(page: Page): string[] {
  const errors: string[] = [];
  page.on('pageerror', (e) => errors.push(`pageerror: ${e.message}`));
  page.on('console', (m) => {
    if (m.type() === 'error') errors.push(`console: ${m.text()}`);
  });
  return errors;
}

async function axeBlocking(page: Page): Promise<string[]> {
  const results = await new AxeBuilder({ page })
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
    .analyze();
  return results.violations
    .filter((v) => v.impact === 'serious' || v.impact === 'critical')
    .map((v) => `${v.id} (${v.impact}): ${v.nodes.length} node(s) e.g. ${v.nodes[0]?.target.join(' ')}`);
}

test('the team page has a Follow button that saves the team', async ({ page }) => {
  await seed(page, null);
  await page.goto(`${BASE}/teams/LV/`, { waitUntil: 'load' });
  const button = page.getByRole('button', { name: 'Follow Las Vegas Aces' });
  await expect(button).toBeVisible();
  await expect(button).toHaveAttribute('aria-pressed', 'false');
  await button.click();
  const pressed = page.getByRole('button', { name: 'Following' });
  await expect(pressed).toHaveAttribute('aria-pressed', 'true');
  const stored = await page.evaluate(() => window.localStorage.getItem('fo-teams'));
  expect(JSON.parse(stored ?? 'null')).toEqual({ v: 1, teams: [{ sport: 'wnba', team: 'LV' }] });
  await pressed.click();
  await expect(page.getByRole('button', { name: 'Follow Las Vegas Aces' })).toHaveAttribute('aria-pressed', 'false');
});

test('a followed team shows as followed on its team page, with no React errors', async ({ page }) => {
  const errors = collectErrors(page);
  await seed(page, FOLLOW_LV);
  await page.goto(`${BASE}/teams/LV/`, { waitUntil: 'networkidle' });
  await expect(page.getByRole('button', { name: 'Following' })).toHaveAttribute('aria-pressed', 'true');
  expect(errors.filter((e) => /react|hydrat|minified/i.test(e) || e.startsWith('pageerror'))).toEqual([]);
});

test('a followed team is marked in the standings table, and only that team', async ({ page }) => {
  const errors = collectErrors(page);
  await seed(page, FOLLOW_LV);
  await page.goto(`${BASE}/?tab=table`, { waitUntil: 'networkidle' });
  const row = page.locator('tr[data-followed="true"]');
  await expect(row).toHaveCount(1);
  await expect(row.locator('a[data-team-link="LV"]').first()).toBeVisible();
  await expect(row.getByTestId('followed-mark')).toHaveText(/Followed/);
  await expect(page.locator('[data-testid="followed-mark"]')).toHaveCount(1);
  expect(errors.filter((e) => /react|hydrat|minified/i.test(e) || e.startsWith('pageerror'))).toEqual([]);
});

test('with no followed teams the standings table has no followed marks', async ({ page }) => {
  await seed(page, null);
  await page.goto(`${BASE}/?tab=table`, { waitUntil: 'networkidle' });
  await expect(page.locator('a[data-team-link="LV"]').first()).toBeVisible();
  await expect(page.locator('[data-followed]')).toHaveCount(0);
  await expect(page.locator('[data-testid="followed-mark"]')).toHaveCount(0);
  await expect(page.locator('.fo-followed')).toHaveCount(0);
});

for (const colorScheme of ['light', 'dark'] as const) {
  test.describe(`My Teams axe (${colorScheme})`, () => {
    test.use({ colorScheme });
    for (const route of ['/teams/LV/', '/?tab=table']) {
      test(`${route} with a followed team has no serious or critical violations`, async ({ page }) => {
        test.setTimeout(180_000);
        await seed(page, FOLLOW_LV);
        await page.goto(`${BASE}${route}`, { waitUntil: 'networkidle' });
        await expect(page.locator('[data-followed="true"], [aria-pressed="true"]').first()).toBeVisible();
        expect(await axeBlocking(page)).toEqual([]);
      });
    }
  });
}
