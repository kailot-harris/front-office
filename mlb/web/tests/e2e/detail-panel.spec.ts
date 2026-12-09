/**
 * Shared game detail panel for MLB (front-office#284, spec decisions 6 and 7): opening from a
 * Matchups card and table row, closing with the button and Esc (query removed, focus back on
 * the opener), deep links, browser Back, axe with the panel open, the 480px desktop panel and
 * the full-height 375px sheet, and the World Series strip on Postseason.
 *
 * Game ids come from the published week files at run time, so the spec follows the data.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

interface Row {
  game_pk: number;
  week: number;
  is_completed: boolean;
  prediction_correct: boolean | null;
  away_team: string;
  home_team: string;
}

const dataDir = path.join(__dirname, '..', '..', 'public', 'data');
const index = JSON.parse(readFileSync(path.join(dataDir, 'matchups_index.json'), 'utf8')) as {
  active_week: number;
  available_weeks: { week: number }[];
};
const rows: Row[] = index.available_weeks.flatMap(
  (w) =>
    JSON.parse(
      readFileSync(path.join(dataDir, 'matchups', `week-${String(w.week).padStart(2, '0')}.json`), 'utf8'),
    ) as Row[],
);
const worldSeries = JSON.parse(readFileSync(path.join(dataDir, 'world_series.json'), 'utf8')) as {
  games: { game_pk: number; game_number: number }[];
} | null;

/** A graded game outside the opening week, so the deep link has to load its own slate. */
const deepLinkGame =
  rows.find((r) => r.week !== index.active_week && r.is_completed && r.prediction_correct !== null) ?? rows[0];

const panel = (page: Page) => page.getByTestId('detail-panel');
const firstCardButton = (page: Page) => page.getByTestId('matchup-card-open').first();
const gameParam = (page: Page) => new URL(page.url()).searchParams.get('game');

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('game detail panel on /matchups', () => {
  test('a card opens the panel; the close button and Esc close it and return focus to the card', async ({ page }) => {
    await page.goto('/matchups', { waitUntil: 'networkidle' });
    const card = firstCardButton(page);
    await expect(card).toBeVisible();

    await card.click();
    await expect(panel(page)).toBeVisible();
    const openedId = await panel(page).getAttribute('data-detail-id');
    expect(openedId).toBeTruthy();
    expect(gameParam(page)).toBe(openedId);
    await expect(panel(page)).toHaveAttribute('data-detail-kind', 'game');
    await expect(panel(page).getByTestId('game-panel')).toBeVisible();
    // Team names and logos link to the team pages.
    await expect(panel(page).locator('a[data-team-link]')).toHaveCount(2);
    await expect(panel(page).locator('a[data-team-link]').first()).toHaveAttribute('href', /\/teams\/[A-Z]+\/?$/);

    // Desktop: a 480px panel on the right, the page still there behind it.
    // (polled: the panel slides in, so its x settles after the open animation)
    await expect
      .poll(async () => {
        const b = await panel(page).boundingBox();
        return b ? [Math.round(b.width), Math.round(b.x + b.width), Math.round(b.y)] : null;
      })
      .toEqual([480, 1440, 0]);

    await page.getByTestId('detail-panel-close').click();
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
    await expect(card).toBeFocused();

    await card.click();
    await expect(panel(page)).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
    await expect(card).toBeFocused();
  });

  test('a table row opens the panel for that game', async ({ page }) => {
    await page.goto('/matchups', { waitUntil: 'networkidle' });
    await page.getByRole('tab', { name: 'Table view' }).click();
    const row = page.getByTestId('matchup-row').first();
    const pk = await row.getAttribute('data-game-pk');
    await row.getByTestId('matchup-row-open').click();
    await expect(panel(page)).toHaveAttribute('data-detail-id', pk!);
    await page.keyboard.press('Escape');
    await expect(panel(page)).toHaveCount(0);
    await expect(row.getByTestId('matchup-row-open')).toBeFocused();
  });

  test('a deep link /matchups?game=<id> opens the panel on load', async ({ page }) => {
    await page.goto(`/matchups?game=${deepLinkGame.game_pk}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', String(deepLinkGame.game_pk));
    await expect(panel(page).getByTestId('game-panel')).toBeVisible();
    await expect(panel(page).getByRole('heading', { level: 2 })).toContainText('@');

    await page.keyboard.press('Escape');
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
  });

  test('browser Back closes the panel and removes the query', async ({ page }) => {
    await page.goto('/matchups', { waitUntil: 'networkidle' });
    await firstCardButton(page).click();
    await expect(panel(page)).toBeVisible();
    expect(gameParam(page)).not.toBeNull();

    await page.goBack();
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
    expect(new URL(page.url()).pathname.replace(/\/$/, '')).toMatch(/\/matchups$/);
  });

  test('axe finds no serious or critical violations with the panel open', async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(`/matchups?game=${deepLinkGame.game_pk}`, { waitUntil: 'networkidle' });
    await expect(panel(page).getByTestId('game-panel')).toBeVisible();
    await expect(panel(page).getByRole('status')).toHaveCount(0);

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
    await page.goto(`/matchups?game=${deepLinkGame.game_pk}`, { waitUntil: 'networkidle' });
    await expect(panel(page).getByTestId('game-panel')).toBeVisible();
    const box = await panel(page).boundingBox();
    expect(box).not.toBeNull();
    expect(Math.round(box!.x)).toBe(0);
    expect(Math.round(box!.y)).toBe(0);
    expect(Math.round(box!.width)).toBe(375);
    expect(Math.round(box!.height)).toBe(812);
    const overflow = await panel(page).evaluate((el) => {
      const body = el.querySelector('.fo-detail-body') as HTMLElement | null;
      return Math.max(el.scrollWidth - el.clientWidth, body ? body.scrollWidth - body.clientWidth : 0);
    });
    expect(overflow).toBeLessThanOrEqual(1);
  });
});

test.describe('game detail panel on /postseason', () => {
  test('a World Series game opens the panel with its game number', async ({ page }) => {
    test.skip(!worldSeries || worldSeries.games.length === 0, 'no World Series payload');
    const g = worldSeries!.games[0];
    await page.goto('/postseason', { waitUntil: 'networkidle' });
    const opener = page.locator(`[data-testid="ws-game-open"][data-game-pk="${g.game_pk}"]`);
    await opener.click();
    await expect(panel(page)).toHaveAttribute('data-detail-id', String(g.game_pk));
    await expect(panel(page).getByTestId('game-panel-series')).toContainText(`Game ${g.game_number}`);
    await page.keyboard.press('Escape');
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
    await expect(opener).toBeFocused();
  });
});
