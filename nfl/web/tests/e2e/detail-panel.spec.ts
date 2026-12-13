/**
 * Shared game detail panel on /matchups (front-office#283, spec decisions 6 and 7):
 * opening from a card, closing with the button and Esc (query removed, focus back on the
 * card), deep links, ?section=flow, browser Back, team links in the header, axe with the
 * panel open, and the mobile full-height sheet with no sideways overflow.
 *
 * Game ids come from the published matchups file at run time, so the spec follows the
 * data as it changes.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

interface WeekGame {
  game_id: string;
  week: number;
  is_completed: boolean;
  has_game_detail?: boolean;
  away_team_name: string;
  home_team_name: string;
}

const data = JSON.parse(
  readFileSync(path.join(__dirname, '..', '..', 'public', 'data', 'matchups_current_week.json'), 'utf8'),
) as { active_week: number; matchups: WeekGame[] };

/** A finished game with a detail file when there is one, else any game. */
const deepLinkGame = data.matchups.find((m) => m.is_completed && m.has_game_detail) ?? data.matchups[0];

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
    await expect(panel(page).getByTestId('detail-panel-close')).toBeFocused();

    // Desktop: a 480px panel on the right, flush with the top, the page still there behind it.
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
    await expect(page.getByRole('dialog', { name: `${deepLinkGame.away_team_name} @ ${deepLinkGame.home_team_name}` })).toBeVisible();

    await page.keyboard.press('Escape');
    await expect(panel(page)).toHaveCount(0);
    expect(gameParam(page)).toBeNull();
  });

  test('a deep link with ?section=flow opens a finished game on its Game flow tab', async ({ page }) => {
    const finished = data.matchups.find((m) => m.is_completed);
    test.skip(!finished, 'no finished game in the matchups file');
    await page.goto(`/matchups?game=${finished!.game_id}&section=flow`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    const flowTab = panel(page).getByRole('tab', { name: /Game flow/ });
    await expect(flowTab).toHaveAttribute('aria-selected', 'true');
    // The reasons block sits above the tab row; the link must land on the tab, not above it.
    await expect(flowTab).toBeInViewport();
    await expect(panel(page).locator('#panel-flow')).toBeVisible();
    // ...and at the top of the scrolling body, once the replay below it has loaded and the
    // body has grown. toBeInViewport alone passed with the tab stranded near the bottom.
    await expect
      .poll(async () =>
        panel(page).evaluate((el) => {
          const body = el.querySelector('.fo-detail-body') ?? el;
          const tab = el.querySelector('#tab-flow') as HTMLElement;
          return Math.abs(tab.getBoundingClientRect().top - body.getBoundingClientRect().top);
        }),
      )
      .toBeLessThanOrEqual(24);
    expect(new URL(page.url()).searchParams.get('section')).toBeNull();
    expect(gameParam(page)).toBe(finished!.game_id);
  });

  test('a deep link with ?section=why brings the reasons block into view', async ({ page }) => {
    await page.goto(`/matchups?game=${deepLinkGame.game_id}&section=why`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    await expect(panel(page).locator('#why-the-model')).toBeInViewport();
    await expect(panel(page).locator('#why-the-model > details')).toHaveAttribute('open', '');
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

  test('the panel header links both teams to their team pages', async ({ page }) => {
    await page.goto(`/matchups?game=${deepLinkGame.game_id}`, { waitUntil: 'networkidle' });
    const links = panel(page).getByTestId('game-panel-header').locator('a[data-team-link]');
    await expect(links).toHaveCount(4);
    for (const href of await links.evaluateAll((els) => els.map((e) => e.getAttribute('href') ?? ''))) {
      expect(href).toMatch(/\/teams\/[A-Z]{2,3}\/?$/);
    }
    expect(await panel(page).locator('button a, button [data-team-link]').count()).toBe(0);
  });

  test("a team page's schedule link opens the game in the panel", async ({ page }) => {
    await page.goto('/teams/KC/', { waitUntil: 'networkidle' });
    const link = page.getByTestId('team-schedule-game-link').first();
    const row = page.getByTestId('team-schedule-game').first();
    const id = await row.getAttribute('data-game-id');
    await link.click();
    await expect(panel(page)).toBeVisible();
    await expect(panel(page)).toHaveAttribute('data-detail-id', id!);
  });

  test('axe finds no serious or critical violations with the panel open', async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(`/matchups?game=${deepLinkGame.game_id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    await expect(panel(page).getByText('Loading game details...')).toHaveCount(0);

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
    await page.goto(`/matchups?game=${deepLinkGame.game_id}`, { waitUntil: 'networkidle' });
    await expect(panel(page)).toBeVisible();
    await expect(panel(page).getByText('Loading game details...')).toHaveCount(0);
    const box = await panel(page).boundingBox();
    expect(box).not.toBeNull();
    expect(Math.round(box!.x)).toBe(0);
    expect(Math.round(box!.y)).toBe(0);
    expect(Math.round(box!.width)).toBe(375);
    expect(Math.round(box!.height)).toBe(812);
    // Nothing in the panel or its scrolling body is wider than the sheet (tables and the
    // tab row scroll inside their own boxes).
    const overflow = await panel(page).evaluate((el) => {
      const body = el.querySelector('.fo-detail-body') as HTMLElement;
      return Math.max(el.scrollWidth - el.clientWidth, body.scrollWidth - body.clientWidth);
    });
    expect(overflow).toBeLessThanOrEqual(1);

    // Every tab, not just the first, fits the sheet.
    const tabs = panel(page).getByRole('tab');
    const count = await tabs.count();
    for (let i = 0; i < count; i += 1) {
      const tab = tabs.nth(i);
      if (await tab.isDisabled()) continue;
      await tab.click();
      const w = await panel(page).evaluate((el) => {
        const body = el.querySelector('.fo-detail-body') as HTMLElement;
        return body.scrollWidth - body.clientWidth;
      });
      expect(w, `tab ${i} overflows the sheet`).toBeLessThanOrEqual(1);
    }
  });
});
