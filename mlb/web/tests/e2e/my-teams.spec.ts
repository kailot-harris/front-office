import { test, expect, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * My Teams in the MLB app (front-office#316, MT-5): the follow button on team pages,
 * the followed-team mark in standings, followed teams first in a team picker, and no
 * change at all for a visitor who follows nothing. Runs in the light and dark projects.
 */
const KEY = 'fo-teams';
const FOLLOW_NYY = JSON.stringify({ v: 1, teams: [{ sport: 'mlb', team: 'NYY' }] });

async function followBeforeLoad(page: Page, value: string): Promise<void> {
  // Only on the first document: later reloads keep whatever the page itself stored.
  await page.addInitScript(
    ([k, v]) => {
      if (!sessionStorage.getItem('mt5-seeded')) {
        localStorage.setItem(k, v);
        sessionStorage.setItem('mt5-seeded', '1');
      }
    },
    [KEY, value],
  );
}

async function axeBlocking(page: Page) {
  const results = await new AxeBuilder({ page })
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
    .analyze();
  return results.violations
    .filter((v) => v.impact === 'serious' || v.impact === 'critical')
    .map((v) => ({ id: v.id, nodes: v.nodes.slice(0, 5).map((n) => n.target.join(' ')), count: v.nodes.length }));
}

test.describe('My Teams', () => {
  test('team page: the follow button follows the team and the standings mark it', async ({ page }) => {
    await page.goto('/teams/NYY/');
    const btn = page.getByTestId('follow-button');
    await expect(btn).toHaveAccessibleName('Follow New York Yankees');
    await expect(btn).toHaveAttribute('aria-pressed', 'false');
    await btn.click();
    await expect(btn).toHaveAttribute('aria-pressed', 'true');
    await expect(btn).toHaveAccessibleName('Following');
    expect(await page.evaluate((k) => localStorage.getItem(k), KEY)).toBe(FOLLOW_NYY);

    await page.goto('/teams/');
    const rows = page.locator('tr[data-followed="true"]');
    await expect(rows).toHaveCount(1);
    await expect(rows.first()).toContainText('New York Yankees');
    await expect(rows.first().getByTestId('followed-mark')).toContainText('Followed');
    await expect(rows.first()).toHaveClass(/fo-followed/);
  });

  test('a stored follow shows on the team page and in standings', async ({ page }) => {
    await followBeforeLoad(page, FOLLOW_NYY);
    await page.goto('/teams/NYY/');
    await expect(page.getByTestId('follow-button')).toHaveAttribute('aria-pressed', 'true');
    await page.goto('/teams/');
    await expect(page.locator('tr[data-followed="true"]')).toHaveCount(1);
    await expect(page.locator('tr[data-followed="true"]')).toContainText('New York Yankees');
    // Other teams' pages are not followed.
    await page.goto('/teams/BOS/');
    await expect(page.getByTestId('follow-button')).toHaveAttribute('aria-pressed', 'false');
  });

  test('nothing changes for a visitor who follows no teams', async ({ page }) => {
    await page.goto('/teams/', { waitUntil: 'networkidle' });
    await expect(page.locator('tbody tr').first()).toBeVisible();
    await expect(page.locator('[data-followed]')).toHaveCount(0);
    await expect(page.getByTestId('followed-mark')).toHaveCount(0);
    await expect(page.getByTestId('fo-followed-styles')).toHaveCount(0);
    await page.goto('/playoffs/', { waitUntil: 'networkidle' });
    await expect(page.locator('select[aria-label="Team A"] optgroup')).toHaveCount(0);
  });

  test('another sport\'s follow does not mark an MLB team', async ({ page }) => {
    await followBeforeLoad(page, JSON.stringify({ v: 1, teams: [{ sport: 'nba', team: 'BOS' }] }));
    await page.goto('/teams/', { waitUntil: 'networkidle' });
    await expect(page.locator('tbody tr').first()).toBeVisible();
    await expect(page.locator('[data-followed]')).toHaveCount(0);
  });

  test('the playoff simulator lists followed teams first', async ({ page }) => {
    await followBeforeLoad(page, FOLLOW_NYY);
    await page.goto('/playoffs/');
    const group = page.locator('select[aria-label="Team A"] optgroup').first();
    await expect(group).toHaveAttribute('label', 'Your teams');
    await expect(group.locator('option')).toHaveCount(1);
    await expect(group.locator('option')).toHaveAttribute('value', 'NYY');
  });

  for (const path of ['/teams/NYY/', '/teams/']) {
    test(`axe with a followed team: ${path}`, async ({ page }) => {
      await followBeforeLoad(page, FOLLOW_NYY);
      await page.goto(path, { waitUntil: 'networkidle' });
      if (path === '/teams/') await expect(page.locator('tr[data-followed="true"]')).toHaveCount(1);
      else await expect(page.getByTestId('follow-button')).toHaveAttribute('aria-pressed', 'true');
      const blocking = await axeBlocking(page);
      expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
    });
  }
});
