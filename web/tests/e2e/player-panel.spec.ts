/**
 * Shared player detail panel (front-office#285, spec decision 9): opening from the
 * Players table and from a hub picker, a deep link ?player=<id>, closing with the button
 * and Esc (query removed, focus back on the opener), browser Back, axe with the panel
 * open, and the 375px full-height sheet.
 *
 * Player ids come from the published projections file, so the spec follows the data.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';
import { DEEP_LINK_TEST_TIMEOUT_MS, PANEL_LOAD_TIMEOUT_MS, gotoPlayerDeepLink } from './playerDeepLink';

const dataFile = (f: string) => JSON.parse(readFileSync(path.join(__dirname, '..', '..', 'public', 'data', f), 'utf8'));

const projections = dataFile('projections_season_players.json') as { player_id: string; player_name: string; team: string }[];
const shotIds = new Set((dataFile('shots_index.json') as { player_id: string }[]).map((s) => s.player_id));

/** A player with a shot chart (every section), and one without (the shot section is left out). */
const deepLinkPlayer = projections.find((p) => shotIds.has(p.player_id)) ?? projections[0];
const noShotsPlayer = projections.find((p) => !shotIds.has(p.player_id));

const panel = (page: Page) => page.getByTestId('detail-panel');
const playerParam = (page: Page) => new URL(page.url()).searchParams.get('player');

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('player detail panel', () => {
  test('a Players table name opens the panel; the close button and Esc close it and return focus', async ({ page }) => {
    await page.goto('/players', { waitUntil: 'networkidle' });
    const opener = page.locator('table [data-player-open]').first();
    await expect(opener).toBeVisible();
    const id = await opener.getAttribute('data-player-open');

    await opener.click();
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'player');
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    expect(playerParam(page)).toBe(id);
    await expect(panel(page).getByTestId('player-panel')).toBeVisible();
    await expect(panel(page).getByTestId('player-section-rating')).toBeVisible();

    const box = await panel(page).boundingBox();
    expect(Math.round(box!.width)).toBe(480);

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

  test('a hub picker opens the panel instead of an inline card', async ({ page }) => {
    for (const route of ['/player-dna', '/clutch', '/defense']) {
      await page.goto(route, { waitUntil: 'networkidle' });
      // No player card on load: the page shows the picker and the league chart only.
      await expect(panel(page)).toHaveCount(0);
      const picker = page.locator('button[data-player-open]').first();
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

  test('a deep link ?player=<id> opens the panel on load, with the team page link', async ({ page }) => {
    test.setTimeout(DEEP_LINK_TEST_TIMEOUT_MS);
    await gotoPlayerDeepLink(page, `/players?player=${deepLinkPlayer.player_id}`);
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', deepLinkPlayer.player_id);
    await expect(panel(page).getByRole('heading', { level: 2 })).toHaveText(deepLinkPlayer.player_name);
    await expect(panel(page).getByTestId('player-section-shots')).toBeVisible();
    const teamLink = panel(page).getByTestId('player-team-link').getByRole('link');
    await expect(teamLink).toHaveAttribute('href', new RegExp(`/teams/${deepLinkPlayer.team}/?$`));
    expect(await panel(page).locator('a a, a button, button a, button button').count()).toBe(0);
  });

  test('a player with no shot chart gets the panel without that section', async ({ page }) => {
    test.setTimeout(DEEP_LINK_TEST_TIMEOUT_MS);
    test.skip(!noShotsPlayer, 'every player has a shot file');
    await gotoPlayerDeepLink(page, `/players?player=${noShotsPlayer!.player_id}`);
    await expect(panel(page).getByTestId('player-section-rating')).toBeVisible();
    await expect(panel(page).getByTestId('player-section-shots')).toHaveCount(0);
  });

  test('a team roster name opens the panel in place', async ({ page }) => {
    await page.goto(`/teams/${deepLinkPlayer.team}`, { waitUntil: 'networkidle' });
    const opener = page.getByTestId('team-roster-player').first().locator('[data-player-open]');
    const id = await opener.getAttribute('data-player-open');
    await opener.click();
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    expect(new URL(page.url()).pathname).toMatch(/\/teams\//);
  });

  test('a name on a page without the panel links to /players/?player=<id>', async ({ page }) => {
    test.setTimeout(DEEP_LINK_TEST_TIMEOUT_MS);
    await page.goto('/rotations/atl', { waitUntil: 'networkidle' });
    const opener = page.getByTestId('rotation-map-table').locator('a[data-player-open]').first();
    await expect(opener).toBeVisible();
    const id = await opener.getAttribute('data-player-open');
    await opener.click();
    await expect(page).toHaveURL((url) => /\/players\/?$/.test(url.pathname) && url.searchParams.get('player') === id);
    // The Players page hydrates before it reads ?player= (see playerDeepLink.ts).
    await expect(panel(page)).toBeVisible({ timeout: PANEL_LOAD_TIMEOUT_MS });
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
  });

  test('browser Back closes the panel and removes the query', async ({ page }) => {
    await page.goto('/players', { waitUntil: 'networkidle' });
    await page.locator('table [data-player-open]').first().click();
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
    await gotoPlayerDeepLink(page, `/players?player=${deepLinkPlayer.player_id}`);
    await expect(panel(page).getByTestId('player-panel')).toBeVisible();
    await expect(panel(page).getByTestId('player-shots').locator('svg').first()).toBeVisible();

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
    test.setTimeout(DEEP_LINK_TEST_TIMEOUT_MS);
    await page.setViewportSize({ width: 375, height: 812 });
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await gotoPlayerDeepLink(page, `/players?player=${deepLinkPlayer.player_id}`);
    await expect(panel(page).getByTestId('player-panel')).toBeVisible();
    await expect(panel(page).getByTestId('player-shots').locator('svg').first()).toBeVisible();
    const box = await panel(page).boundingBox();
    expect(box).not.toBeNull();
    expect(Math.round(box!.x)).toBe(0);
    expect(Math.round(box!.y)).toBe(0);
    expect(Math.round(box!.width)).toBe(375);
    expect(Math.round(box!.height)).toBe(812);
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
            if (ox === 'auto' || ox === 'scroll' || ox === 'hidden') { clipped = true; break; }
            p = p.parentElement;
          }
          if (!clipped) worst = Math.max(worst, r.right - right);
        }
      });
      return worst;
    });
    expect(widest).toBeLessThanOrEqual(1);
  });

  test('a box score name inside the game panel opens the player panel; Back returns to the game', async ({ page }) => {
    const slates = dataFile('matchups_slates.json') as { matchups: { game_id: string; is_completed: boolean; has_game_detail?: boolean }[] };
    const game = slates.matchups.find((m) => m.is_completed && m.has_game_detail);
    test.skip(!game, 'no finished game with a detail file');
    await page.goto(`/matchups?game=${game!.game_id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'game');
    const opener = panel(page).locator('[data-player-open]').first();
    await expect(opener).toBeVisible();
    const id = await opener.getAttribute('data-player-open');
    await opener.click();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'player');
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    await page.goBack();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'game');
    expect(new URL(page.url()).searchParams.get('game')).toBe(game!.game_id);
  });
  test('a name in the Game flow awards card and stat lines opens the player panel; Back returns to the game (#536)', async ({ page }) => {
    const slates = dataFile('matchups_slates.json') as { matchups: { game_id: string; is_completed: boolean; has_game_detail?: boolean }[] };
    const game = slates.matchups.find((m) => m.is_completed && m.has_game_detail);
    test.skip(!game, 'no finished game with a detail file');
    await page.goto(`/matchups?game=${game!.game_id}&section=flow`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'game');
    // Jump the replay to its end so the awards card (second half onward) is showing.
    const chart = panel(page).getByTestId('flow-chart');
    await expect(chart).toBeVisible();
    const box = (await chart.boundingBox())!;
    await page.mouse.click(box.x + box.width - 1, box.y + box.height / 2);
    const stats = panel(page).getByTestId('flow-stats');
    await expect(stats).toBeVisible();
    const awards = panel(page).getByTestId('flow-awards');
    test.skip((await awards.count()) === 0, 'awards card not shown for this game');

    // Mouse: an awards-card name.
    const awardName = awards.locator('button[data-player-open]').first();
    await expect(awardName).toBeVisible();
    const awardId = await awardName.getAttribute('data-player-open');
    await awardName.click();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'player');
    await expect(panel(page)).toHaveAttribute('data-detail-id', awardId!);
    await page.goBack();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'game');
    expect(new URL(page.url()).searchParams.get('game')).toBe(game!.game_id);

    // Back returns to the game panel (its own tab choice is not kept); reopen the flow tab.
    await page.goto(`/matchups?game=${game!.game_id}&section=flow`, { waitUntil: 'networkidle' });
    await expect(panel(page).getByTestId('flow-stats')).toBeVisible();

    // Keyboard: a stat-line name takes focus and opens on Enter.
    const statName = panel(page).getByTestId('flow-stats').locator('button[data-player-open]').first();
    const statId = await statName.getAttribute('data-player-open');
    await statName.focus();
    await expect(statName).toBeFocused();
    await page.keyboard.press('Enter');
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'player');
    await expect(panel(page)).toHaveAttribute('data-detail-id', statId!);
  });
});
