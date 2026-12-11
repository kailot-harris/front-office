import fs from 'fs';
import path from 'path';
import { expect, test, type Locator, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { percentileOrdinal } from '../../components/fo-shared/standardScores';

/**
 * Percentiles, z-scores and the outlier marker on the MLB Players page (front-office#385),
 * on the static export, in the Percentile view (stored under fo:score-view before each
 * load; score-view.spec.ts covers Raw and z-score): the projection table, the leader cards
 * (ranked, early read, hidden), the shared tooltip with axe while it is open, and the
 * methodology section. Expected figures come from the published files at run time.
 */
const DATA_DIR = path.join(__dirname, '..', '..', 'public', 'data');
const read = (f: string) => JSON.parse(fs.readFileSync(path.join(DATA_DIR, f), 'utf8'));
const PROJECTIONS = read('projections_season_players.json') as Array<Record<string, unknown>>;
const LEADERS = read('player_leaders.json');
const BLOCK = LEADERS.standard_scores;
const BLOCKING = new Set(['serious', 'critical']);
const BATTER = PROJECTIONS.find(
  (p) => p.player_type === 'Batter' && typeof p.proj_woba_percentile_position === 'number',
)!;

const playersTable = (page: Page) => page.locator('table').filter({ has: page.locator('thead th', { hasText: 'Park Factor' }) });

/** Focus a tooltip button until its tooltip shows (retried until hydration wires it). */
async function openTooltip(button: Locator, tip: Locator) {
  await expect(async () => {
    await button.evaluate((el) => (el as HTMLElement).blur());
    await button.focus();
    await expect(tip).toBeVisible({ timeout: 1_000 });
  }).toPass({ timeout: 60_000 });
}

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('Players standard scores (Percentile view)', () => {
  test.beforeEach(async ({ page }) => {
    test.setTimeout(150_000);
    // After the launch date (ScoreViewContext SCORE_VIEW_LAUNCH, 2026-12-16).
    await page.clock.setFixedTime(new Date('2026-12-17T12:00:00-05:00'));
    await page.addInitScript(() => window.localStorage.setItem('fo:score-view', 'percentile'));
    await page.goto('/players/', { waitUntil: 'networkidle' });
  });

  test('the table shows the projected wOBA percentile with the position peer group', async ({ page }) => {
    const search = page.getByPlaceholder(/search batter name/i);
    await expect(async () => {
      await search.fill('');
      await search.fill(BATTER.player_name as string);
      await expect(playersTable(page).locator('tbody tr')).toHaveCount(1, { timeout: 1_000 });
    }).toPass({ timeout: 60_000 });
    const cell = playersTable(page).locator('tbody tr').first().getByTestId('players-proj_woba');
    await expect(cell.getByTestId('players-proj_woba-ordinal')).toHaveText(
      `${percentileOrdinal(BATTER.proj_woba_percentile_position as number)} percentile`,
    );
    await expect(page.getByTestId('players-score-note')).toBeVisible();
  });

  test('leader cards: ranked K% has percentiles, early-read HR is muted, hidden AVG has none', async ({ page }) => {
    expect(BLOCK.stats.k_pct.status).toBe('ranked');
    expect(BLOCK.stats.hr.status).toBe('early_read');
    expect(BLOCK.stats.avg.status).toBe('hidden');
    const k = page.getByTestId('leader-card-k_pct');
    await k.scrollIntoViewIfNeeded();
    await expect(k.getByTestId('leader-percentile').first()).toHaveText(/^\d{1,2}(st|nd|rd|th) percentile$/);
    await expect(page.getByTestId('leader-card-hr').getByTestId('leader-early-read').first()).toBeVisible();
    await expect(page.getByTestId('leader-card-avg').getByTestId('leader-percentile')).toHaveCount(0);
    await expect(page.getByTestId('leader-percentile-note')).toBeVisible();
  });

  test('the leader tooltip names the peer group and passes axe while open', async ({ page }) => {
    const k = page.getByTestId('leader-card-k_pct');
    await k.scrollIntoViewIfNeeded();
    const button = k.getByTestId('leader-score-button').first();
    const tip = k.getByTestId('leader-score-tooltip').first();
    await openTooltip(button, tip);
    await expect(tip).toContainText(/percentile/i);
    await expect(tip).toContainText(/(infielders|outfielders|catchers and designated hitters)/);
    const results = await new AxeBuilder({ page })
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    const blocking = results.violations
      .filter((v) => BLOCKING.has(v.impact ?? ''))
      .map((v) => ({ id: v.id, nodes: v.nodes.slice(0, 5).map((n) => n.target.join(' ')) }));
    expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
  });

  test('the methodology page lists every stat with its status', async ({ page }) => {
    await page.goto('/methodology/', { waitUntil: 'networkidle' });
    const table = page.getByTestId('standard-scores-table');
    await expect(table).toBeVisible();
    await expect(table.getByTestId('standard-score-row-k_pct')).toContainText('Ranked');
    await expect(table.getByTestId('standard-score-row-hr')).toContainText('Early read');
    await expect(table.getByTestId('standard-score-row-avg')).toContainText('Hidden');
    await expect(table.getByTestId('standard-score-row-proj_woba')).toContainText('projection');
  });
});
