import fs from 'fs';
import path from 'path';
import { expect, test, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { gotoPlayerDeepLink } from './playerDeepLink';

/**
 * Raw / Percentile / z-score switcher on the Clutch and Defense pages (front-office#383),
 * on the static export: Raw by default with the list as before, ranked stats gain their
 * position percentile or z in the other views (list text and player panel tooltip), the
 * note names each stat's status, the methodology pages carry the status table, and axe
 * passes in every view in light and dark (same tags and serious/critical gate as
 * axe.spec.ts).
 */
const DATA_DIR = path.join(__dirname, '..', '..', 'public', 'data');
const DEFENSE = JSON.parse(fs.readFileSync(path.join(DATA_DIR, 'defensive_metrics.json'), 'utf8')) as {
  profiles: Array<Record<string, unknown>>;
  standard_scores: { stats: Record<string, { status: string }> };
};
const RIM_RANKED = DEFENSE.standard_scores.stats.rimDeterrenceIndex?.status === 'ranked';
const RANKED_DEFENDER = DEFENSE.profiles.find((p) => typeof p.rimDeterrenceIndexPercentilePosition === 'number');
const BLOCKING = new Set(['serious', 'critical']);
const VIEWS = [
  { value: 'raw', label: 'Raw' },
  { value: 'percentile', label: 'Percentile' },
  { value: 'z', label: 'z-score' },
] as const;

const switcher = (page: Page) => page.getByRole('group', { name: 'Show' });

/** Pick a view with the switcher; retried until hydration has wired the radios. */
async function pick(page: Page, label: string) {
  const radio = switcher(page).getByRole('radio', { name: label });
  await expect(async () => {
    await switcher(page).locator('label', { hasText: label }).click();
    await expect(radio).toBeChecked({ timeout: 1_000 });
  }).toPass({ timeout: 60_000 });
}

/** Sort the Defense list by the rim shot share shift; retried until hydration. */
async function sortByRim(page: Page) {
  const tab = page.getByRole('tablist', { name: 'Sort key' }).getByRole('tab', { name: 'Rim share' });
  await expect(async () => {
    await tab.click();
    await expect(tab).toHaveAttribute('aria-selected', 'true', { timeout: 1_000 });
  }).toPass({ timeout: 60_000 });
}

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('Clutch and Defense score view switcher', () => {
  test('Defense: Raw by default, the list as before, no score text or note', async ({ page }) => {
    await page.goto('/defense', { waitUntil: 'networkidle' });
    await expect(switcher(page).getByRole('radio', { name: 'Raw' })).toBeChecked();
    await sortByRim(page);
    await expect(page.getByTestId('defense-list-score')).toHaveCount(0);
    await expect(page.getByTestId('defense-score-controls-note')).toHaveCount(0);
    // The rim shift is a number in pp when shown, or the hidden text (front-office#336).
    await expect(page.locator('[data-player-open]').first()).toContainText(/ pp|Not enough data yet this season/);
  });

  test('Defense: percentile and z views add the ranked score to the list and the panel', async ({ page }) => {
    test.skip(!RIM_RANKED || !RANKED_DEFENDER, 'the rim shot share shift is not ranked in the published file');
    test.setTimeout(120_000);
    await page.goto('/defense', { waitUntil: 'networkidle' });
    await pick(page, 'Percentile');
    await expect(page.getByTestId('defense-score-controls-note')).toContainText('Rim shot share shift');
    await sortByRim(page);
    await expect(page.getByTestId('defense-list-score-score').first()).toHaveText(/^\d+(st|nd|rd|th) percentile$/);

    await pick(page, 'z-score');
    await expect(page.getByTestId('defense-list-score-score').first()).toHaveText(/^· z [+−]?\d\.\d\d$/);

    await gotoPlayerDeepLink(page, `/defense?player=${RANKED_DEFENDER!.playerId}`);
    const scores = page.getByTestId('detail-panel').getByTestId('player-panel-defense-scores');
    await expect(scores).toBeVisible();
    await expect(scores.getByTestId('player-panel-defense-scores-rimDeterrenceIndex')).toContainText(
      `z ${(RANKED_DEFENDER!.rimDeterrenceIndexZPosition as number) < 0 ? '−' : '+'}`,
    );
  });

  test('Clutch: the switcher and a note on the stats that are not ranked yet', async ({ page }) => {
    await page.goto('/clutch', { waitUntil: 'networkidle' });
    await expect(switcher(page).getByRole('radio', { name: 'Raw' })).toBeChecked();
    await expect(page.getByTestId('clutch-score-controls-note')).toHaveCount(0);
    await pick(page, 'Percentile');
    await expect(page.getByTestId('clutch-score-controls-note')).toContainText('USCI');
  });

  test('the methodology pages list each stat and its status', async ({ page }) => {
    for (const [url, key] of [['/defense/methodology', 'rimDeterrenceIndex'], ['/clutch/methodology', 'usciScore']] as const) {
      await page.goto(url, { waitUntil: 'networkidle' });
      await expect(page.getByTestId('page-standard-scores-table')).toBeVisible();
      await expect(page.getByTestId(`page-standard-score-row-${key}`)).toBeVisible();
    }
  });

  for (const route of ['/defense', '/clutch']) {
    for (const colorScheme of ['light', 'dark'] as const) {
      for (const v of VIEWS) {
        test(`axe passes on ${route} in the ${v.label} view (${colorScheme})`, async ({ page }) => {
          test.setTimeout(180_000);
          await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
          await page.addInitScript((value) => window.localStorage.setItem('fo:score-view', value), v.value);
          await page.goto(route, { waitUntil: 'networkidle' });
          await expect(switcher(page).getByRole('radio', { name: v.label })).toBeChecked();
          if (route === '/defense') await sortByRim(page);
          const results = await new AxeBuilder({ page })
            .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
            .analyze();
          const blocking = results.violations
            .filter((x) => BLOCKING.has(x.impact ?? ''))
            .map((x) => ({ id: x.id, impact: x.impact, nodes: x.nodes.slice(0, 5).map((n) => n.target.join(' ')) }));
          console.log(`[clutch-defense-score-view] axe ${route} ${v.value} ${colorScheme}: ${results.violations.length} violations, ${blocking.length} serious/critical`);
          expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
        });
      }
    }
  }
});
