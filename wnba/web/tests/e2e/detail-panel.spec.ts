/**
 * WNBA game detail panel on /matchups (front-office#284, E2-3; spec decisions 6 and 7):
 * opening from a card, closing with the button and Esc (query removed, focus back on
 * the card), deep links, browser Back, team links in the header, links from team
 * schedules and the bracket, axe with the panel open, and the mobile full-height sheet
 * with no sideways overflow.
 *
 * Game ids come from the published matchups file at run time, so the spec follows the
 * data as it changes.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

interface Game {
  game_id: string;
  week: number;
  season_type: string;
  is_completed: boolean;
  away_team_name: string;
  home_team_name: string;
}

const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;
const data = JSON.parse(
  readFileSync(path.join(__dirname, '..', '..', 'public', 'data', 'matchups_slates.json'), 'utf8'),
) as { active_week: number; matchups: Game[] };

/** A postseason game when there is one (it has the most sections), else the first game. */
const deepLinkGame =
  [...data.matchups].reverse().find((m) => m.season_type === 'postseason' && m.is_completed) ?? data.matchups[0];

const panel = (page: Page) => page.getByTestId('detail-panel');
const firstCardButton = (page: Page) => page.getByTestId('matchup-card').first().getByRole('button');
/** Clicks the card body away from its team links (which sit above the stretched button). */
const clickCard = (page: Page) => firstCardButton(page).click({ position: { x: 8, y: 8 } });
const gameParam = (page: Page) => new URL(page.url()).searchParams.get('game');

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('game detail panel on /matchups', () => {
  test('a card opens the panel; the close button and Esc close it and return focus to the card', async ({ page }) => {
    // The panel slides in; without reduced motion the box below can be read mid-slide on a slow runner.
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(`${BASE}/matchups/`, { waitUntil: 'networkidle' });
    const card = firstCardButton(page);
    await expect(card).toBeVisible();

    await clickCard(page);
    await expect(panel(page)).toBeVisible();
    const openedId = await panel(page).getAttribute('data-detail-id');
    expect(openedId).toBeTruthy();
    expect(gameParam(page)).toBe(openedId);
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'game');
    await expect(panel(page).getByTestId('game-panel')).toBeVisible();
    await expect(panel(page).getByTestId('detail-panel-close')).toBeFocused();

    // Desktop: a 480px panel on the right, full height, the page still there behind it.
    const box = await panel(page).boundingBox();
    expect(box).not.toBeNull();
    expect(Math.round(box!.width)).toBe(480);
    expect(Math.round(box!.x + box!.width)).toBe(1440);
    expect(Math.round(box!.y)).toBe(0);
    expect(Math.round(box!.height)).toBe(900);

    await page.getByTestId('detail-panel-close').click();
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
    await expect(card).toBeFocused();

    await clickCard(page);
    await expect(panel(page)).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
    await expect(card).toBeFocused();
  });

  test('a table row opens the panel in place', async ({ page }) => {
    await page.goto(`${BASE}/matchups/`, { waitUntil: 'networkidle' });
    await page.getByRole('button', { name: 'Table' }).click();
    const row = page.getByTestId('matchup-row').first();
    const id = await row.getAttribute('data-game-id');
    await row.locator('button[data-game-open]').click();
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
    expect(new URL(page.url()).pathname.replace(/\/$/, '')).toMatch(/\/matchups$/);
  });

  test('a deep link /matchups?game=<id> opens the panel on load', async ({ page }) => {
    await page.goto(`${BASE}/matchups/?game=${deepLinkGame.game_id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', deepLinkGame.game_id);
    await expect(
      page.getByRole('dialog', { name: `${deepLinkGame.away_team_name} @ ${deepLinkGame.home_team_name}` }),
    ).toBeVisible();

    await page.keyboard.press('Escape');
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
  });

  test('browser Back closes the panel and removes the query', async ({ page }) => {
    await page.goto(`${BASE}/matchups/`, { waitUntil: 'networkidle' });
    await clickCard(page);
    await expect(panel(page)).toBeVisible();
    expect(gameParam(page)).not.toBeNull();

    await page.goBack();
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
    expect(new URL(page.url()).pathname.replace(/\/$/, '')).toMatch(/\/matchups$/);
  });

  test('the panel header links both teams to their team pages, with no link inside a button', async ({ page }) => {
    await page.goto(`${BASE}/matchups/?game=${deepLinkGame.game_id}`, { waitUntil: 'networkidle' });
    const links = panel(page).getByTestId('game-panel-header').locator('a[data-team-link]');
    await expect(links).toHaveCount(4);
    for (const href of await links.evaluateAll((els) => els.map((e) => e.getAttribute('href') ?? ''))) {
      expect(href).toMatch(/\/teams\/[A-Z]{2,3}\/?$/);
    }
    expect(await page.locator('button a, button [data-team-link]').count()).toBe(0);
  });

  test("a team page's schedule link opens the game in the panel", async ({ page }) => {
    await page.goto(`${BASE}/teams/NY/`, { waitUntil: 'networkidle' });
    const row = page.getByTestId('team-schedule-game').first();
    const id = await row.getAttribute('data-game-id');
    await page.getByTestId('team-schedule-game-link').first().click();
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
  });

  test('a Finals game link on the bracket page opens the game in the panel', async ({ page }) => {
    await page.goto(`${BASE}/bracket-2026/`, { waitUntil: 'networkidle' });
    const link = page.getByTestId('finals-game-link').first();
    test.skip((await link.count()) === 0, 'no Finals game with a matchups id');
    const id = await link.getAttribute('data-game-id');
    await link.click();
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
  });

  test('axe finds no serious or critical violations with the panel open', async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(`${BASE}/matchups/?game=${deepLinkGame.game_id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();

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

  test('on a 375px viewport the panel is a full-height sheet with no sideways overflow', async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 812 });
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(`${BASE}/matchups/?game=${deepLinkGame.game_id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    const box = await panel(page).boundingBox();
    expect(box).not.toBeNull();
    expect(Math.round(box!.x)).toBe(0);
    expect(Math.round(box!.y)).toBe(0);
    expect(Math.round(box!.width)).toBe(375);
    expect(Math.round(box!.height)).toBe(812);
    const overflow = await panel(page).evaluate((el) => {
      const body = el.querySelector('.fo-detail-body') as HTMLElement;
      return Math.max(el.scrollWidth - el.clientWidth, body.scrollWidth - body.clientWidth);
    });
    expect(overflow).toBeLessThanOrEqual(1);
  });
});
