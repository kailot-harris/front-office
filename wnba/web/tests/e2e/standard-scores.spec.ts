import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * Shared standard-score UI (front-office#382, ZS-2.1): PercentileCell,
 * StandardScoreTooltip and OutlierMarker on the test-only fixture page
 * app/e2e-fixtures/standard-scores/page.e2e.tsx, served from the fixture build
 * (tests/e2e/fixture-server.mjs, second webServer in playwright.config.ts).
 *
 * Same axe rule tags and blocking impacts as a11y.spec.ts, in both color schemes.
 * The last test checks the gate: the normal export has no such page.
 */
const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;
const FIXTURE_ORIGIN = `http://127.0.0.1:${Number(process.env.E2E_FIXTURE_PORT ?? 3101)}`;
const FIXTURE_PATH = `${BASE}/e2e-fixtures/standard-scores/`;
const FIXTURE_URL = `${FIXTURE_ORIGIN}${FIXTURE_PATH}`;

test.describe('standard-score fixture', () => {
  // The fixture server only runs when playwright.config.ts manages the servers.
  test.skip(!!process.env.E2E_BASE_URL, 'E2E_BASE_URL is set: no fixture build server');

  for (const colorScheme of ['light', 'dark'] as const) {
    test(`has no serious or critical axe violations (${colorScheme})`, async ({ page }) => {
      await page.emulateMedia({ colorScheme });
      await page.goto(FIXTURE_URL, { waitUntil: 'load' });
      await expect(page.getByTestId('standard-scores-fixture')).toBeVisible();
      const results = await new AxeBuilder({ page })
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
        .analyze();
      const blocking = results.violations.filter(
        (v) => v.impact === 'serious' || v.impact === 'critical',
      );
      const report = blocking.map(
        (v) => `${v.id} (${v.impact}): ${v.nodes.length} node(s) e.g. ${v.nodes[0]?.target.join(' ')}`,
      );
      expect(report, report.join('\n')).toEqual([]);
    });
  }

  test('renders every state', async ({ page }) => {
    await page.goto(FIXTURE_URL, { waitUntil: 'load' });
    await expect(page.getByTestId('cell-ranked-up')).toHaveAttribute('data-state', 'ranked');
    await expect(page.getByTestId('cell-ranked-up-ordinal')).toContainText('99th');
    await expect(page.getByTestId('cell-ranked-down')).toHaveAttribute('data-state', 'ranked');
    await expect(page.getByTestId('cell-early-read')).toHaveAttribute('data-state', 'early_read');
    await expect(page.getByTestId('cell-early-read-early')).toHaveText('early read (31 three-point attempts)');
    for (const id of ['hidden', 'pending']) {
      const cell = page.getByTestId(`cell-${id}`);
      await expect(cell).toHaveAttribute('data-state', 'value');
      await expect(cell.getByRole('button')).toHaveCount(0);
    }
    await expect(page.getByTestId('cell-projected')).toContainText('projected');
    await expect(page.getByTestId('cell-projected').getByTestId('outlier-marker')).toHaveCount(0);
  });

  test('outlier markers carry their meaning in the accessible name', async ({ page }) => {
    await page.goto(FIXTURE_URL, { waitUntil: 'load' });
    await expect(page.getByTestId('cell-ranked-up').getByRole('img')).toHaveAccessibleName(
      'Outlier: 2.4 standard deviations above other WNBA players',
    );
    await expect(page.getByTestId('cell-ranked-down').getByRole('img')).toHaveAccessibleName(
      'Outlier: 2.2 standard deviations below other WNBA players',
    );
    const compact = page.getByTestId('cell-compact').getByTestId('outlier-marker');
    await expect(compact).toHaveAttribute('data-compact', 'true');
    await expect(compact).toHaveAccessibleName('Outlier: 2.1 standard deviations above other WNBA players');
    await expect(compact).not.toContainText('Outlier');
    await expect(page.getByTestId('standalone-marker').getByRole('img')).toHaveAccessibleName(
      'Outlier: 2.6 standard deviations below other centers',
    );
  });

  test('tooltip opens on Tab and closes on Escape', async ({ page }) => {
    await page.goto(FIXTURE_URL, { waitUntil: 'load' });
    const button = page.getByTestId('cell-ranked-up-button');
    const tip = page.getByTestId('cell-ranked-up-tooltip');
    await expect(tip).toBeHidden();
    // Focus the element just before the first cell's button, then Tab onto it.
    await page.getByTestId('fixture-table').evaluate((t) => {
      const before = document.createElement('button');
      before.textContent = 'start';
      before.dataset.testid = 'tab-start';
      t.before(before);
      before.focus();
    });
    await page.keyboard.press('Tab');
    await expect(button).toBeFocused();
    await expect(button).toHaveAttribute('aria-expanded', 'true');
    await expect(tip).toBeVisible();
    await expect(tip).toHaveAttribute('role', 'tooltip');
    await expect(button).toHaveAttribute('aria-describedby', (await tip.getAttribute('id')) ?? '');
    await expect(tip).toContainText('Higher than 99% of WNBA players (118 qualified, 2026).');
    await page.keyboard.press('Escape');
    await expect(tip).toBeHidden();
    await expect(button).toHaveAttribute('aria-expanded', 'false');
  });
});

test('the normal export has no fixture page', async ({ request }) => {
  // The main server serves out/ from a plain `next build` (or a deployment via E2E_BASE_URL).
  const res = await request.get(FIXTURE_PATH);
  expect(res.status()).toBe(404);
});
