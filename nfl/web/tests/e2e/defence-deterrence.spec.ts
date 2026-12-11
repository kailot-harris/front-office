import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * Defence deterrence and contest (front-office#339, groupings #358): the "Against each defence" view on
 * /passing and the "Against this defence" section on team pages, against the static export.
 */
const WCAG_TAGS = ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'];

async function blockingViolations(page: import('@playwright/test').Page, include: string) {
  const results = await new AxeBuilder({ page }).include(include).withTags(WCAG_TAGS).analyze();
  return results.violations
    .filter((v) => v.impact === 'serious' || v.impact === 'critical')
    .map((v) => `${v.impact} ${v.id}: ${v.nodes.slice(0, 3).map((n) => n.target.join(' ')).join(' | ')}`);
}

test.describe('defense deterrence', () => {
  test('/passing keeps the quarterback view by default and opens the defense view', async ({ page }) => {
    await page.goto('/passing/');
    await expect(page.getByTestId('passing-view-qb')).toHaveAttribute('aria-pressed', 'true');
    await expect(page.getByTestId('deterrence-view')).toHaveCount(0);
    await page.getByTestId('passing-view-defence').click();
    await expect(page.getByTestId('deterrence-view')).toBeVisible();
    // Each family opens on its published default grouping (#358); grid and lanes are the detail view.
    const passDefault = page.getByTestId('deterrence-views-pass').locator('[aria-pressed="true"]');
    await expect(passDefault).toHaveCount(1);
    await page.getByTestId('deterrence-view-pass_grid').click();
    await page.getByTestId('deterrence-view-run_lanes').click();
    await expect(page.getByTestId('deterrence-pass-cell')).toHaveCount(6);
    await expect(page.getByTestId('deterrence-run-lane')).toHaveCount(7);
    await page.getByTestId('deterrence-view-pass_direction').click();
    await expect(page.getByTestId('deterrence-group-cell')).toHaveCount(3);
    await expect(page.getByTestId('deterrence-pooled-pass')).toBeVisible();
    await expect(page.getByTestId('deterrence-pass-sentence')).toContainText(/against this defense|reliable enough sample/);
    await expect(page.getByTestId('deterrence-limits')).toContainText('not field coordinates');
    // Switching defence redraws the panel for that team.
    await page.getByTestId('deterrence-team-select').selectOption('KC');
    await expect(page.getByTestId('deterrence-panel')).toHaveAttribute('data-team', 'KC');
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    test(`axe (${colorScheme}): /passing defense view has no serious or critical violations`, async ({ page }) => {
      await page.emulateMedia({ colorScheme });
      await page.goto('/passing/', { waitUntil: 'networkidle' });
      await page.getByTestId('passing-view-defence').click();
      await expect(page.getByTestId('deterrence-view')).toBeVisible();
      // Open a detail panel too, so its table is audited; then audit the detail grid as well.
      await page.getByTestId('deterrence-view-pass_direction').click();
      await page.getByTestId('deterrence-group-cell').first().click();
      expect(await blockingViolations(page, '[data-testid="deterrence-view"]')).toEqual([]);
      await page.getByTestId('deterrence-view-pass_grid').click();
      await page.getByTestId('deterrence-pass-cell').first().click();
      expect(await blockingViolations(page, '[data-testid="deterrence-view"]')).toEqual([]);
    });

    test(`axe (${colorScheme}): team page defense section has no serious or critical violations`, async ({ page }) => {
      await page.emulateMedia({ colorScheme });
      await page.goto('/teams/KC/', { waitUntil: 'networkidle' });
      await expect(page.getByTestId('team-section-defence')).toBeVisible();
      expect(await blockingViolations(page, '[data-testid="team-section-defence"]')).toEqual([]);
    });
  }

  test('team page shows the defense section for its own team', async ({ page }) => {
    await page.goto('/teams/BUF/');
    const section = page.getByTestId('team-section-defence');
    await expect(section).toBeVisible();
    await expect(section.getByRole('heading', { name: 'Against this defense' })).toBeVisible();
    await expect(section.getByTestId('deterrence-panel')).toHaveAttribute('data-team', 'BUF');
    await section.getByTestId('deterrence-view-pass_grid').click();
    await section.getByTestId('deterrence-view-run_lanes').click();
    await expect(section.getByTestId('deterrence-pass-cell')).toHaveCount(6);
    await expect(section.getByTestId('deterrence-run-lane')).toHaveCount(7);
    await section.getByTestId('deterrence-run-lane').first().click();
    await expect(section.getByTestId('deterrence-detail')).toBeVisible();
    await expect(section.getByTestId('deterrence-detail')).toContainText('z-score');
  });

  test('methodology groupings table only counts games for figures that are shown', async ({ page }) => {
    await page.goto('/methodology/');
    const rows = page.getByTestId('deterrence-groupings-table').locator('tbody tr');
    await expect(rows).toHaveCount(6);
    for (const row of await rows.all()) {
      const cells = (await row.locator('td').allInnerTexts()).map((t) => t.trim());
      const [ranked, early, , toHalf, toRanked] = cells.slice(1);
      if (Number(ranked) + Number(early) === 0) expect(toHalf, await row.getAttribute('data-view') ?? '').toBe('—');
      if (Number(ranked) === 0) expect(toRanked, await row.getAttribute('data-view') ?? '').toBe('—');
    }
  });
});
