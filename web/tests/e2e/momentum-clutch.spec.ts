/**
 * Team clutch exposure (front-office#326, MB-2): the Momentum Board's clutch view
 * and the team-page section. Every team shows, net rating is drawn with its
 * interval, the possession count sits beside each rate, and the view has no
 * serious or critical axe violations in light or dark mode.
 */
import fs from 'fs';
import path from 'path';
import { expect, test } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

const DATA = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'momentum_board.json'), 'utf8'));
const BLOCKING = new Set(['serious', 'critical']);

test('the board switches to the clutch view and back', async ({ page }) => {
  await page.goto('/momentum', { waitUntil: 'networkidle' });
  await expect(page.getByTestId('momentum-scroll')).toBeVisible();
  await page.getByRole('button', { name: 'Team clutch exposure' }).click();
  const view = page.getByTestId('team-clutch-view');
  await expect(view).toBeVisible();
  await expect(view.locator('tbody tr[data-team]')).toHaveCount(DATA.team_clutch.by_window.season.rows.length);
  await expect(view.getByTestId('clutch-interval-bar').first()).toBeVisible();
  await view.getByRole('button', { name: 'Last 5 games' }).click();
  await expect(view.getByRole('button', { name: 'Last 5 games' })).toHaveAttribute('aria-pressed', 'true');
  await page.getByRole('button', { name: 'Momentum board' }).click();
  await expect(page.getByTestId('momentum-scroll')).toBeVisible();
});

test('?view=clutch opens the clutch view and says when an interval includes zero', async ({ page }) => {
  await page.goto('/momentum?view=clutch', { waitUntil: 'networkidle' });
  const view = page.getByTestId('team-clutch-view');
  await expect(view).toBeVisible();
  const even = DATA.team_clutch.by_window.season.rows.find(
    (r: { clutch_net_rtg_interval_includes_zero: boolean | null }) => r.clutch_net_rtg_interval_includes_zero,
  );
  if (even) {
    await expect(view.locator(`tr[data-team="${even.team}"]`).getByTestId('clutch-reading')).toHaveText(
      'not distinguishable from even',
    );
  }
  const first = view.locator('tbody tr[data-team]').first();
  await expect(first.getByTestId('clutch-poss')).toHaveCount(3);
});

test('a team page has the clutch exposure section', async ({ page }) => {
  await page.goto('/teams/BOS');
  const sec = page.getByTestId('team-section-clutch');
  await expect(sec).toBeVisible();
  await expect(sec.getByTestId('team-clutch-window')).toHaveCount(4);
});

for (const colorScheme of ['light', 'dark'] as const) {
  test.describe(`clutch view axe (${colorScheme})`, () => {
    test.use({ colorScheme });
    for (const route of ['/momentum?view=clutch', '/teams/BOS']) {
      test(`${route} has no serious or critical violations in ${colorScheme} mode`, async ({ page }) => {
        test.setTimeout(120_000);
        await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
        await page.goto(route, { waitUntil: 'networkidle' });
        if (route.startsWith('/momentum')) await expect(page.getByTestId('team-clutch-view')).toBeVisible();
        const results = await new AxeBuilder({ page })
          .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
          .analyze();
        const blocking = results.violations
          .filter((v) => BLOCKING.has(v.impact ?? ''))
          .map((v) => ({ id: v.id, impact: v.impact, nodes: v.nodes.map((n) => n.target.join(' ')).slice(0, 5) }));
        expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
      });
    }
  });
}
