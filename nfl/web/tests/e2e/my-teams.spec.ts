import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

/**
 * My Teams in the NFL app (front-office#314, MT-3; shared pieces from #312).
 *
 * - The team page has the shared follow button; following saves `fo-teams` and the
 *   button reads "Following".
 * - With `fo-teams` already holding an NFL team, the team page shows it followed and the
 *   standings table marks that team's row with the star.
 * - A visitor who follows no teams sees no mark anywhere on the standings page.
 * - axe finds no serious or critical violation on the team page and standings, with a
 *   followed team, in light and dark.
 */
const TEAM = 'KC';
const TEAM_NAME = 'Kansas City Chiefs';
const FOLLOW_KC = JSON.stringify({ v: 1, teams: [{ sport: 'nfl', team: TEAM }] });

async function followBeforeLoad(page: Page, value = FOLLOW_KC) {
  await page.addInitScript((v) => window.localStorage.setItem('fo-teams', v), value);
}

test.describe('My Teams', () => {
  test('team page: follow button toggles and saves fo-teams', async ({ page }) => {
    await page.goto(`/teams/${TEAM}/`);
    const button = page.getByRole('button', { name: `Follow ${TEAM_NAME}` });
    await expect(button).toBeVisible();
    await expect(button).toHaveAttribute('aria-pressed', 'false');
    await button.click();
    const following = page.getByRole('button', { name: 'Following' });
    await expect(following).toHaveAttribute('aria-pressed', 'true');
    const stored = await page.evaluate(() => window.localStorage.getItem('fo-teams'));
    expect(JSON.parse(stored ?? 'null')).toEqual({ v: 1, teams: [{ sport: 'nfl', team: TEAM }] });
    await following.click();
    await expect(page.getByRole('button', { name: `Follow ${TEAM_NAME}` })).toHaveAttribute('aria-pressed', 'false');
  });

  test('a followed team is marked on its team page and in the standings table', async ({ page }) => {
    await followBeforeLoad(page);
    await page.goto(`/teams/${TEAM}/`);
    await expect(page.getByRole('button', { name: 'Following' })).toHaveAttribute('aria-pressed', 'true');

    await page.goto('/?view=table');
    const row = page.locator('table tbody tr[data-followed="true"]');
    await expect(row).toHaveCount(1);
    await expect(row).toHaveClass(/fo-followed/);
    await expect(row.locator(`a[data-team-link="${TEAM}"]`)).toBeVisible();
    await expect(row.getByTestId('followed-mark')).toContainText('Followed');
    // Only the followed team is marked.
    await expect(page.locator('table tbody tr:not([data-followed])').first()).toBeVisible();
  });

  test('a followed team is listed first in a team picker', async ({ page }) => {
    await followBeforeLoad(page);
    await page.goto('/players');
    const select = page.getByRole('combobox', { name: 'Filter by team' });
    await expect(select.locator('optgroup[label="Your teams"] option')).toHaveText([TEAM]);
  });

  test('no followed teams: no mark, class or option group on standings and pickers', async ({ page }) => {
    for (const route of ['/?view=table', '/teams', '/momentum', '/players']) {
      await page.goto(route, { waitUntil: 'networkidle' });
      await expect(page.locator('.fo-followed, [data-followed], [data-testid="followed-mark"], optgroup'), route).toHaveCount(0);
    }
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    test.describe(`axe with a followed team (${colorScheme})`, () => {
      test.use({ colorScheme });
      for (const route of [`/teams/${TEAM}/`, '/?view=table']) {
        test(`${route} has no serious or critical violations`, async ({ page }) => {
          await followBeforeLoad(page);
          await page.goto(route, { waitUntil: 'networkidle' });
          await expect(page.locator('[data-followed="true"], [aria-pressed="true"]').first()).toBeVisible();
          const results = await new AxeBuilder({ page })
            .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
            .analyze();
          const blocking = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
          const summary = blocking.map(
            (v) => `${v.impact} ${v.id} (${v.nodes.length}): ${v.nodes.slice(0, 3).map((n) => n.target.join(' ')).join(' | ')}`,
          );
          expect(summary, `${route} in ${colorScheme} mode`).toEqual([]);
        });
      }
    });
  }
});
