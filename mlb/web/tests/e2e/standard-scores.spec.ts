import { test, expect, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * Shared standard-score UI (front-office#382, ZS-2.1): PercentileCell,
 * StandardScoreTooltip and OutlierMarker on the test-only fixture page
 * app/e2e-fixtures/standard-scores/page.e2e.tsx (data: standard-scores.fixture.json).
 *
 * That page is never in the static export; playwright.config.ts serves it from a
 * `next dev` server with FO_E2E_FIXTURES=1 and sets E2E_FIXTURE_BASE_URL. With
 * E2E_BASE_URL (an outside server) and no fixture server, this spec is skipped.
 *
 * Axe: same tags and the same serious/critical filter as a11y.spec.ts. The light and
 * dark projects in playwright.config.ts run the axe checks in each colour scheme; the
 * behaviour checks do not depend on the scheme, so they run in the light project only.
 */
const FIXTURE_BASE = process.env.E2E_FIXTURE_BASE_URL;
const PAGE = `${FIXTURE_BASE}/e2e-fixtures/standard-scores/`;

async function blockingViolations(page: Page) {
  const results = await new AxeBuilder({ page })
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
    .analyze();
  return results.violations
    .filter((v) => v.impact === 'serious' || v.impact === 'critical')
    .map((v) => ({
      id: v.id,
      impact: v.impact,
      nodes: v.nodes.slice(0, 5).map((n) => `${n.target.join(' ')} :: ${n.failureSummary?.split('\n').slice(0, 2).join(' ')}`),
      count: v.nodes.length,
    }));
}

test.describe('standard-score UI fixture', () => {
  test.skip(!FIXTURE_BASE, 'no fixture server (E2E_FIXTURE_BASE_URL unset)');

  test('has no serious or critical axe violations, tooltip closed and open', async ({ page }) => {
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(PAGE, { waitUntil: 'load' });
    await expect(page.getByTestId('ss-fixture')).toBeVisible();

    const closed = await blockingViolations(page);
    expect(closed, JSON.stringify(closed, null, 2)).toEqual([]);

    await page.getByTestId('ss-fixture-start').focus();
    await page.keyboard.press('Tab');
    await expect(page.getByTestId('cell-ranked-up-tooltip')).toBeVisible();
    const open = await blockingViolations(page);
    expect(open, JSON.stringify(open, null, 2)).toEqual([]);
  });

  test.describe('behaviour', () => {
    test.skip(({ colorScheme }) => colorScheme === 'dark', 'scheme-independent; runs in the light project');

    test('renders each state without page errors', async ({ page }) => {
      const errors: string[] = [];
      page.on('pageerror', (e) => errors.push(e.message));
      await page.goto(PAGE, { waitUntil: 'load' });
      await expect(page.getByTestId('cell-ranked-up')).toBeVisible();
      // Hydration mismatches surface as page errors after load.
      await page.waitForTimeout(1_000);
      expect(errors).toEqual([]);
      await expect(page.getByTestId('cell-ranked-up')).toHaveAttribute('data-state', 'ranked');
      await expect(page.getByTestId('cell-ranked-up-ordinal')).toContainText('99th');
      await expect(page.getByTestId('cell-ranked-down-ordinal')).toContainText('2nd');
      await expect(page.getByTestId('cell-early-read')).toHaveAttribute('data-state', 'early_read');
      await expect(page.getByTestId('cell-early-read-early')).toContainText('early read');
      for (const id of ['hidden', 'pending']) {
        const cell = page.getByTestId(`cell-${id}`);
        await expect(cell).toHaveAttribute('data-state', 'value');
        await expect(cell.getByRole('button')).toHaveCount(0);
      }
      await expect(page.getByTestId('cell-projected')).toContainText('projected');
      await expect(page.getByTestId('cell-projected').getByTestId('outlier-marker')).toHaveCount(0);

      const compact = page.getByTestId('cell-compact').getByTestId('outlier-marker');
      await expect(compact).toHaveAttribute('data-compact', 'true');
      await expect(compact).not.toContainText('Outlier');
    });

    test('outlier markers carry their words in the accessible name', async ({ page }) => {
      await page.goto(PAGE, { waitUntil: 'load' });
      await expect(page.getByTestId('cell-ranked-up').getByRole('img')).toHaveAccessibleName(
        'Outlier: 2.3 standard deviations above other shortstops',
      );
      await expect(page.getByTestId('cell-ranked-down').getByRole('img')).toHaveAccessibleName(
        'Outlier: 2.1 standard deviations below other shortstops',
      );
      // Compact drops the visible word, never the name.
      await expect(page.getByTestId('cell-compact').getByRole('img')).toHaveAccessibleName(
        'Outlier: 2.3 standard deviations above other shortstops',
      );
      await expect(page.getByTestId('standalone-marker').getByRole('img')).toHaveAccessibleName(
        'Outlier: 2.4 standard deviations below other catchers',
      );
    });

    test('Tab opens the tooltip and Escape closes it', async ({ page }) => {
      await page.goto(PAGE, { waitUntil: 'load' });
      const button = page.getByTestId('cell-ranked-up-button');
      const tip = page.getByTestId('cell-ranked-up-tooltip');
      await expect(tip).toBeHidden();

      // Start just before the table, then Tab to the first cell's button.
      await page.getByTestId('ss-fixture-start').focus();
      await page.keyboard.press('Tab');
      await expect(button).toBeFocused();
      await expect(button).toHaveAttribute('aria-expanded', 'true');
      await expect(tip).toBeVisible();
      await expect(tip).toContainText('Higher than 99% of shortstops (32 qualified, 2026).');
      await expect(tip).toContainText('z = +2.31 (rank-based)');
      await expect(button).toHaveAttribute('aria-describedby', (await tip.getAttribute('id')) ?? '');

      await page.keyboard.press('Escape');
      await expect(tip).toBeHidden();
      await expect(button).toHaveAttribute('aria-expanded', 'false');
      await expect(button).toBeFocused();
    });

    for (const width of [360, 390, 768] as const) {
      test(`tooltip stays inside viewport at ${width}px for far-left and far-right markers (#449)`, async ({ page }) => {
        await page.setViewportSize({ width, height: 800 });
        await page.goto(PAGE, { waitUntil: 'load' });
        for (const side of ['edge-right', 'edge-left'] as const) {
          const button = page.getByTestId(`${side}-button`);
          const tip = page.getByTestId(`${side}-tooltip`);
          await button.click();
          await expect(tip).toBeVisible();
          const box = await tip.boundingBox();
          expect(box, `${side} tooltip boundingBox at ${width}px`).not.toBeNull();
          expect(box!.x).toBeGreaterThanOrEqual(8);
          expect(box!.x + box!.width).toBeLessThanOrEqual(width - 8);
          expect(box!.width).toBeLessThanOrEqual(width - 16);
          await page.keyboard.press('Escape');
          await expect(tip).toBeHidden();
        }
      });
    }
  });
});
