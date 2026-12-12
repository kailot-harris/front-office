/**
 * My Teams in the NBA app (front-office#313, MT-2), on the static export.
 *
 * - The team page has the shared Follow button ("Follow Boston Celtics"); pressing it
 *   writes the shared `fo-teams` value and the button reads "Following".
 * - A followed team (set in localStorage, as another sport app or the landing page
 *   would) is marked on its team page and in the standings table.
 * - A visitor who follows no teams sees no mark anywhere on those pages.
 * - Team page and standings stay free of serious or critical axe violations, light and
 *   dark, with a followed team highlighted.
 */
import { expect, test, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

const TEAM = 'BOS';
const BLOCKING = new Set(['serious', 'critical']);
const followed = (teams: string[]) => JSON.stringify({ v: 1, teams: teams.map((team) => ({ sport: 'nba', team })) });

async function seedFollowed(page: Page, teams: string[]) {
  await page.addInitScript((value) => window.localStorage.setItem('fo-teams', value), followed(teams));
}

const followedBits = (page: Page) =>
  page.locator('.fo-followed, [data-followed], [data-testid="followed-mark"], [data-testid="nba-followed-styles"]');

test.describe('My Teams', () => {
  test('the team page Follow button follows and unfollows the team', async ({ page }) => {
    await page.goto(`/teams/${TEAM}`);
    const button = page.getByRole('button', { name: 'Follow Boston Celtics' });
    await expect(button).toBeVisible();
    await expect(button).toHaveAttribute('aria-pressed', 'false');
    await button.click();
    const following = page.getByRole('button', { name: 'Following' });
    await expect(following).toHaveAttribute('aria-pressed', 'true');
    expect(await page.evaluate(() => window.localStorage.getItem('fo-teams'))).toBe(followed([TEAM]));

    // The followed state survives a reload (stored, applied after hydration).
    await page.reload();
    await expect(page.getByRole('button', { name: 'Following' })).toHaveAttribute('aria-pressed', 'true');

    await page.getByRole('button', { name: 'Following' }).click();
    await expect(page.getByRole('button', { name: 'Follow Boston Celtics' })).toHaveAttribute('aria-pressed', 'false');
    expect(await page.evaluate(() => window.localStorage.getItem('fo-teams'))).toBe(followed([]));
  });

  test('a followed team is marked in the standings table', async ({ page }) => {
    await seedFollowed(page, [TEAM]);
    await page.goto('/?tab=table');
    const row = page.locator('table tbody tr[data-followed="true"]');
    await expect(row).toHaveCount(1);
    await expect(row).toContainText(TEAM);
    await expect(row.getByTestId('followed-mark')).toHaveCount(1);
    await expect(row.getByTestId('followed-mark')).toContainText('Followed');
    await expect(page.getByTestId('nba-followed-styles')).toBeAttached();
  });

  test('following from the team page shows in standings', async ({ page }) => {
    await page.goto(`/teams/${TEAM}`);
    await page.getByRole('button', { name: 'Follow Boston Celtics' }).click();
    await expect(page.getByRole('button', { name: 'Following' })).toBeVisible();
    await page.goto('/?tab=table');
    await expect(page.locator('table tbody tr[data-followed="true"]')).toContainText(TEAM);
  });

  test('a visitor who follows no teams sees no followed marks', async ({ page }) => {
    await page.goto('/?tab=table');
    await expect(page.locator('table tbody tr').first()).toBeVisible();
    await expect(followedBits(page)).toHaveCount(0);
    await page.goto(`/teams/${TEAM}`);
    await expect(page.getByRole('button', { name: 'Follow Boston Celtics' })).toHaveAttribute('aria-pressed', 'false');
    await expect(followedBits(page)).toHaveCount(0);
    await page.goto('/momentum');
    await expect(page.locator('tbody tr[data-team]').first()).toBeVisible();
    await expect(followedBits(page)).toHaveCount(0);
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    for (const route of [`/teams/${TEAM}`, '/?tab=table']) {
      test(`${route} with a followed team has no serious or critical axe violations (${colorScheme})`, async ({ page }) => {
        test.setTimeout(120_000);
        await seedFollowed(page, [TEAM]);
        await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
        await page.goto(route, { waitUntil: 'load' });
        if (route.startsWith('/teams')) await expect(page.getByRole('button', { name: 'Following' })).toBeVisible();
        else await expect(page.locator('tr[data-followed="true"]')).toHaveCount(1);
        const results = await new AxeBuilder({ page })
          .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
          .analyze();
        const blocking = results.violations
          .filter((v) => BLOCKING.has(v.impact ?? ''))
          .map((v) => ({ id: v.id, impact: v.impact, nodes: v.nodes.slice(0, 5).map((n) => n.target.join(' ')) }));
        expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
      });
    }
  }
});
