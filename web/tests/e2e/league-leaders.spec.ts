/**
 * League leaders panel on /players (NBA_analytics#254), on the static export.
 * Cards grouped, top 3 expanding to top 10, the position filter, a through date
 * (or no date corner) and noise notes per card, the RAPM reliability rule (#451), "Not enough games yet" for empty cards, and no link
 * to the methodology page (that page is built later, in #258).
 */
import fs from 'fs';
import path from 'path';
import { expect, test } from '@playwright/test';
import { DEEP_LINK_TEST_TIMEOUT_MS, PANEL_LOAD_TIMEOUT_MS } from './playerDeepLink';

const DATA = JSON.parse(fs.readFileSync(path.join(__dirname, '..', '..', 'public', 'data', 'player_leaders.json'), 'utf8'));

/** Mirror of leaderCardReliability (lib/standardScoreDisplay.ts) for the RAPM cards. */
function rapmState(c: { key: string; kind: string; reliability_status?: string | null }): string | null {
  if (c.kind !== 'rapm' && !c.reliability_status) return null;
  const s = [c.reliability_status ?? null, DATA.standard_scores?.stats?.[c.key]?.status ?? null].filter((x) => x !== null);
  if (!s.length) return 'hidden';
  if (s.every((x) => x === 'ranked')) return 'ranked';
  if (s.every((x) => x === 'ranked' || x === 'early_read')) return 'early_read';
  return 'hidden';
}

test.describe('league leaders panel', () => {
  test.beforeEach(async ({ page }) => {
    await page.goto('/players', { waitUntil: 'networkidle' });
  });

  test('sits at the top of /players with every group and card', async ({ page }) => {
    const panel = page.getByTestId('league-leaders');
    await expect(panel).toBeVisible();
    await expect(panel.getByRole('heading', { name: /League Leaders/ })).toBeVisible();
    for (const g of DATA.groups) await expect(page.getByTestId(`leader-group-${g.key}`)).toBeVisible();
    await expect(page.locator('[data-testid^="leader-card-"]')).toHaveCount(DATA.cards.length);
  });

  test('top 3 expands to top 10, and the position filter applies to every card', async ({ page }) => {
    const pts = page.getByTestId('leader-card-pts');
    await expect(pts.getByTestId('leader-row')).toHaveCount(3);
    await pts.getByRole('button', { name: /Show top 10/ }).click();
    await expect(pts.getByTestId('leader-row')).toHaveCount(10);
    await page.getByTestId('leader-filter-C').click();
    const reb = DATA.cards.find((c: { key: string }) => c.key === 'reb');
    await expect(page.getByTestId('leader-card-reb').getByTestId('leader-row').first()).toContainText(reb.leaders.C[0].player);
  });

  test('through dates, noise notes and empty cards; no date ever "unavailable"', async ({ page }) => {
    for (const c of DATA.cards) {
      const el = page.getByTestId(`leader-card-${c.key}`);
      if (c.through_date) await expect(el.getByTestId('leader-through')).toHaveText(`Through ${c.through_date}`);
      else await expect(el.getByTestId('leader-through')).toHaveCount(0);
      const hidden = rapmState(c) === 'hidden';
      await expect(el.getByTestId('leader-noise-note')).toHaveCount(c.noise_note && !hidden ? 1 : 0);
      if (c.status === 'not_enough_games' && !hidden) await expect(el.getByTestId('leader-empty')).toContainText('Not enough games yet');
    }
    await expect(page.getByTestId('league-leaders')).not.toContainText('unavailable');
  });

  test('RAPM cards follow the reliability rule (front-office#451)', async ({ page }) => {
    for (const c of DATA.cards.filter((x: { kind: string }) => x.kind === 'rapm')) {
      const el = page.getByTestId(`leader-card-${c.key}`);
      const state = rapmState(c);
      if (state === 'ranked') continue;
      await expect(el.getByTestId('leader-reliability-note')).toBeVisible();
      if (state === 'hidden') {
        await expect(el.getByTestId('leader-row')).toHaveCount(0);
        await expect(el.getByTestId('leader-hidden')).toBeVisible();
      } else {
        await expect(el.getByTestId('leader-row').first()).toBeVisible();
        for (const r of await el.getByTestId('leader-rank').allTextContents()) expect(r).toBe('–unranked');
        await expect(el.getByTestId('leader-early-read').first()).toContainText('early read');
      }
    }
  });

  test('/players/?window=9#leaders lands on the panel with Last 9 pressed; All season clears the URL', async ({ page }) => {
    test.skip(!DATA.windows?.length, 'schema-1 file: no game windows');
    await page.goto('/players/?window=9#leaders', { waitUntil: 'networkidle' });
    const panel = page.locator('#leaders');
    await expect(panel).toBeInViewport();
    await expect(page.getByTestId('leader-window-9')).toHaveAttribute('aria-pressed', 'true');
    await expect(page.getByTestId('leader-card-pts').getByTestId('leader-window-subtitle')).toContainText('Last 9 games');
    await expect(page.getByTestId('leader-card-ft_pct').getByTestId('leader-season-only')).toHaveText('All season only');
    if (DATA.methods?.windows) {
      await expect(page.getByTestId('leader-card-pts').getByTestId('leader-window-qualifying')).toHaveText(
        `Qualifying: 9+ games, ${DATA.methods.windows.min_minutes_per_game}+ minutes a game over the last 9 and a game in the last ${DATA.methods.windows.active_days} days`,
      );
    }
    await page.getByTestId('leader-window-season').click();
    await expect(page.getByTestId('leader-window-season')).toHaveAttribute('aria-pressed', 'true');
    await expect(page).not.toHaveURL(/window=/);
    await page.getByTestId('leader-window-18').click();
    await expect(page).toHaveURL(/[?&]window=18/);
  });

  test('links from the methods note to the methodology page', async ({ page }) => {
    const methods = page.getByTestId('leader-methods');
    await methods.locator('summary').click();
    const link = methods.getByRole('link', { name: /Full methodology/ });
    await expect(link).toBeVisible();
    await link.click();
    await expect(page).toHaveURL(/\/players\/leaders\/methodology\/?$/);
    await expect(page.locator('h1')).toContainText('League Leaders Methodology');
  });
});

// NBA_analytics#634: the export is server-rendered, so a reader can open the note before
// the page's scripts run. Holding the scripts makes that order happen every time.
test('a methods note opened before the page is interactive stays open', async ({ page }) => {
  test.setTimeout(DEEP_LINK_TEST_TIMEOUT_MS);
  let release!: () => void;
  const held = new Promise<void>((resolve) => (release = resolve));
  await page.route('**/_next/static/**/*.js', async (route) => {
    await held;
    await route.continue();
  });
  await page.goto('/players', { waitUntil: 'domcontentloaded' });
  const methods = page.getByTestId('leader-methods');
  await methods.locator('summary').click();
  const link = methods.getByRole('link', { name: /Full methodology/ });
  await expect(link).toBeVisible();
  release();
  await page.waitForLoadState('networkidle');
  // A filter that answers shows the panel is interactive, so any swap has happened.
  await expect(async () => {
    await page.getByTestId('leader-filter-C').click();
    await expect(page.getByTestId('leader-filter-C')).toHaveAttribute('aria-pressed', 'true', { timeout: 1_000 });
  }).toPass({ timeout: PANEL_LOAD_TIMEOUT_MS });
  await expect(link).toBeVisible();
});
