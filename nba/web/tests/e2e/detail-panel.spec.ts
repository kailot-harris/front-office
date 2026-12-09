/**
 * Shared game detail panel on /matchups (front-office#282, spec decisions 6 and 7):
 * opening from a card, closing with the button and Esc (query removed, focus back on the
 * card), deep links, browser Back, axe with the panel open, and the mobile full-height sheet.
 *
 * Game ids come from the published slate file, so the spec follows the data as it changes.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

interface SlateGame {
  game_id: string;
  slate: number;
  is_completed: boolean;
  has_game_detail?: boolean;
}

const slates = JSON.parse(
  readFileSync(path.join(__dirname, '..', '..', 'public', 'data', 'matchups_slates.json'), 'utf8'),
) as { active_slate: number; matchups: SlateGame[] };

/** A finished game with a detail file when there is one, else any game. */
const deepLinkGame =
  slates.matchups.find((m) => m.is_completed && m.has_game_detail) ?? slates.matchups[0];

const panel = (page: Page) => page.getByTestId('detail-panel');
const firstCardButton = (page: Page) => page.getByTestId('matchup-card').first().getByRole('button').first();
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

    // Desktop: a 480px panel on the right, the page still there behind it.
    const box = await panel(page).boundingBox();
    expect(box).not.toBeNull();
    expect(Math.round(box!.width)).toBe(480);
    expect(Math.round(box!.x + box!.width)).toBe(1440);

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

  test('a deep link /matchups?game=<id> opens the panel on load', async ({ page }) => {
    await page.goto(`/matchups?game=${deepLinkGame.game_id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', deepLinkGame.game_id);
    await expect(panel(page).getByRole('heading', { level: 2 })).toContainText('@');

    await page.keyboard.press('Escape');
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
  });

  test('a deep link with ?section=flow opens a finished game on its Game flow tab', async ({ page }) => {
    const finished = slates.matchups.find((m) => m.is_completed);
    test.skip(!finished, 'no finished game in the slate file');
    await page.goto(`/matchups?game=${finished!.game_id}&section=flow`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    await expect(panel(page).getByRole('tab', { name: 'Game flow' })).toHaveAttribute('aria-selected', 'true');
    expect(new URL(page.url()).searchParams.get('section')).toBeNull();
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
    await page.goto(`/matchups?game=${deepLinkGame.game_id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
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

  test('on a 375px viewport the panel is a full-height sheet', async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 812 });
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(`/matchups?game=${deepLinkGame.game_id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    const box = await panel(page).boundingBox();
    expect(box).not.toBeNull();
    expect(Math.round(box!.x)).toBe(0);
    expect(Math.round(box!.y)).toBe(0);
    expect(Math.round(box!.width)).toBe(375);
    expect(Math.round(box!.height)).toBe(812);
    // Nothing in the panel is wider than the sheet (tables scroll inside their own box).
    const overflow = await panel(page).evaluate((el) => el.scrollWidth - el.clientWidth);
    expect(overflow).toBeLessThanOrEqual(1);
  });
});
