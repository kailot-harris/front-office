import fs from 'fs';
import path from 'path';
import { expect, test, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * Raw / Percentile / z-score switcher on the Players hub (front-office#384, WNBA port of
 * NBA_analytics#475), on the static export: Raw by default with the old columns, the old
 * rose OUTLIER pill and "|z| > 2.0" (unchanged on WNBA), each view picked
 * with the switcher and kept after a reload (localStorage fo:score-view), keyboard use,
 * axe in every view in light and dark (same tags and serious/critical gate as
 * axe.spec.ts), and no hydration warning.
 */
// The static export is served under the app's basePath, as in a11y.spec.ts.
const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;
const DATA_DIR = path.join(__dirname, '..', '..', 'public', 'data');
const PROJECTIONS = JSON.parse(fs.readFileSync(path.join(DATA_DIR, 'projections_season_players.json'), 'utf8')) as Array<
  Record<string, unknown>
>;
const WILSON = PROJECTIONS.find((p) => p.player_name === "A'ja Wilson")!;
const BLOCKING = new Set(['serious', 'critical']);
const VIEWS = [
  { value: 'raw', label: 'Raw' },
  { value: 'percentile', label: 'Percentile' },
  { value: 'z', label: 'z-score' },
] as const;

/** The projections table (the leaders' methods note has a table too). */
const playersTable = (page: Page) => page.locator('table').filter({ has: page.locator('thead th', { hasText: 'MPG' }) });
const switcher = (page: Page) => page.getByRole('group', { name: 'Show' });

/** Pick a view with the switcher; retried until hydration has wired the radios. */
async function pick(page: Page, label: string) {
  const radio = switcher(page).getByRole('radio', { name: label });
  await expect(async () => {
    await switcher(page).locator('label', { hasText: label }).click();
    await expect(radio).toBeChecked({ timeout: 1_000 });
  }).toPass({ timeout: 60_000 });
}

/** Search for A'ja Wilson; retried until hydration has wired the input. */
async function findWilson(page: Page) {
  const search = page.getByPlaceholder(/search player/i);
  await expect(async () => {
    await search.fill('');
    await search.fill("A'ja Wilson");
    await expect(playersTable(page).locator('tbody tr')).toHaveCount(1, { timeout: 1_000 });
  }).toPass({ timeout: 60_000 });
}

test.use({ viewport: { width: 1440, height: 900 } });

// The switcher goes live on SCORE_VIEW_LAUNCH (2026-12-16, ScoreViewContext); the page
// clock is set either side of it.
const BEFORE_LAUNCH = new Date('2026-12-15T12:00:00-05:00');
const AFTER_LAUNCH = new Date('2026-12-17T12:00:00-05:00');

test('before the launch date: no switcher, raw page even with a stored view', async ({ page }) => {
  await page.clock.setFixedTime(BEFORE_LAUNCH);
  await page.addInitScript(() => window.localStorage.setItem('fo:score-view', 'percentile'));
  await page.goto(`${BASE}/players/`, { waitUntil: 'networkidle' });
  await expect(page.getByTestId('league-leaders')).toBeVisible();
  await expect(page.getByTestId('score-view-switcher')).toHaveCount(0);
  await expect(page.locator('.fo-ss-cell, .fo-outlier')).toHaveCount(0);
  await expect(page.getByTestId('leader-percentile')).toHaveCount(0);
  await expect(page.getByText('Status / Outlier')).toBeVisible();
});

test.describe('Players hub score view switcher', () => {
  test.beforeEach(async ({ page }) => {
    await page.clock.setFixedTime(AFTER_LAUNCH);
  });

  test('Raw is the default: the old columns, the PRA z-score and the rose pill; no percentile, marker or tooltip', async ({ page }) => {
    await page.goto(`${BASE}/players/`, { waitUntil: 'networkidle' });
    await expect(switcher(page).getByRole('radio', { name: 'Raw' })).toBeChecked();
    const headers = await playersTable(page).locator('thead th').allInnerTexts();
    expect(headers.map((h) => h.trim())).toEqual([
      'Rank', 'Player', 'Team', 'Pos', 'Games', 'MPG', 'PTS/G', 'REB/G', 'AST/G', 'PRA z-score', 'Status / Outlier', 'Uncertainty',
    ]);
    await expect(page.locator('[role="tooltip"]')).toHaveCount(0);
    await expect(page.locator('.fo-ss-cell')).toHaveCount(0);
    await expect(page.locator('.fo-outlier')).toHaveCount(0);
    await expect(page.getByText('Statistical Outliers (|z| > 2.0)')).toBeVisible();
    await findWilson(page);
    const row = playersTable(page).locator('tbody tr').first();
    await expect(row.locator('td').nth(9)).toHaveText(`+${(WILSON.pra_zscore as number).toFixed(2)}`);
    await expect(row.locator('td').nth(1)).toContainText('OUTLIER');
    await expect(row.locator('td').nth(10)).toHaveText('|z| > 2.0');
  });

  test("each view shows A'ja Wilson as expected and survives a reload", async ({ page }) => {
    test.setTimeout(120_000);
    await page.goto(`${BASE}/players/`, { waitUntil: 'networkidle' });
    const proj = (WILSON.proj_pra as number).toFixed(1);
    const z = `z +${(WILSON.proj_pra_z_position as number).toFixed(2)}`;

    // Raw last: picking the view that is already checked changes nothing to store.
    for (const v of [VIEWS[1], VIEWS[2], VIEWS[0]]) {
      await pick(page, v.label);
      expect(await page.evaluate(() => window.localStorage.getItem('fo:score-view'))).toBe(v.value);
      await page.reload({ waitUntil: 'networkidle' });
      // The stored choice comes back after mount.
      await expect(switcher(page).getByRole('radio', { name: v.label })).toBeChecked();
      await findWilson(page);
      const row = playersTable(page).locator('tbody tr').first();
      if (v.value === 'raw') {
        await expect(row.locator('td').nth(9)).toHaveText(`+${(WILSON.pra_zscore as number).toFixed(2)}`);
        await expect(row).toContainText('OUTLIER');
        await expect(row.getByTestId('players-pra')).toHaveCount(0);
      } else if (v.value === 'percentile') {
        const cell = row.getByTestId('players-pra');
        await expect(cell).toContainText(proj);
        await expect(cell.getByTestId('players-pra-ordinal')).toHaveText('98th percentile');
        await expect(row).not.toContainText('OUTLIER');
        await expect(cell).not.toContainText('z +');
      } else {
        const cell = row.getByTestId('players-pra');
        await expect(cell).toContainText(`${proj} · ${z}`);
        await expect(cell.getByTestId('players-pra-z')).toHaveText(`· ${z}`);
        await expect(cell.getByRole('img', { name: /^Outlier: .* other centers$/ })).toBeVisible();
      }
    }
  });

  test('the leader cards and the player panel follow the view', async ({ page }) => {
    test.setTimeout(120_000);
    await page.goto(`${BASE}/players/?player=${WILSON.player_id}`, { waitUntil: 'networkidle' });
    const panel = page.getByTestId('detail-panel');
    await expect(panel.getByTestId('player-section-rating')).toContainText('PRA z-score');
    await expect(panel.getByTestId('player-section-rating')).toContainText('OUTLIER |z| > 2.0');
    await expect(panel.getByTestId('player-projection-percentiles')).toHaveCount(0);
    await page.keyboard.press('Escape');
    await expect(panel).toHaveCount(0);

    await pick(page, 'z-score');
    await expect(page.getByTestId('leader-card-pts').getByTestId('leader-z').first()).toHaveText(/^z [+−]\d\.\d\d$/);
    await page.goto(`${BASE}/players/?player=${WILSON.player_id}`, { waitUntil: 'networkidle' });
    await expect(panel.getByTestId('player-panel-proj_pra')).toContainText(`· z +${(WILSON.proj_pra_z_position as number).toFixed(2)}`);
  });

  test('the switcher is labelled and works from the keyboard', async ({ page }) => {
    await page.goto(`${BASE}/players/`, { waitUntil: 'networkidle' });
    const group = switcher(page);
    await expect(group).toBeVisible();
    await expect(group.getByRole('radio')).toHaveCount(3);
    const raw = group.getByRole('radio', { name: 'Raw' });
    // Tab order reaches the checked radio; arrows move between options.
    await expect(async () => {
      await raw.focus();
      await expect(raw).toBeFocused({ timeout: 1_000 });
      await page.keyboard.press('ArrowRight');
      await expect(group.getByRole('radio', { name: 'Percentile' })).toBeChecked({ timeout: 1_000 });
    }).toPass({ timeout: 60_000 });
    await page.keyboard.press('ArrowRight');
    await expect(group.getByRole('radio', { name: 'z-score' })).toBeChecked();
    await expect(page.getByTestId('players-pra-z-header')).toBeVisible();
    // Each option's target is at least 24 x 24.
    for (const v of VIEWS) {
      const box = await group.locator('label', { hasText: v.label }).boundingBox();
      expect(box!.width).toBeGreaterThanOrEqual(24);
      expect(box!.height).toBeGreaterThanOrEqual(24);
    }
    // Keyboard from the page start: Tab lands on the group within the first stops.
    await page.evaluate(() => window.localStorage.removeItem('fo:score-view'));
    await page.goto(`${BASE}/players/`, { waitUntil: 'networkidle' });
    let reached = false;
    for (let i = 0; i < 40 && !reached; i++) {
      await page.keyboard.press('Tab');
      reached = await page.evaluate(() => (document.activeElement as HTMLInputElement | null)?.name?.startsWith('score-view') ?? false);
    }
    expect(reached).toBe(true);
    const snapshot = await group.ariaSnapshot();
    console.log(`[score-view] aria snapshot:\n${snapshot}`);
    expect(snapshot).toContain('group "Show"');
    expect(snapshot).toContain('radio "Raw" [checked]');
    expect(snapshot).toContain('radio "Percentile"');
    expect(snapshot).toContain('radio "z-score"');
  });

  test('no hydration warning on /players, with a stored view', async ({ page }) => {
    const messages: string[] = [];
    page.on('console', (m) => {
      if (m.type() === 'error' || m.type() === 'warning') messages.push(m.text());
    });
    page.on('pageerror', (e) => messages.push(e.message));
    await page.addInitScript(() => window.localStorage.setItem('fo:score-view', 'z'));
    await page.goto(`${BASE}/players/`, { waitUntil: 'networkidle' });
    await expect(switcher(page).getByRole('radio', { name: 'z-score' })).toBeChecked();
    const hydration = messages.filter((m) => /hydrat|did not match|server rendered HTML|Minified React error #(418|423|425)/i.test(m));
    console.log(`[score-view] console errors/warnings: ${messages.length}; hydration: ${hydration.length}`);
    expect(hydration).toEqual([]);
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    for (const v of VIEWS) {
      test(`axe passes in the ${v.label} view (${colorScheme})`, async ({ page }) => {
        // Large prerendered page plus a full axe pass, as in axe.spec.ts.
        test.setTimeout(180_000);
        await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
        await page.addInitScript((value) => window.localStorage.setItem('fo:score-view', value), v.value);
        await page.goto(`${BASE}/players/`, { waitUntil: 'networkidle' });
        await expect(switcher(page).getByRole('radio', { name: v.label })).toBeChecked();
        const results = await new AxeBuilder({ page })
          .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
          .analyze();
        const blocking = results.violations
          .filter((x) => BLOCKING.has(x.impact ?? ''))
          .map((x) => ({ id: x.id, impact: x.impact, nodes: x.nodes.slice(0, 5).map((n) => n.target.join(' ')) }));
        console.log(`[score-view] axe ${v.value} ${colorScheme}: ${results.violations.length} violations, ${blocking.length} serious/critical, ${results.passes.length} passes`);
        expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
      });
    }
  }
});
