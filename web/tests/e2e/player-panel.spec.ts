/**
 * Shared player detail panel for MLB (front-office#285, spec decision 9): opening from the
 * Players table and from the hub pickers, a deep link ?player=<id>, closing with the button
 * and Esc (query removed, focus back on the opener), browser Back, axe with the panel open,
 * and the 375px full-height sheet.
 *
 * Player ids come from the published payloads at run time, so the spec follows the data.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

const dataFile = (f: string) => JSON.parse(readFileSync(path.join(__dirname, '..', '..', 'public', 'data', f), 'utf8'));

const projections = dataFile('projections_season_players.json') as {
  player_id: string;
  player_name: string;
  team: string;
}[];
const dnaIds = new Set((dataFile('player_dna_profiles.json') as { profiles: { playerId: string }[] }).profiles.map((p) => p.playerId));
const clutchIds = new Set(
  (dataFile('clutch_leverage_metrics.json') as { profiles: { playerId: string }[] }).profiles.map((p) => p.playerId),
);
const spatialIds = new Set((dataFile('spatial_index.json') as { player_id: string }[]).map((s) => s.player_id));

/** A player on one club with every section, and one with no play style profile (that section is left out). */
const fullPlayer =
  projections.find(
    (p) => p.team !== 'MLB' && dnaIds.has(p.player_id) && clutchIds.has(p.player_id) && spatialIds.has(p.player_id),
  ) ?? projections[0];
const noDnaPlayer = projections.find((p) => !dnaIds.has(p.player_id));

const panel = (page: Page) => page.getByTestId('detail-panel');

/**
 * Waits until the panel has loaded this player, so the assertions after it
 * check content rather than race the load. A deep link opens the panel only
 * after hydration, and the panel then fetches and joins every player file
 * (loadPlayerPayloads); on a busy CI runner that can take longer than the
 * 5 s an expect() polls. The panel body is rendered with data-player-id only
 * once the player is built, so it is the panel's own ready signal. waitFor()
 * is bounded by the test timeout, like a navigation.
 */
async function waitForPlayerPanel(page: Page, playerId: string): Promise<void> {
  await panel(page).locator(`[data-testid="player-panel"][data-player-id="${playerId}"]`).waitFor();
}
const playerParam = (page: Page) => new URL(page.url()).searchParams.get('player');
const tableOpener = (page: Page) => page.getByTestId('players-row').first().locator('[data-player-open]').first();

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('player detail panel', () => {
  test('a Players table name opens the panel; the close button and Esc close it and return focus', async ({ page }) => {
    await page.goto('/players/', { waitUntil: 'networkidle' });
    const opener = tableOpener(page);
    await expect(opener).toBeVisible();
    const id = await opener.getAttribute('data-player-open');

    await opener.click();
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'player');
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    expect(playerParam(page)).toBe(id);
    await expect(panel(page).getByTestId('player-panel')).toBeVisible();
    await expect(panel(page).getByTestId('player-section-rating')).toBeVisible();

    await expect
      .poll(async () => {
        const b = await panel(page).boundingBox();
        return b ? Math.round(b.width) : null;
      })
      .toBe(480);

    await page.getByTestId('detail-panel-close').click();
    await expect(panel(page)).toHaveCount(0);
    expect(playerParam(page)).toBeNull();
    await expect(opener).toBeFocused();

    await opener.click();
    await expect(panel(page)).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(panel(page)).toHaveCount(0);
    expect(playerParam(page)).toBeNull();
    await expect(opener).toBeFocused();
  });

  test('the Players table spray chart / strike zone button opens the panel at the spatial section', async ({ page }) => {
    await page.goto('/players/', { waitUntil: 'networkidle' });
    const row = page.getByTestId('players-row').first();
    const id = await row.getAttribute('data-player-id');
    await row.getByRole('button', { name: /^(Spray chart|Strike zone) for / }).click();
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    await expect(panel(page).getByTestId('player-section-spatial')).toBeVisible();
  });

  test('a hub picker opens the panel instead of an inline card', async ({ page }) => {
    for (const route of ['/player-dna/', '/clutch/']) {
      await page.goto(route, { waitUntil: 'networkidle' });
      // No player card on load: the page shows the picker and the league chart only.
      await expect(panel(page)).toHaveCount(0);
      const picker = page.locator('[data-testid$="-roster-item"] button[data-player-open]').first();
      const id = await picker.getAttribute('data-player-open');
      await picker.click();
      await expect(panel(page)).toBeVisible();
      await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
      expect(playerParam(page)).toBe(id);
      await expect(panel(page).getByTestId('player-panel')).toBeVisible();
      await page.keyboard.press('Escape');
      await expect(panel(page)).toHaveCount(0);
      await expect(picker).toBeFocused();
    }
  });

  test('a deep link ?player=<id> opens the panel on load, with every section and the team page link', async ({ page }) => {
    await page.goto(`/players/?player=${fullPlayer.player_id}`, { waitUntil: 'networkidle' });
    await waitForPlayerPanel(page, fullPlayer.player_id);
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', fullPlayer.player_id);
    await expect(panel(page).getByRole('heading', { level: 2 })).toHaveText(fullPlayer.player_name);
    for (const s of ['rating', 'dna', 'clutch', 'spatial']) {
      await expect(panel(page).getByTestId(`player-section-${s}`)).toBeVisible();
    }
    const teamLink = panel(page).getByTestId('player-team-link').getByRole('link');
    await expect(teamLink).toHaveAttribute('href', new RegExp(`/teams/${fullPlayer.team}/?$`));
    await expect(teamLink).toHaveAttribute('data-team-link', /.*/);
    expect(await panel(page).locator('a a, a button, button a, button button').count()).toBe(0);
  });

  test('a player with no play style profile gets the panel without that section', async ({ page }) => {
    test.skip(!noDnaPlayer, 'every player has a play style profile');
    await page.goto(`/players/?player=${noDnaPlayer!.player_id}`, { waitUntil: 'networkidle' });
    await waitForPlayerPanel(page, noDnaPlayer!.player_id);
    await expect(panel(page).getByTestId('player-section-rating')).toBeVisible();
    await expect(panel(page).getByTestId('player-section-dna')).toHaveCount(0);
  });

  test('the name of a similar player inside the panel opens that player', async ({ page }) => {
    await page.goto(`/players/?player=${fullPlayer.player_id}`, { waitUntil: 'networkidle' });
    const peer = panel(page).getByTestId('player-peers').locator('[data-player-open]').first();
    const id = await peer.getAttribute('data-player-open');
    await peer.click();
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    expect(playerParam(page)).toBe(id);
  });

  test('a team roster name opens the panel in place', async ({ page }) => {
    await page.goto(`/teams/${fullPlayer.team}/`, { waitUntil: 'networkidle' });
    const opener = page.getByTestId('team-roster-player').first().locator('[data-player-open]');
    const id = await opener.getAttribute('data-player-open');
    await opener.click();
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    expect(new URL(page.url()).pathname).toMatch(/\/teams\//);
  });

  test('browser Back closes the panel and removes the query', async ({ page }) => {
    await page.goto('/players/', { waitUntil: 'networkidle' });
    await tableOpener(page).click();
    await expect(panel(page)).toBeVisible();
    expect(playerParam(page)).not.toBeNull();

    await page.goBack();
    await expect(panel(page)).toHaveCount(0);
    expect(playerParam(page)).toBeNull();
    expect(new URL(page.url()).pathname.replace(/\/$/, '')).toMatch(/\/players$/);
  });

  test('axe finds no serious or critical violations with the panel open', async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(`/players/?player=${fullPlayer.player_id}`, { waitUntil: 'networkidle' });
    await waitForPlayerPanel(page, fullPlayer.player_id);
    await expect(panel(page).getByTestId('player-panel')).toBeVisible();
    await expect(panel(page).getByTestId('player-section-spatial').locator('svg').first()).toBeVisible();

    const results = await new AxeBuilder({ page })
      .include('[data-testid="detail-panel"]')
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    const blocking = results.violations
      .filter((v) => v.impact === 'serious' || v.impact === 'critical')
      .map(
        (v) =>
          `${v.id} (${v.impact}): ${v.nodes
            .map((n) => `${n.target.join(' ')} :: ${n.html} :: ${n.failureSummary ?? ''}`)
            .join('; ')}`,
      );
    expect(blocking).toEqual([]);
  });

  test('on a 375px viewport the panel is a full-height sheet with no horizontal overflow', async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 812 });
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(`/players/?player=${fullPlayer.player_id}`, { waitUntil: 'networkidle' });
    await waitForPlayerPanel(page, fullPlayer.player_id);
    await expect(panel(page).getByTestId('player-panel')).toBeVisible();
    await expect(panel(page).getByTestId('player-section-spatial').locator('svg').first()).toBeVisible();
    await expect
      .poll(async () => {
        const b = await panel(page).boundingBox();
        return b ? [Math.round(b.x), Math.round(b.y), Math.round(b.width), Math.round(b.height)] : null;
      })
      .toEqual([0, 0, 375, 812]);
    const overflow = await panel(page).evaluate((el) => el.scrollWidth - el.clientWidth);
    expect(overflow).toBeLessThanOrEqual(1);
    // No descendant pokes out past the sheet's right edge either.
    const widest = await panel(page).evaluate((el) => {
      const right = el.getBoundingClientRect().right;
      let worst = 0;
      el.querySelectorAll('*').forEach((n) => {
        const r = (n as HTMLElement).getBoundingClientRect();
        if (r.width > 0 && getComputedStyle(n as HTMLElement).position !== 'fixed') {
          let p = (n as HTMLElement).parentElement;
          let clipped = false;
          while (p && p !== el) {
            const ox = getComputedStyle(p).overflowX;
            if (ox === 'auto' || ox === 'scroll' || ox === 'hidden') {
              clipped = true;
              break;
            }
            p = p.parentElement;
          }
          if (!clipped) worst = Math.max(worst, r.right - right);
        }
      });
      return worst;
    });
    expect(widest).toBeLessThanOrEqual(1);
  });
});
