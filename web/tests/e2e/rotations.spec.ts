/**
 * Rotation analysis routes (NBA_analytics#298): /rotations and a team page
 * render under the site's basePath and have no serious or critical axe
 * violations in light and dark mode (same gate as axe.spec.ts).
 * The map and cards slots are read from the committed files at build time, so
 * each scoped check follows what is committed: the filled slot when the team's
 * file exists, the not-published state when it does not. The explorer fetches
 * its stints in the browser; its check blocks that request to test the
 * not-published state. Filled details are covered by the component tests.
 */
import fs from 'fs';
import path from 'path';
import { expect, test } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { ROTATION_DATA_MISSING_MESSAGE } from '../../lib/rotationsConfig';
import { ROTATION_EXPLORER_SEASONS_FALLBACK } from '../../lib/rotationSplits';
import { ROTATION_ESTIMATES_MISSING_MESSAGE } from '../../lib/rotationEstimates';

const ROUTES = ['/rotations', '/rotations/nyk'] as const;
const BLOCKING = new Set(['serious', 'critical']);
const ROTATIONS_DIR = path.join(process.cwd(), 'public', 'data', 'rotations');
const isPublished = (file: string): boolean => fs.existsSync(path.join(ROTATIONS_DIR, file));
const NYK_MAP_PUBLISHED = isPublished('nyk_map.json');
const NYK_CARDS_PUBLISHED = isPublished('nyk_cards.json');
const NYK_ESTIMATES_PUBLISHED = isPublished('nyk_estimates.json');
// Seasons the explorer offers: the committed index's `seasons`, else the fallback.
const EXPLORER_SEASONS: readonly string[] = (() => {
  if (!isPublished('index.json')) return ROTATION_EXPLORER_SEASONS_FALLBACK;
  const index = JSON.parse(fs.readFileSync(path.join(ROTATIONS_DIR, 'index.json'), 'utf8')) as { seasons?: string[] };
  return index.seasons && index.seasons.length > 0 ? index.seasons : ROTATION_EXPLORER_SEASONS_FALLBACK;
})();

for (const colorScheme of ['light', 'dark'] as const) {
  test.describe(`rotations axe (${colorScheme})`, () => {
    test.use({ colorScheme });

    for (const route of ROUTES) {
      test(`${route} has no serious or critical violations in ${colorScheme} mode`, async ({ page }) => {
        test.setTimeout(120_000);
        await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
        await page.goto(route, { waitUntil: 'load' });
        await expect(page.locator('main')).toBeVisible();
        await expect(page.locator('h1')).toBeVisible();

        const results = await new AxeBuilder({ page })
          .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
          .analyze();
        const blocking = results.violations
          .filter((v) => BLOCKING.has(v.impact ?? ''))
          .map((v) => ({
            id: v.id,
            impact: v.impact,
            nodes: v.nodes.map((n) => `${n.target.join(' ')} :: ${n.failureSummary?.split('\n')[1] ?? ''}`),
          }));
        expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
      });
    }

    test(`/rotations/nyk map slot has no violations in ${colorScheme} mode`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
      await page.goto('/rotations/nyk', { waitUntil: 'load' });
      // exact: the filled map also holds a region named "NYK rotation map grid".
      const slot = page.getByRole('region', { name: 'Rotation map', exact: true });
      await expect(slot).toBeVisible();
      if (NYK_MAP_PUBLISHED) {
        await expect(slot.getByTestId('rotation-map-table')).toBeVisible();
        await expect(slot.getByTestId('rotation-map-missing')).toHaveCount(0);
      } else {
        await expect(slot.getByTestId('rotation-map-missing')).toHaveText(ROTATION_DATA_MISSING_MESSAGE);
        await expect(slot.getByRole('table')).toHaveCount(0);
      }

      const results = await new AxeBuilder({ page })
        .include('[data-testid="slot-rotation-map"]')
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
        .analyze();
      const blocking = results.violations.filter((v) => BLOCKING.has(v.impact ?? '')).map((v) => v.id);
      expect(blocking).toEqual([]);
    });
  });
}

// Insight cards slot (NBA_analytics#301): the filled slot when nyk_cards.json
// is committed, else the not-published state, scoped to the slot, in both
// colour schemes.
for (const colorScheme of ['light', 'dark'] as const) {
  test(`/rotations/nyk insight cards slot has no serious or critical violations in ${colorScheme} mode`, async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
    await page.goto('/rotations/nyk', { waitUntil: 'load' });
    const slot = page.getByTestId('slot-insight-cards');
    await expect(slot.getByRole('heading', { name: 'Insight cards' })).toBeVisible();
    if (NYK_CARDS_PUBLISHED) {
      await expect(slot.getByTestId('rotation-cards')).toBeVisible();
      await expect(slot.getByTestId('rotation-cards-missing')).toHaveCount(0);
    } else {
      await expect(slot.getByTestId('rotation-cards-missing')).toHaveText(ROTATION_DATA_MISSING_MESSAGE);
    }

    const results = await new AxeBuilder({ page })
      .include('[data-testid="slot-insight-cards"]')
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    const blocking = results.violations
      .filter((v) => BLOCKING.has(v.impact ?? ''))
      .map((v) => ({ id: v.id, impact: v.impact, nodes: v.nodes.map((n) => n.target.join(' ')) }));
    expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
  });
}

// Ranked pairings slot (NBA_analytics#294 step 3): the list when
// nyk_estimates.json is committed (its controls write to the URL and a bad
// query value falls back), else the not-published message, scoped to the
// slot, in both colour schemes.
for (const colorScheme of ['light', 'dark'] as const) {
  test(`/rotations/nyk ranked pairings slot has no serious or critical violations in ${colorScheme} mode`, async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
    await page.goto('/rotations/nyk?stat=bogus', { waitUntil: 'load' });
    const slot = page.getByTestId('slot-ranked-pairings');
    await expect(slot.getByRole('heading', { name: 'Ranked pairings' })).toBeVisible();
    if (NYK_ESTIMATES_PUBLISHED) {
      await expect(slot.getByTestId('rotation-estimates')).toBeVisible();
      await expect(slot.getByLabel('Stat')).toHaveValue('net_rating');
      await slot.getByLabel('Sort by').selectOption('minutes');
      await expect(page).toHaveURL(/[?&]sort=minutes/);
      await page.reload({ waitUntil: 'load' });
      await expect(page.getByTestId('slot-ranked-pairings').getByLabel('Sort by')).toHaveValue('minutes');
    } else {
      await expect(slot.getByTestId('rotation-estimates-missing')).toHaveText(ROTATION_ESTIMATES_MISSING_MESSAGE);
    }

    const results = await new AxeBuilder({ page })
      .include('[data-testid="slot-ranked-pairings"]')
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    const blocking = results.violations
      .filter((v) => BLOCKING.has(v.impact ?? ''))
      .map((v) => ({ id: v.id, impact: v.impact, nodes: v.nodes.map((n) => n.target.join(' ')) }));
    expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
  });
}

// Explorer slot (NBA_analytics#304). The explorer fetches
// data/rotations/nyk_stints_<season>.json under the basePath in the browser.
// The test answers that request with a 404, whatever is committed, so the
// slot shows its not-published state. That state is checked here,
// scoped to the slot, in both colour schemes; the filled explorer is covered by
// tests/components/RotationExplorer.test.tsx with the real parity fixture.
// The URL carries a ?season=2025-26 link. Stints are published for the current
// season only, so once the index lists one season the explorer falls back to
// it and shows a plain label (no season choice). While a committed index still
// lists several seasons, the link's season is selected in the season select.
for (const colorScheme of ['light', 'dark'] as const) {
  test(`/rotations/nyk explorer slot (stints request answered 404) has no serious or critical violations in ${colorScheme} mode`, async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
    await page.route('**/data/rotations/nyk_stints_*.json', (route) => route.fulfill({ status: 404, body: '' }));
    await page.goto('/rotations/nyk?season=2025-26&on=1,2#explorer', { waitUntil: 'load' });
    const slot = page.locator('section#explorer');
    await expect(slot.getByRole('heading', { name: 'Explorer' })).toBeVisible();
    await expect(slot.getByTestId('rotation-explorer-missing')).toHaveText(ROTATION_DATA_MISSING_MESSAGE);
    const linked = EXPLORER_SEASONS.includes('2025-26') ? '2025-26' : EXPLORER_SEASONS[0];
    if (EXPLORER_SEASONS.length > 1) {
      await expect(slot.getByTestId('rotation-explorer-season')).toHaveValue(linked);
    } else {
      await expect(slot.getByTestId('rotation-explorer-season')).toHaveText(linked);
      await expect(slot.getByRole('combobox')).toHaveCount(0);
    }

    const results = await new AxeBuilder({ page })
      .include('[data-testid="slot-explorer"]')
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    const blocking = results.violations
      .filter((v) => BLOCKING.has(v.impact ?? ''))
      .map((v) => ({ id: v.id, impact: v.impact, nodes: v.nodes.map((n) => n.target.join(' ')) }));
    expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
  });
}

test('the landing page links a team page and the methodology page', async ({ page }) => {
  await page.goto('/rotations', { waitUntil: 'load' });
  await expect(page.getByTestId('rotation-team-tile')).toHaveCount(30);
  await page.getByTestId('rotation-team-tile').getByRole('link', { name: /New York Knicks/ }).click();
  await expect(page).toHaveURL(/\/rotations\/nyk\/?$/);
  await expect(page.locator('h1')).toContainText('New York Knicks');
  await expect(page.getByRole('region', { name: 'Rotation map', exact: true })).toBeVisible();

  await page.goto('/rotations', { waitUntil: 'load' });
  await page.getByRole('link', { name: 'How the rotation analysis works' }).click();
  await expect(page).toHaveURL(/\/rotations\/methodology\/?$/);
  await expect(page.locator('h1')).toContainText('methodology');
});

// Methodology page (NBA_analytics#306). Full-page axe in both colour schemes,
// and the main headings render on the built page.
const METHODOLOGY_SECTIONS = [
  'What this is',
  'The stats and their two groups',
  'What "adjusted" means',
  'Intervals',
  'The bar a card must clear',
  'The ranked pairings list',
  'Minute floors',
  'Raw vs adjusted, and why the explorer is raw',
  'Sample tiers in the explorer',
  'Data and refresh',
  'League grid listing rule',
];

for (const colorScheme of ['light', 'dark'] as const) {
  test(`/rotations/methodology has no serious or critical violations in ${colorScheme} mode`, async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
    await page.goto('/rotations/methodology', { waitUntil: 'load' });
    await expect(page.locator('main')).toBeVisible();
    await expect(page.locator('h1')).toContainText('methodology');

    const results = await new AxeBuilder({ page })
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    const blocking = results.violations
      .filter((v) => BLOCKING.has(v.impact ?? ''))
      .map((v) => ({
        id: v.id,
        impact: v.impact,
        nodes: v.nodes.map((n) => `${n.target.join(' ')} :: ${n.failureSummary?.split('\n')[1] ?? ''}`),
      }));
    expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
  });
}

test('/rotations/methodology renders its main headings and the freshness line', async ({ page }) => {
  await page.goto('/rotations/methodology', { waitUntil: 'load' });
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Rotation analysis: methodology');
  await expect(page.locator('main h2')).toHaveText(METHODOLOGY_SECTIONS);
  await expect(page.getByTestId('rotation-methodology-as-of')).toContainText(/Updated \d{4}-\d{2}-\d{2} .*Source:/);
  await expect(page.getByRole('table', { name: /Minimum shared minutes/ })).toBeVisible();
  await page.getByRole('link', { name: /Rotation analysis/ }).first().click();
  await expect(page).toHaveURL(/\/rotations\/?$/);
});

// Launch (NBA_analytics#323), hub nav (front-office#277): Rotations is a tab of the
// Players hub, so from /clutch the hub tab bar navigates to /rotations.
test('the Players hub Rotations tab navigates to /rotations', async ({ page }) => {
  await page.goto('/clutch', { waitUntil: 'load' });
  const tabs = page.getByTestId('hub-tabs');
  const link = tabs.getByRole('link', { name: 'Rotations' });
  await expect(link).toBeVisible();
  await link.click();
  await expect(page).toHaveURL(/\/rotations\/?$/);
  await expect(page.locator('h1')).toBeVisible();
  await expect(page.getByTestId('hub-tabs').getByRole('link', { name: 'Rotations' })).toHaveAttribute('aria-current', 'page');
  await expect(page.locator('aside nav[aria-label="Main navigation"] a[aria-current="page"]')).toHaveAttribute('data-hub', 'players');
});

// Game flow on the rotation game panel comes from the saved flow archive, so a game whose
// detail file has no game_flow still shows a chart (IND vs NYK, 2026-11-13).
test('/rotations/ind game panel shows a game flow chart for 2026-11-13, not the unavailable note', async ({ page }) => {
  test.skip(!isPublished('ind_map.json'), 'IND rotation map is not committed');
  test.setTimeout(120_000);
  await page.goto('/rotations/ind/', { waitUntil: 'load' });
  await page.getByTestId('rotation-map').getByLabel('Show').selectOption('401909296');
  await expect(page.getByTestId('rotation-game-panel')).toBeVisible();
  await expect(page.getByTestId('game-flow-chart')).toBeVisible({ timeout: 30_000 });
  await expect(page.getByTestId('game-flow-unavailable')).toHaveCount(0);
});
