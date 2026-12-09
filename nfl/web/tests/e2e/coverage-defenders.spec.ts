import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import fs from 'fs';
import path from 'path';

/**
 * Coverage defenders (front-office#341): the "Coverage" section of the player panel, against
 * the static export. Shown for corners and safeties only, with the charting-judgement sentence
 * and greyed, labelled early-read or withheld states.
 */
const WCAG_TAGS = ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'];

const index = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'coverage', 'coverage_index.json'), 'utf8')) as {
  players: { player_id: string; position: string; pass_snaps_estimated: number }[];
};
const top = (pos: string) =>
  index.players.filter((p) => p.position === pos).reduce((a, b) => (b.pass_snaps_estimated > a.pass_snaps_estimated ? b : a)).player_id;
const CORNER = top('CB');
const SAFETY = top('S');
const passing = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'passing_index.json'), 'utf8')) as { player_id: string }[];
const QB = passing[0].player_id;

async function blockingViolations(page: import('@playwright/test').Page, include: string) {
  const results = await new AxeBuilder({ page }).include(include).withTags(WCAG_TAGS).analyze();
  return results.violations
    .filter((v) => v.impact === 'serious' || v.impact === 'critical')
    .map((v) => `${v.impact} ${v.id}: ${v.nodes.slice(0, 3).map((n) => n.target.join(' ')).join(' | ')}`);
}

test.describe('coverage defenders', () => {
  for (const [label, id] of [['corner', CORNER], ['safety', SAFETY]] as const) {
    test(`the player panel has a Coverage section for a ${label}`, async ({ page }) => {
      await page.goto(`/players/?player=${id}`);
      const section = page.getByTestId('player-section-coverage');
      await expect(section).toBeVisible();
      await expect(section.getByRole('heading', { name: 'Coverage' })).toBeVisible();
      await expect(section.getByTestId('coverage-charting-note')).toContainText("one charting service's judgement");
      await expect(section.getByTestId('coverage-panel')).toHaveAttribute('data-player', id);
      await expect(section.getByTestId('coverage-figure')).toHaveCount(3);
      // Every figure is labelled with its tier and sample; shown or withheld, never blank.
      for (const row of await section.getByTestId('coverage-tier-label').all()) {
        await expect(row).toHaveText(/^(Ranked|Early read, unranked|Withheld: below the reliability bar) \(\d+ (targets|est\. pass snaps)\)$/);
      }
      await expect(section.getByTestId('coverage-limits')).toContainText('Pass snaps are estimated');
    });
  }

  test('a quarterback has no Coverage section', async ({ page }) => {
    await page.goto(`/players/?player=${QB}`);
    await expect(page.getByTestId('player-panel')).toBeVisible();
    await expect(page.getByTestId('player-section-coverage')).toHaveCount(0);
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    test(`axe (${colorScheme}): player panel Coverage section has no serious or critical violations`, async ({ page }) => {
      await page.emulateMedia({ colorScheme });
      await page.goto(`/players/?player=${CORNER}`, { waitUntil: 'networkidle' });
      await expect(page.getByTestId('player-section-coverage').getByTestId('coverage-figure')).toHaveCount(3);
      expect(await blockingViolations(page, '[data-testid="player-section-coverage"]')).toEqual([]);
    });
  }
});
