/**
 * Shared player detail panel (front-office#285): opening from the Players table and from
 * the hub pickers (Play Style, Clutch, Passing), a deep link ?player=<id>, closing with
 * the button and Esc (query removed, focus back on the opener), browser Back, a team
 * roster name, a box-score name inside the game panel, axe with the panel open, and the
 * 375px full-height sheet.
 *
 * Player ids come from the published files at run time, so the spec follows the data.
 */
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

const dataFile = (f: string) => JSON.parse(readFileSync(path.join(__dirname, '..', '..', 'public', 'data', f), 'utf8'));

interface ClutchRow { playerId: string; playerName: string; team: string; provenance: string }
interface DnaRow { playerId: string; playerName: string; team: string }
interface PassingRow { player_id: string; total_passes: number }

const clutch = dataFile('clutch_leverage_metrics.json') as ClutchRow[];
const dna = (dataFile('player_dna_profiles.json') as { profiles: DnaRow[] }).profiles;
const passing = dataFile('passing_index.json') as PassingRow[];
const passingIds = new Set(passing.filter((p) => p.total_passes > 0).map((p) => p.player_id));
const dnaById = new Map(dna.map((p) => [p.playerId, p]));

/** A qualified QB with play style, Clutch and Passing data: the deep-link player. */
const qb =
  clutch.find((c) => c.provenance === 'REAL_CURRENT_SEASON' && passingIds.has(c.playerId) && dnaById.has(c.playerId)) ??
  clutch.find((c) => c.provenance === 'REAL_CURRENT_SEASON')!;
// The panel names the player from the play style file first, then the clutch file.
const deepLinkPlayer = { id: qb.playerId, name: dnaById.get(qb.playerId)?.playerName ?? qb.playerName, team: dnaById.get(qb.playerId)?.team ?? qb.team };

interface WeekGame { game_id: string; is_completed: boolean; has_game_detail?: boolean }
const week = dataFile('matchups_current_week.json') as { matchups: WeekGame[] };
const detailGame = week.matchups.find((m) => m.is_completed && m.has_game_detail);

const panel = (page: Page) => page.getByTestId('detail-panel');
const playerParam = (page: Page) => new URL(page.url()).searchParams.get('player');

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('player detail panel', () => {
  test('a Players table name opens the panel; the close button and Esc close it and return focus', async ({ page }) => {
    await page.goto('/players', { waitUntil: 'networkidle' });
    await expect(panel(page)).toHaveCount(0);
    const opener = page.locator('table [data-player-open]').first();
    await expect(opener).toBeVisible();
    const id = await opener.getAttribute('data-player-open');

    await opener.click();
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'player');
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    expect(playerParam(page)).toBe(id);
    await expect(panel(page).getByTestId('player-panel')).toBeVisible();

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
    for (const route of ['/player-dna', '/clutch', '/passing']) {
      await page.goto(route, { waitUntil: 'networkidle' });
      // No player card or panel on load.
      await expect(panel(page)).toHaveCount(0);
      const picker = page.locator('button[data-player-open]').first();
      await expect(picker).toBeVisible();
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

  test('a deep link ?player=<id> opens the panel on load, with the team page link and no Defense section', async ({ page }) => {
    await page.goto(`/players?player=${deepLinkPlayer.id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', deepLinkPlayer.id);
    await expect(panel(page).getByRole('heading', { level: 2 })).toHaveText(deepLinkPlayer.name);
    await expect(panel(page).getByTestId('player-section-clutch')).toBeVisible();
    await expect(panel(page).getByTestId('player-section-defense')).toHaveCount(0);
    const teamLink = panel(page).getByTestId('player-team-link').getByRole('link');
    await expect(teamLink).toHaveAttribute('href', new RegExp(`/teams/${deepLinkPlayer.team}/?$`));
    expect(await panel(page).locator('a a, a button, button a, button button').count()).toBe(0);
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
    await page.goto(`/players?player=${deepLinkPlayer.id}`, { waitUntil: 'networkidle' });
    await expect(panel(page).getByTestId('player-panel')).toBeVisible();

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
    await page.goto(`/players?player=${deepLinkPlayer.id}`, { waitUntil: 'networkidle' });
    await expect(panel(page).getByTestId('player-panel')).toBeVisible();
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

  test('a name inside the game panel opens the player panel; Back returns to the game', async ({ page }) => {
    test.skip(!detailGame, 'no finished game with a detail file this week');
    await page.goto(`/matchups?game=${detailGame!.game_id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'game');
    const opener = panel(page).locator('[data-player-open]').first();
    await expect(opener).toBeVisible();
    const id = await opener.getAttribute('data-player-open');
    await opener.click();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'player');
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    await page.goBack();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'game');
    expect(new URL(page.url()).searchParams.get('game')).toBe(detailGame!.game_id);
  });
  // NFL_analytics#427: a name in the Game flow tab's awards card opens the player panel.
  test('a name in the awards card opens the player panel; Back returns to the game; Enter works from keyboard focus', async ({ page }) => {
    // The flow archive is named by ESPN event id; the crosswalk maps the matchup's game id to it.
    const crosswalk = (dataFile('nfl_team_crosswalk.json') as { games?: { game_id: string; espn_event_id?: string | number | null }[] }).games ?? [];
    const eventOf = new Map(crosswalk.map((g) => [g.game_id, g.espn_event_id == null ? '' : String(g.espn_event_id)]));
    const flowGames = week.matchups.filter(
      (m) => m.is_completed && eventOf.get(m.game_id) && existsSync(path.join(__dirname, '..', '..', 'public', 'data', 'flow', `${eventOf.get(m.game_id)}.json`)),
    );
    test.skip(flowGames.length === 0, 'no finished game with a flow archive this week');
    // Which award winners are linkable depends on the data, so take the first game whose final awards link someone.
    let game: WeekGame | null = null;
    let opener = panel(page).locator('[data-testid^="flow-award-"] [data-player-open]').first();
    for (const g of flowGames.slice(0, 8)) {
      await page.goto(`/matchups?game=${g.game_id}&section=flow`, { waitUntil: 'networkidle' });
      const forward = panel(page).getByRole('button', { name: /^Forward one drive$/ });
      await expect(forward).toBeVisible();
      for (let n = 0; n < 60 && (await forward.isEnabled()); n++) await forward.click();
      if (await panel(page).getByTestId('flow-awards').count()) {
        opener = panel(page).locator('[data-testid^="flow-award-"] [data-player-open]').first();
        if (await opener.count()) {
          game = g;
          break;
        }
      }
    }
    expect(game, 'no finished game this week has a linkable award winner').not.toBeNull();
    const id = await opener.getAttribute('data-player-open');
    expect(id).toMatch(/^00-\d{7}$/);

    await opener.click();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'player');
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    await page.goBack();
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'game');
    expect(new URL(page.url()).searchParams.get('game')).toBe(game!.game_id);

    // Keyboard: focus the name (the replay may have reset, so find it again) and press Enter.
    const again = panel(page).getByRole('tab', { name: /Game flow/ });
    await again.click();
    const forward = panel(page).getByRole('button', { name: /^Forward one drive$/ });
    await expect(forward).toBeVisible();
    for (let n = 0; n < 60 && (await forward.isEnabled()); n++) await forward.click();
    const name = panel(page).locator(`[data-testid^="flow-award-"] [data-player-open="${id}"]`).first();
    await name.focus();
    await expect(name).toBeFocused();
    await page.keyboard.press('Enter');
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'player');
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
  });
});
