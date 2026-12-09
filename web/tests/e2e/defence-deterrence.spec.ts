import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * Defence deterrence and contest (front-office#339): the "Against each defence" view on
 * /passing and the "Against this defence" section on team pages, against the static export.
 */
const WCAG_TAGS = ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'];

async function blockingViolations(page: import('@playwright/test').Page, include: string) {
  const results = await new AxeBuilder({ page }).include(include).withTags(WCAG_TAGS).analyze();
  return results.violations
    .filter((v) => v.impact === 'serious' || v.impact === 'critical')
    .map((v) => `${v.impact} ${v.id}: ${v.nodes.slice(0, 3).map((n) => n.target.join(' ')).join(' | ')}`);
}

test.describe('defence deterrence', () => {
  test('/passing keeps the quarterback view by default and opens the defence view', async ({ page }) => {
    await page.goto('/passing/');
    await expect(page.getByTestId('passing-view-qb')).toHaveAttribute('aria-pressed', 'true');
    await expect(page.getByTestId('deterrence-view')).toHaveCount(0);
    await page.getByTestId('passing-view-defence').click();
    await expect(page.getByTestId('deterrence-view')).toBeVisible();
    await expect(page.getByTestId('deterrence-pass-cell')).toHaveCount(6);
    await expect(page.getByTestId('deterrence-run-lane')).toHaveCount(7);
    await expect(page.getByTestId('deterrence-pass-sentence')).toContainText(/against this defence|reliable enough sample/);
    await expect(page.getByTestId('deterrence-limits')).toContainText('not field coordinates');
    // Switching defence redraws the panel for that team.
    await page.getByTestId('deterrence-team-select').selectOption('KC');
    await expect(page.getByTestId('deterrence-panel')).toHaveAttribute('data-team', 'KC');
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    test(`axe (${colorScheme}): /passing defence view has no serious or critical violations`, async ({ page }) => {
      await page.emulateMedia({ colorScheme });
      await page.goto('/passing/', { waitUntil: 'networkidle' });
      await page.getByTestId('passing-view-defence').click();
      await expect(page.getByTestId('deterrence-view')).toBeVisible();
      // Open a detail panel too, so its table is audited.
      await page.getByTestId('deterrence-pass-cell').first().click();
      expect(await blockingViolations(page, '[data-testid="deterrence-view"]')).toEqual([]);
    });

    test(`axe (${colorScheme}): team page defence section has no serious or critical violations`, async ({ page }) => {
      await page.emulateMedia({ colorScheme });
      await page.goto('/teams/KC/', { waitUntil: 'networkidle' });
      await expect(page.getByTestId('team-section-defence')).toBeVisible();
      expect(await blockingViolations(page, '[data-testid="team-section-defence"]')).toEqual([]);
    });
  }

  test('team page shows the defence section for its own team', async ({ page }) => {
    await page.goto('/teams/BUF/');
    const section = page.getByTestId('team-section-defence');
    await expect(section).toBeVisible();
    await expect(section.getByRole('heading', { name: 'Against this defence' })).toBeVisible();
    await expect(section.getByTestId('deterrence-panel')).toHaveAttribute('data-team', 'BUF');
    await expect(section.getByTestId('deterrence-pass-cell')).toHaveCount(6);
    await expect(section.getByTestId('deterrence-run-lane')).toHaveCount(7);
    await section.getByTestId('deterrence-run-lane').first().click();
    await expect(section.getByTestId('deterrence-detail')).toBeVisible();
    await expect(section.getByTestId('deterrence-detail')).toContainText('z-score');
  });
});
