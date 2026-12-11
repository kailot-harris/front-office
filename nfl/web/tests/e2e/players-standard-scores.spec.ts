/**
 * Percentiles and z-scores on /players (front-office#386), on the static export.
 *
 * - Before the launch date (ScoreViewContext SCORE_VIEW_LAUNCH, 2026-12-16): no switcher,
 *   no figure, even with a view stored by another sport's page.
 * - From the launch date (page clock set after it): the Raw / Percentile / z-score
 *   switcher; the percentile and z views show the published figures on ranked cards
 *   and "early read" on early-read cards; the choice survives a reload.
 * - axe (WCAG 2.2 AA, serious or critical fails) in the percentile and z views, light
 *   and dark, with a tooltip open.
 */
import fs from 'fs';
import path from 'path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

interface Row { percentile_position: number | null; z_position: number | null }
interface Card { key: string; leaders: Row[] }
const DATA = JSON.parse(
  fs.readFileSync(path.join(__dirname, '..', '..', 'public', 'data', 'player_leaders.json'), 'utf8'),
) as { cards: Card[]; standard_scores: { stats: Record<string, { status: string }> } };
const withStatus = (s: string) => DATA.cards.filter((c) => DATA.standard_scores.stats[c.key].status === s && c.leaders.length);
const RANKED = withStatus('ranked')[0];
const EARLY = withStatus('early_read')[0];

const BEFORE = new Date('2026-12-15T12:00:00-05:00');
const AFTER = new Date('2026-12-17T12:00:00-05:00');
const WCAG_TAGS = ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'];

async function open(page: Page, at: Date, stored?: string) {
  await page.clock.setFixedTime(at);
  if (stored) await page.addInitScript((v) => window.localStorage.setItem('fo:score-view', v), stored);
  await page.goto('/players', { waitUntil: 'networkidle' });
  await expect(page.getByTestId('league-leaders')).toBeVisible();
}

async function blockingViolations(page: Page): Promise<string[]> {
  const results = await new AxeBuilder({ page }).withTags(WCAG_TAGS).analyze();
  return results.violations
    .filter((v) => v.impact === 'serious' || v.impact === 'critical')
    .map((v) => `${v.impact} ${v.id} (${v.nodes.length}): ${v.nodes.slice(0, 3).map((n) => n.target.join(' ')).join(' | ')}`);
}

test.describe('percentiles and z-scores on /players', () => {
  test('data has a ranked and an early-read card to show', () => {
    expect(RANKED, 'a ranked card with rows').toBeTruthy();
    expect(EARLY, 'an early-read card with rows').toBeTruthy();
  });

  test('before the launch date: no switcher and no figure, even with a stored view', async ({ page }) => {
    await open(page, BEFORE, 'percentile');
    await expect(page.getByTestId('score-view-switcher')).toHaveCount(0);
    await expect(page.getByTestId('leader-percentile')).toHaveCount(0);
    await expect(page.getByTestId('leader-early-read')).toHaveCount(0);
    await expect(page.getByTestId('league-leaders').locator('a')).toHaveCount(0);
  });

  test('from the launch date: raw by default, then percentile and z views', async ({ page }) => {
    await open(page, AFTER);
    const sw = page.getByTestId('score-view-switcher');
    await expect(sw).toBeVisible();
    await expect(sw.getByRole('radio', { name: 'Raw' })).toBeChecked();
    await expect(page.getByTestId('leader-percentile')).toHaveCount(0);

    await sw.getByText('Percentile').click();
    const ranked = page.getByTestId(`leader-card-${RANKED.key}`);
    await expect(ranked.getByTestId('leader-percentile').first()).toBeVisible();
    await expect(page.getByTestId(`leader-card-${EARLY.key}`).getByTestId('leader-early-read').first()).toHaveText('early read');

    await sw.getByText('z-score').click();
    await expect(ranked.getByTestId('leader-z').first()).toHaveText(/^z [+−]\d\.\d\d$/);

    await page.reload({ waitUntil: 'networkidle' });
    await expect(page.getByTestId('score-view-switcher').getByRole('radio', { name: 'z-score' })).toBeChecked();
  });
});

for (const colorScheme of ['light', 'dark'] as const) {
  test.describe(`percentile and z views axe (${colorScheme})`, () => {
    test.use({ colorScheme });
    for (const view of ['percentile', 'z'] as const) {
      test(`${view} view has no serious or critical violations`, async ({ page }) => {
        await open(page, AFTER, view);
        const card = page.getByTestId(`leader-card-${RANKED.key}`);
        await card.scrollIntoViewIfNeeded();
        await card.hover();
        const trigger = card.getByTestId('leader-score-button').first();
        await expect(trigger).toBeVisible();
        await trigger.click();
        await expect(card.getByTestId('leader-score-tooltip').first()).toBeVisible();
        expect(await blockingViolations(page), `/players ${view} view, ${colorScheme}`).toEqual([]);
      });
    }
  });
}
