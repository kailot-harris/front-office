/**
 * Look-ahead schedule difficulty (front-office#328, MB-4): the Momentum Board's
 * schedule view. Every team shows its counted games, the scatter has its quadrant
 * labels and a window selector, followed teams are highlighted, the methodology page
 * carries the method, and the view has no serious or critical axe violations in light
 * or dark mode.
 */
import fs from 'fs';
import path from 'path';
import { expect, test } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

const DATA = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'momentum_board.json'), 'utf8'));
const SD = DATA.schedule_difficulty;
const BLOCKING = new Set(['serious', 'critical']);

test('the board switches to the schedule difficulty view, changes window and goes back', async ({ page }) => {
  await page.goto('/momentum', { waitUntil: 'networkidle' });
  await expect(page.getByTestId('momentum-scroll')).toBeVisible();
  await page.getByRole('button', { name: 'Schedule difficulty ahead' }).click();
  const view = page.getByTestId('schedule-difficulty-view');
  await expect(view).toBeVisible();
  await expect(view.locator('tbody tr[data-team]')).toHaveCount(SD.by_window[SD.default_window].rows.length);
  await expect(view.getByTestId('sd-quadrant-labels').locator('text')).toHaveCount(4);
  await expect(view.getByTestId('sd-point')).toHaveCount(SD.by_window[SD.default_window].teams_with_games);
  await view.getByRole('button', { name: 'Rest of season' }).click();
  await expect(view.getByRole('button', { name: 'Rest of season' })).toHaveAttribute('aria-pressed', 'true');
  await expect(view.getByTestId('sd-window-label')).toHaveText(SD.by_window.rest_of_season.label);
  const first = SD.by_window.rest_of_season.rows[0];
  await expect(view.locator(`tr[data-team="${first.team}"]`).getByTestId('sd-games')).toContainText(
    `${first.scheduled_games_counted} (${first.home_games} home / ${first.road_games} road)`,
  );
  await page.getByRole('button', { name: 'Momentum board' }).click();
  await expect(page.getByTestId('momentum-scroll')).toBeVisible();
});

test('?view=schedule opens the view and highlights a followed team in the table and the scatter', async ({ page }) => {
  // Late in a window some teams have no game left and so no point (#607): follow one that has games.
  const w = SD.by_window[SD.default_window];
  const played = w.rows.find((r: { scheduled_games_counted: number }) => r.scheduled_games_counted > 0);
  const team = (played ?? w.rows[0]).team;
  await page.addInitScript((t) => {
    window.localStorage.setItem('fo-teams', JSON.stringify({ v: 1, teams: [{ sport: 'nba', team: t }] }));
  }, team);
  await page.goto('/momentum?view=schedule', { waitUntil: 'networkidle' });
  const view = page.getByTestId('schedule-difficulty-view');
  await expect(view).toBeVisible();
  await expect(view.locator(`tr[data-team="${team}"]`)).toHaveAttribute('data-followed', 'true');
  if (played) {
    await expect(view.locator(`[data-testid="sd-point"][data-team="${team}"]`)).toHaveAttribute('data-followed', 'true');
  } else {
    await expect(view.getByTestId('sd-point')).toHaveCount(0);
  }
});

test('the methodology page states the four terms and that expected wins are separate', async ({ page }) => {
  await page.goto('/momentum/methodology');
  const sec = page.getByTestId('schedule-difficulty-methodology');
  await expect(sec).toBeVisible();
  await expect(sec.getByTestId('schedule-difficulty-terms').locator('li')).toHaveCount(4);
  await expect(sec).toContainText('not linear in margin');
});

for (const colorScheme of ['light', 'dark'] as const) {
  test.describe(`schedule difficulty view axe (${colorScheme})`, () => {
    test.use({ colorScheme });
    test(`/momentum?view=schedule has no serious or critical violations in ${colorScheme} mode`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
      await page.goto('/momentum?view=schedule', { waitUntil: 'networkidle' });
      await expect(page.getByTestId('schedule-difficulty-view')).toBeVisible();
      const results = await new AxeBuilder({ page })
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
        .analyze();
      const blocking = results.violations
        .filter((v) => BLOCKING.has(v.impact ?? ''))
        .map((v) => ({ id: v.id, impact: v.impact, nodes: v.nodes.map((n) => n.target.join(' ')).slice(0, 5) }));
      expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
    });
  });
}
