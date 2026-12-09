import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import fs from 'fs';
import path from 'path';

/**
 * Run direction by rusher (front-office#340): the "Run direction by rusher" view on /passing
 * and the "Run direction" section of the player panel, against the static export.
 */
const WCAG_TAGS = ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'];

const index = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'rushing', 'rushing_index.json'), 'utf8')) as {
  rushers: { player_id: string; carries: number }[];
};
const TOP = index.rushers.reduce((a, b) => (b.carries > a.carries ? b : a)).player_id;

async function blockingViolations(page: import('@playwright/test').Page, include: string) {
  const results = await new AxeBuilder({ page }).include(include).withTags(WCAG_TAGS).analyze();
  return results.violations
    .filter((v) => v.impact === 'serious' || v.impact === 'critical')
    .map((v) => `${v.impact} ${v.id}: ${v.nodes.slice(0, 3).map((n) => n.target.join(' ')).join(' | ')}`);
}

test.describe('rusher run direction', () => {
  test('/passing keeps the quarterback view by default and opens the runners view', async ({ page }) => {
    await page.goto('/passing/');
    await expect(page.getByTestId('passing-view-qb')).toHaveAttribute('aria-pressed', 'true');
    await expect(page.getByTestId('runners-view')).toHaveCount(0);
    await page.getByTestId('passing-view-runners').click();
    await expect(page.getByTestId('runners-view')).toBeVisible();
    await expect(page.getByTestId('runners-limit')).toContainText('not field coordinates');
    await expect(page.getByTestId('runners-select')).toHaveValue(TOP);
    await expect(page.getByTestId('rush-lane-panel')).toHaveAttribute('data-player', TOP);
    await expect(page.getByTestId('rush-lane')).toHaveCount(7);
    await page.getByTestId('rush-stat-epa_per_carry').click();
    await expect(page.getByTestId('rush-overall')).toBeVisible();
    // Switching rusher loads that rusher's file.
    const other = index.rushers.find((r) => r.player_id !== TOP)!.player_id;
    await page.getByTestId('runners-select').selectOption(other);
    await expect(page.getByTestId('rush-lane-panel')).toHaveAttribute('data-player', other);
  });

  test('the player panel has a Run direction section', async ({ page }) => {
    await page.goto(`/players/?player=${TOP}`);
    const section = page.getByTestId('player-section-rushing');
    await expect(section).toBeVisible();
    await expect(section.getByRole('heading', { name: 'Run direction' })).toBeVisible();
    await expect(section.getByTestId('rush-lane')).toHaveCount(7);
    await expect(section).toContainText('not field coordinates');
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    test(`axe (${colorScheme}): /passing runners view has no serious or critical violations`, async ({ page }) => {
      await page.emulateMedia({ colorScheme });
      await page.goto('/passing/', { waitUntil: 'networkidle' });
      await page.getByTestId('passing-view-runners').click();
      await expect(page.getByTestId('rush-lane')).toHaveCount(7);
      await page.getByTestId('rush-stat-yards_per_carry').click();
      await page.getByTestId('rush-lane').nth(3).click();
      await expect(page.getByTestId('rush-lane-detail')).toBeVisible();
      expect(await blockingViolations(page, '[data-testid="runners-view"]')).toEqual([]);
    });

    test(`axe (${colorScheme}): player panel run direction section has no serious or critical violations`, async ({ page }) => {
      await page.emulateMedia({ colorScheme });
      await page.goto(`/players/?player=${TOP}`, { waitUntil: 'networkidle' });
      await expect(page.getByTestId('player-section-rushing').getByTestId('rush-lane')).toHaveCount(7);
      expect(await blockingViolations(page, '[data-testid="player-section-rushing"]')).toEqual([]);
    });
  }
});
