/**
 * Rolling shot quality on both ends (front-office#327, MB-3): the Momentum Board's
 * shot quality view. Every team shows, each gap is drawn with its interval, an
 * interval that includes zero is read in words with no rank, the shrinkage rules are
 * stated on the short windows, the methodology page carries the method, and the view
 * has no serious or critical axe violations in light or dark mode.
 */
import fs from 'fs';
import path from 'path';
import { expect, test } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

const DATA = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'momentum_board.json'), 'utf8'));
const SQ = DATA.team_shot_quality;
const BLOCKING = new Set(['serious', 'critical']);

test('the board switches to the shot quality view and back', async ({ page }) => {
  await page.goto('/momentum', { waitUntil: 'networkidle' });
  await expect(page.getByTestId('momentum-scroll')).toBeVisible();
  await page.getByRole('button', { name: 'Shot quality, both ends' }).click();
  const view = page.getByTestId('team-shot-quality-view');
  await expect(view).toBeVisible();
  await expect(view.locator('tbody tr[data-team]')).toHaveCount(SQ.by_window[SQ.default_window].rows.length);
  await expect(view.locator('tbody tr[data-team]').first().getByTestId('sq-interval-bar')).toHaveCount(2);
  await view.getByRole('button', { name: 'Last 5 games' }).click();
  await expect(view.getByRole('button', { name: 'Last 5 games' })).toHaveAttribute('aria-pressed', 'true');
  await expect(view.getByTestId('sq-shrink-note')).toContainText('Defensive gap: toward zero');
  await page.getByRole('button', { name: 'Momentum board' }).click();
  await expect(page.getByTestId('momentum-scroll')).toBeVisible();
});

test('?view=shot-quality opens the view and reads intervals that include zero in words, with no rank', async ({ page }) => {
  await page.goto('/momentum?view=shot-quality', { waitUntil: 'networkidle' });
  const view = page.getByTestId('team-shot-quality-view');
  await expect(view).toBeVisible();
  const rows = SQ.by_window[SQ.default_window].rows as {
    team: string;
    defence: { gap_interval_includes_zero: boolean };
  }[];
  const zero = rows.find((r) => r.defence.gap_interval_includes_zero);
  if (zero) {
    const cell = view.locator(`tr[data-team="${zero.team}"]`).getByTestId('sq-gap-defence');
    await expect(cell.getByTestId('sq-reading')).toHaveText('not distinguishable from expected');
    await expect(cell.getByTestId('sq-gap-rank')).toHaveText('no rank');
  }
});

test('the methodology page states the three shrinkage rules', async ({ page }) => {
  await page.goto('/momentum/methodology');
  const sec = page.getByTestId('team-shot-quality-methodology');
  await expect(sec).toBeVisible();
  await expect(sec.getByTestId('team-shot-quality-shrinkage-rules').locator('li')).toHaveCount(3);
  await expect(sec).toContainText('toward zero');
});

for (const colorScheme of ['light', 'dark'] as const) {
  test.describe(`shot quality view axe (${colorScheme})`, () => {
    test.use({ colorScheme });
    test(`/momentum?view=shot-quality has no serious or critical violations in ${colorScheme} mode`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
      await page.goto('/momentum?view=shot-quality', { waitUntil: 'networkidle' });
      await expect(page.getByTestId('team-shot-quality-view')).toBeVisible();
      await page.getByTestId('team-shot-quality-view').getByRole('button', { name: 'Last 5 games' }).click();
      await expect(page.getByTestId('sq-shrink-note')).toBeVisible();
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
