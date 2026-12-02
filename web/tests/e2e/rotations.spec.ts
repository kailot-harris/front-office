/**
 * Rotation analysis routes (NBA_analytics#298): /rotations and a pilot team page
 * render under the site's basePath and have no serious or critical axe
 * violations in light and dark mode (same gate as axe.spec.ts).
 * The built site has no map file yet (NBA_analytics#300), so the team page's
 * rotation map slot shows the empty state; it gets its own scoped axe check.
 * The filled map is covered by tests/components/RotationMap.test.tsx.
 */
import { expect, test } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { ROTATION_DATA_MISSING_MESSAGE } from '../../lib/rotationsConfig';

const ROUTES = ['/rotations', '/rotations/nyk'] as const;
const BLOCKING = new Set(['serious', 'critical']);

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

    test(`/rotations/nyk map slot shows the empty state with no violations in ${colorScheme} mode`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
      await page.goto('/rotations/nyk', { waitUntil: 'load' });
      const slot = page.getByRole('region', { name: 'Rotation map' });
      await expect(slot).toBeVisible();
      await expect(slot.getByTestId('rotation-map-missing')).toHaveText('Rotation data has not been published yet.');
      await expect(slot.getByRole('table')).toHaveCount(0);

      const results = await new AxeBuilder({ page })
        .include('[data-testid="slot-rotation-map"]')
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
        .analyze();
      const blocking = results.violations.filter((v) => BLOCKING.has(v.impact ?? '')).map((v) => v.id);
      expect(blocking).toEqual([]);
    });
  });
}

// Insight cards slot (NBA_analytics#301). Until the pipeline publishes
// <team>_cards.json the built site shows the slot's not-published state, so
// that is what is checked here, scoped to the slot, in both colour schemes.
for (const colorScheme of ['light', 'dark'] as const) {
  test(`/rotations/nyk insight cards slot (no cards file) has no serious or critical violations in ${colorScheme} mode`, async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
    await page.goto('/rotations/nyk', { waitUntil: 'load' });
    const slot = page.getByTestId('slot-insight-cards');
    await expect(slot.getByRole('heading', { name: 'Insight cards' })).toBeVisible();
    await expect(slot.getByTestId('rotation-cards-missing')).toHaveText(ROTATION_DATA_MISSING_MESSAGE);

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

// Explorer slot (NBA_analytics#304). The built site has no stints files, so the
// explorer fetches data/rotations/nyk_stints_<season>.json under the basePath,
// gets a 404 and shows the not-published state. That state is checked here,
// scoped to the slot, in both colour schemes; the filled explorer is covered by
// tests/components/RotationExplorer.test.tsx with the real parity fixture.
for (const colorScheme of ['light', 'dark'] as const) {
  test(`/rotations/nyk explorer slot (no stints file) has no serious or critical violations in ${colorScheme} mode`, async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
    await page.goto('/rotations/nyk?season=2025-26&on=1,2#explorer', { waitUntil: 'load' });
    const slot = page.locator('section#explorer');
    await expect(slot.getByRole('heading', { name: 'Explorer' })).toBeVisible();
    await expect(slot.getByTestId('rotation-explorer-missing')).toHaveText(ROTATION_DATA_MISSING_MESSAGE);
    await expect(slot.getByTestId('rotation-explorer-season')).toHaveValue('2025-26');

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

test('the landing page links the pilot team and the methodology page', async ({ page }) => {
  await page.goto('/rotations', { waitUntil: 'load' });
  await expect(page.getByTestId('rotation-team-tile')).toHaveCount(30);
  await page.getByRole('link', { name: /New York Knicks/ }).click();
  await expect(page).toHaveURL(/\/rotations\/nyk\/?$/);
  await expect(page.locator('h1')).toContainText('New York Knicks');
  await expect(page.getByRole('region', { name: 'Rotation map' })).toBeVisible();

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
  'Minute floors',
  'Raw vs adjusted, and why the explorer is raw',
  'Sample tiers in the explorer',
  'Data and refresh',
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

test('/rotations/methodology renders its main headings and the "as of" line', async ({ page }) => {
  await page.goto('/rotations/methodology', { waitUntil: 'load' });
  await expect(page.getByRole('heading', { level: 1 })).toHaveText('Rotation analysis: methodology');
  await expect(page.locator('main h2')).toHaveText(METHODOLOGY_SECTIONS);
  await expect(page.getByTestId('rotation-methodology-as-of')).toContainText('Rotation data as of:');
  await expect(page.getByRole('table', { name: /Minimum shared minutes/ })).toBeVisible();
  await page.getByRole('link', { name: /Rotation analysis/ }).first().click();
  await expect(page).toHaveURL(/\/rotations\/?$/);
});

// Launch (NBA_analytics#323): the desktop sidebar's Rotations entry, in the
// Player group straight after True Clutch Index, navigates to /rotations.
test('the sidebar Rotations link navigates to /rotations', async ({ page }) => {
  await page.goto('/clutch', { waitUntil: 'load' });
  const sidebar = page.locator('aside');
  const link = sidebar.getByRole('link', { name: /Rotations/ });
  await expect(link).toBeVisible();
  await link.click();
  await expect(page).toHaveURL(/\/rotations\/?$/);
  await expect(page.locator('h1')).toBeVisible();
  await expect(sidebar.getByRole('link', { name: /Rotations/ })).toHaveAttribute('aria-current', 'page');
});
