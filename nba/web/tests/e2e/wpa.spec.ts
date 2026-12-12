/**
 * Season win probability added (front-office#343, WP-1) on the built export: the
 * Players-hub section and the player-panel section, the "on-floor, shared" label,
 * the owner's early-read / withheld display, links to game detail, no causal wording,
 * and axe (WCAG 2.2 AA, serious or critical) in light and dark with the section's
 * methodology open and with a player panel open.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';
import { DEEP_LINK_TEST_TIMEOUT_MS, gotoPlayerDeepLink } from './playerDeepLink';

const dataFile = (f: string) => JSON.parse(readFileSync(path.join(__dirname, '..', '..', 'public', 'data', f), 'utf8'));
const wpa = dataFile('player_wpa.json') as { players: { player_id: string; sample_count: number | null; top_games: unknown[] }[] };
const meth = dataFile('wpa_methodology.json') as { minimums: { ranked: number | null; early_read: number | null } };
const shownMin = meth.minimums.ranked ?? meth.minimums.early_read;
const shown = shownMin === null ? undefined : wpa.players.find((p) => (p.sample_count ?? 0) >= shownMin && p.top_games.length > 0);
const withheld = wpa.players.find((p) => shownMin === null || (p.sample_count ?? 0) < shownMin);
const CAUSAL = /\b(caused|causes|won the game for)\b/i;
const BLOCKING = new Set(['serious', 'critical']);

async function axeBlocking(page: Page) {
  const results = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
  return results.violations
    .filter((v) => BLOCKING.has(v.impact ?? ''))
    .map((v) => ({ id: v.id, nodes: v.nodes.slice(0, 5).map((n) => n.target.join(' ')) }));
}

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('season win probability added', () => {
  test('the Players hub shows the WPA section with labelled parts and tiers', async ({ page }) => {
    await page.goto('/players', { waitUntil: 'networkidle' });
    const section = page.getByTestId('wpa-season');
    await expect(section).toBeVisible();
    await expect(section.getByRole('columnheader', { name: 'Defense (on-floor, shared)' })).toBeVisible();
    await expect(section.getByTestId('wpa-tier-note')).toContainText('split-half');
    if (shown) {
      await expect(section.getByTestId('wpa-row').first()).toBeVisible();
      await expect(section.locator('a[href*="matchups"][href*="game="]').first()).toBeVisible();
    }
    expect(await section.innerText()).not.toMatch(CAUSAL);
  });

  test('the player panel shows the season total, parts, neutral value and biggest games', async ({ page }) => {
    test.setTimeout(DEEP_LINK_TEST_TIMEOUT_MS);
    test.skip(!shown, 'no player reaches a shown tier this season');
    await gotoPlayerDeepLink(page, `/players?player=${shown!.player_id}`);
    const sec = page.getByTestId('detail-panel').getByTestId('player-section-wpa');
    await expect(sec).toBeVisible();
    await expect(sec).toContainText('while on the floor');
    await expect(sec).toContainText('Defense (on-floor, shared)');
    await expect(sec).toContainText('Neutral total');
    await expect(sec.getByTestId('player-wpa-games').getByRole('link').first()).toHaveAttribute('href', /\/matchups\/?\?game=\d+&section=flow$/);
    expect(await sec.innerText()).not.toMatch(CAUSAL);
  });

  test('a player below the minimum has his values withheld with the sample count', async ({ page }) => {
    test.setTimeout(DEEP_LINK_TEST_TIMEOUT_MS);
    test.skip(!withheld, 'every player reaches a shown tier');
    await gotoPlayerDeepLink(page, `/players?player=${withheld!.player_id}`);
    await expect(page.getByTestId('detail-panel').getByTestId('player-wpa-withheld').first()).toContainText('Withheld');
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    test(`axe: /players with the WPA section and a player panel open (${colorScheme})`, async ({ page }) => {
      test.setTimeout(180_000);
      await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
      if (shown) await gotoPlayerDeepLink(page, `/players?player=${shown.player_id}`);
      else await page.goto('/players', { waitUntil: 'networkidle' });
      // The panel's backdrop covers the page, so open the methodology without a click.
      await page.getByTestId('wpa-methodology').evaluate((el) => { (el as HTMLDetailsElement).open = true; });
      if (shown) await expect(page.getByTestId('player-section-wpa')).toBeVisible();
      const blocking = await axeBlocking(page);
      expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
    });
  }
});
