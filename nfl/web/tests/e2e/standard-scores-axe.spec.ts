/**
 * Shared standard-score UI (front-office#382): PercentileCell, StandardScoreTooltip and
 * OutlierMarker on the test-only fixture page app/e2e-fixtures/standard-scores/page.e2e.tsx,
 * fed by ./standard-scores.fixture.json.
 *
 * That page is built only with FO_E2E_FIXTURES=1 (scripts/run-test-suite.mjs sets it for the
 * build the e2e stage serves). Running this spec against a plain `next build` fails on the
 * first check with a pointer to that variable rather than skipping quietly.
 *
 * Same axe rule set as axe.spec.ts (WCAG 2.2 AA tags, serious or critical fails), in both
 * colour schemes.
 */
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

const FIXTURE_PATH = '/e2e-fixtures/standard-scores';
const WCAG_TAGS = ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'];

async function openFixture(page: Page) {
  await page.goto(FIXTURE_PATH, { waitUntil: 'networkidle' });
  await expect(
    page.getByTestId('ss-fixture-table'),
    'fixture page missing: build with FO_E2E_FIXTURES=1 (npm test does this)',
  ).toBeVisible();
}

async function blockingViolations(page: Page): Promise<string[]> {
  const results = await new AxeBuilder({ page }).withTags(WCAG_TAGS).analyze();
  return results.violations
    .filter((v) => v.impact === 'serious' || v.impact === 'critical')
    .map((v) => `${v.impact} ${v.id} (${v.nodes.length}): ${v.nodes.slice(0, 3).map((n) => n.target.join(' ')).join(' | ')}`);
}

for (const colorScheme of ['light', 'dark'] as const) {
  test.describe(`standard-score fixture axe (${colorScheme})`, () => {
    test.use({ colorScheme });

    test('no serious or critical violations', async ({ page }) => {
      await openFixture(page);
      expect(await blockingViolations(page), `${FIXTURE_PATH} in ${colorScheme} mode`).toEqual([]);
    });

    test('no serious or critical violations with a tooltip open', async ({ page }) => {
      // Hidden tooltips are skipped by axe, so open one: this caught <li> lines inside
      // role="tooltip" (axe listitem) before the source moved to plain spans (front-office 4e408baf).
      await openFixture(page);
      await page.getByTestId('ss-ranked-up-button').focus();
      await expect(page.getByTestId('ss-ranked-up-tooltip')).toBeVisible();
      expect(await blockingViolations(page), `${FIXTURE_PATH} in ${colorScheme} mode, tooltip open`).toEqual([]);
    });
  });
}

test.describe('standard-score fixture behaviour', () => {
  test('renders every state', async ({ page }) => {
    await openFixture(page);
    const state = (id: string) => page.getByTestId(`ss-${id}`).getAttribute('data-state');
    expect(await state('ranked-up')).toBe('ranked');
    expect(await state('ranked-down')).toBe('ranked');
    expect(await state('compact')).toBe('ranked');
    expect(await state('early-read')).toBe('early_read');
    expect(await state('hidden')).toBe('value');
    expect(await state('pending')).toBe('value');
    expect(await state('projected')).toBe('ranked');

    await expect(page.getByTestId('ss-ranked-up-ordinal')).toContainText('98th');
    await expect(page.getByTestId('ss-ranked-down-ordinal')).toContainText('3rd');
    await expect(page.getByTestId('ss-early-read-early')).toHaveText('early read (120 dropbacks)');
    await expect(page.getByTestId('ss-projected')).toContainText('projected');
    // Value-only states have no button, ordinal or marker.
    for (const id of ['hidden', 'pending']) {
      await expect(page.getByTestId(`ss-${id}-button`)).toHaveCount(0);
      await expect(page.getByTestId(`ss-${id}`).getByTestId('outlier-marker')).toHaveCount(0);
    }
    // Not an outlier at z = 0.89.
    await expect(page.getByTestId('ss-projected').getByTestId('outlier-marker')).toHaveCount(0);
  });

  test('outlier markers carry the words in their accessible name', async ({ page }) => {
    await openFixture(page);
    const up = page.getByTestId('ss-ranked-up').getByTestId('outlier-marker');
    await expect(up).toHaveAttribute('data-direction', 'above');
    await expect(up).toHaveAccessibleName('Outlier: 2.3 standard deviations above other quarterbacks');
    await expect(up).toContainText('Outlier');

    const down = page.getByTestId('ss-ranked-down').getByTestId('outlier-marker');
    await expect(down).toHaveAttribute('data-direction', 'below');
    await expect(down).toHaveAccessibleName('Outlier: 2.1 standard deviations below other quarterbacks');

    // Compact drops the visible word but keeps it in the name.
    const compact = page.getByTestId('ss-compact').getByTestId('outlier-marker');
    await expect(compact).toHaveAttribute('data-compact', 'true');
    await expect(compact).not.toContainText('Outlier');
    await expect(compact).toHaveAccessibleName('Outlier: 2.4 standard deviations above other quarterbacks');
    await expect(page.getByRole('img', { name: 'Outlier: 2.4 standard deviations above other quarterbacks' })).toBeVisible();
  });

  test('tooltip opens by keyboard (Tab) and Escape closes it', async ({ page }) => {
    await openFixture(page);
    const button = page.getByTestId('ss-ranked-up-button');
    const tip = page.getByTestId('ss-ranked-up-tooltip');
    await expect(tip).toBeHidden();

    // Tab from the element just before the first cell's button, so focus arrives by keyboard.
    await page.getByTestId('ss-row-ranked-up').getByRole('rowheader').evaluate((el) => {
      (el as HTMLElement).tabIndex = -1;
      (el as HTMLElement).focus();
    });
    await page.keyboard.press('Tab');
    await expect(button).toBeFocused();
    await expect(button).toHaveAttribute('aria-expanded', 'true');
    await expect(tip).toBeVisible();
    await expect(tip).toHaveRole('tooltip');
    await expect(tip).toContainText('Higher than 98% of quarterbacks (32 qualified, 2026).');
    await expect(tip).toContainText('z = +2.31 (standard)');
    await expect(tip).toContainText('League: 96th, z = +2.05');
    const describedBy = await button.getAttribute('aria-describedby');
    expect(describedBy).toBe(await tip.getAttribute('id'));

    await page.keyboard.press('Escape');
    await expect(tip).toBeHidden();
    await expect(button).toHaveAttribute('aria-expanded', 'false');
    await expect(button).toBeFocused();
  });
});
