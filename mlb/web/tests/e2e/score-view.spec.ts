import fs from 'fs';
import path from 'path';
import { expect, test, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * Raw / Percentile / z-score switcher on the MLB Players page (front-office#385), on the
 * static export: Raw by default and unchanged (old columns, composite z-score and the rose
 * OUTLIER badge, no score cell or tooltip), each view picked with the switcher and kept after
 * a reload (localStorage fo:score-view), the leader cards and the player panel following the
 * view, keyboard use, axe in every view (the light and dark projects), and no hydration
 * warning. Expected figures are read from the published files at run time.
 */
const DATA_DIR = path.join(__dirname, '..', '..', 'public', 'data');
const PROJECTIONS = JSON.parse(fs.readFileSync(path.join(DATA_DIR, 'projections_season_players.json'), 'utf8')) as Array<
  Record<string, unknown>
>;
/** A batter whose projected wOBA is an outlier within his position group. */
const BATTER = PROJECTIONS.find(
  (p) => p.player_type === 'Batter' && typeof p.proj_woba_z_position === 'number' && (p.proj_woba_z_position as number) >= 2 && p.is_outlier === true,
)!;
/** The switcher goes live on 2026-12-16 (ScoreViewContext SCORE_VIEW_LAUNCH); these run after it. */
const BEFORE_LAUNCH = new Date('2026-12-15T12:00:00-05:00');
const AFTER_LAUNCH = new Date('2026-12-17T12:00:00-05:00');
const BLOCKING = new Set(['serious', 'critical']);
const VIEWS = [
  { value: 'raw', label: 'Raw' },
  { value: 'percentile', label: 'Percentile' },
  { value: 'z', label: 'z-score' },
] as const;

const playersTable = (page: Page) => page.locator('table').filter({ has: page.locator('thead th', { hasText: 'Park Factor' }) });
const switcher = (page: Page) => page.getByRole('group', { name: 'Show' });

/**
 * Ready signals for /players, waited for before asserting (busy CI runners,
 * MLB-Analytics#269). The switcher mounts only on the client, after the
 * launch-date check, so its group appearing is the page's ready signal for
 * the view. The player panel renders its body with data-player-id only once
 * the player's files are loaded and joined. waitFor() is bounded by the test
 * timeout, like a navigation; the expect() calls after it keep their 5 s.
 */
const waitForSwitcher = (page: Page) => switcher(page).waitFor();
const waitForPlayerPanel = (page: Page, playerId: string) =>
  page.getByTestId('detail-panel').locator(`[data-testid="player-panel"][data-player-id="${playerId}"]`).waitFor();

/** Pick a view with the switcher; retried until hydration has wired the radios. */
async function pick(page: Page, label: string) {
  const radio = switcher(page).getByRole('radio', { name: label });
  await expect(async () => {
    await switcher(page).locator('label', { hasText: label }).click();
    await expect(radio).toBeChecked({ timeout: 1_000 });
  }).toPass({ timeout: 60_000 });
}

/** Search for the batter; retried until hydration and the full roster are in. */
async function findBatter(page: Page) {
  const search = page.getByPlaceholder(/search batter name/i);
  await expect(async () => {
    await search.fill('');
    await search.fill(BATTER.player_name as string);
    await expect(playersTable(page).locator('tbody tr')).toHaveCount(1, { timeout: 1_000 });
  }).toPass({ timeout: 60_000 });
}

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('Players score view switcher before launch', () => {
  test('before 2026-12-16 /players has no switcher and ignores a stored view', async ({ page }) => {
    await page.clock.setFixedTime(BEFORE_LAUNCH);
    await page.addInitScript(() => window.localStorage.setItem('fo:score-view', 'z'));
    await page.goto('/players/', { waitUntil: 'networkidle' });
    await expect(page.getByTestId('league-leaders')).toBeVisible();
    await expect(page.getByTestId('score-view-switcher')).toHaveCount(0);
    await expect(page.locator('.fo-ss-cell')).toHaveCount(0);
    await expect(page.getByTestId('leader-z')).toHaveCount(0);
    await expect(page.getByTestId('players-score-note')).toHaveCount(0);
  });
});

test.describe('Players score view switcher', () => {
  test.beforeEach(async ({ page }) => {
    await page.clock.setFixedTime(AFTER_LAUNCH);
  });

  test('Raw is the default and unchanged: composite z-score and the OUTLIER badge, no score cells', async ({ page }) => {
    await page.goto('/players/', { waitUntil: 'networkidle' });
    await waitForSwitcher(page);
    await expect(switcher(page).getByRole('radio', { name: 'Raw' })).toBeChecked();
    const headers = await playersTable(page).locator('thead th').allTextContents();
    expect(headers.map((h) => h.trim())).toEqual([
      'Player', 'Spatial Map', 'Club / Role', 'Proj PA', 'Park Factor', 'Raw wOBA', 'Pooled wOBA', 'Pooled ISO',
      'K% / BB%', 'Bayes Shrink', 'Z-Score / Outlier',
    ]);
    await expect(page.locator('.fo-ss-cell')).toHaveCount(0);
    await expect(page.getByTestId('leader-percentile-note')).toHaveCount(0);
    await expect(page.getByTestId('leader-early-read')).toHaveCount(0);
    await findBatter(page);
    const row = playersTable(page).locator('tbody tr').first();
    await expect(row).toContainText('OUTLIER');
    const cz = BATTER.composite_zscore as number;
    await expect(row).toContainText(`${cz > 0 ? '+' : ''}${cz.toFixed(2)}σ`);
  });

  test('each view shows the batter as expected and survives a reload', async ({ page }) => {
    test.setTimeout(150_000);
    await page.goto('/players/', { waitUntil: 'networkidle' });
    const value = (BATTER.proj_woba as number).toFixed(3);
    const z = `z +${(BATTER.proj_woba_z_position as number).toFixed(2)}`;

    // Raw last: picking the view that is already checked changes nothing to store.
    for (const v of [VIEWS[1], VIEWS[2], VIEWS[0]]) {
      await pick(page, v.label);
      expect(await page.evaluate(() => window.localStorage.getItem('fo:score-view'))).toBe(v.value);
      await page.reload({ waitUntil: 'networkidle' });
      await expect(switcher(page).getByRole('radio', { name: v.label })).toBeChecked();
      await findBatter(page);
      const row = playersTable(page).locator('tbody tr').first();
      const cell = row.getByTestId('players-proj_woba');
      if (v.value === 'raw') {
        await expect(cell).toHaveCount(0);
        await expect(row).toContainText('OUTLIER');
      } else if (v.value === 'percentile') {
        await expect(cell).toContainText(value);
        await expect(cell).toContainText('projected');
        await expect(cell).not.toContainText('z +');
        await expect(row).not.toContainText('OUTLIER');
      } else {
        await expect(cell).toContainText(`${value} · ${z}`);
        await expect(cell.getByRole('img', { name: /^Outlier: .* above other / })).toBeVisible();
      }
    }
  });

  test('the leader cards and the player panel follow the view', async ({ page }) => {
    test.setTimeout(150_000);
    await page.goto(`/players/?player=${BATTER.player_id}`, { waitUntil: 'networkidle' });
    const panel = page.getByTestId('detail-panel');
    await waitForPlayerPanel(page, BATTER.player_id as string);
    await expect(panel.getByTestId('player-section-rating')).toContainText('Composite z-score');
    await expect(panel.getByTestId('player-projection-percentiles')).toHaveCount(0);
    await page.keyboard.press('Escape');
    await expect(panel).toHaveCount(0);

    await waitForSwitcher(page);
    await pick(page, 'z-score');
    await expect(page.getByTestId('leader-card-k_pct').getByTestId('leader-z').first()).toHaveText(/^z [+−]\d\.\d\d$/);
    await expect(page.getByTestId('leader-card-hr').getByTestId('leader-early-read').first()).toBeVisible();
    await expect(page.getByTestId('leader-card-avg').getByTestId('leader-z')).toHaveCount(0);
    await page.goto(`/players/?player=${BATTER.player_id}`, { waitUntil: 'networkidle' });
    await waitForPlayerPanel(page, BATTER.player_id as string);
    await expect(panel.getByTestId('player-panel-proj_woba')).toContainText(
      `· z +${(BATTER.proj_woba_z_position as number).toFixed(2)}`,
      // The panel fetches the projection block on open; the large page can be slow here.
      { timeout: 30_000 },
    );
    await expect(panel.getByTestId('player-section-rating')).not.toContainText('Composite z-score');
  });

  test('the switcher is labelled and works from the keyboard', async ({ page }) => {
    await page.goto('/players/', { waitUntil: 'networkidle' });
    const group = switcher(page);
    await expect(group).toBeVisible();
    await expect(group.getByRole('radio')).toHaveCount(3);
    const raw = group.getByRole('radio', { name: 'Raw' });
    await expect(async () => {
      await raw.focus();
      await expect(raw).toBeFocused({ timeout: 1_000 });
      await page.keyboard.press('ArrowRight');
      await expect(group.getByRole('radio', { name: 'Percentile' })).toBeChecked({ timeout: 1_000 });
    }).toPass({ timeout: 60_000 });
    await page.keyboard.press('ArrowRight');
    await expect(group.getByRole('radio', { name: 'z-score' })).toBeChecked();
    for (const v of VIEWS) {
      const box = await group.locator('label', { hasText: v.label }).boundingBox();
      expect(box!.width).toBeGreaterThanOrEqual(24);
      expect(box!.height).toBeGreaterThanOrEqual(24);
    }
  });

  test('no hydration warning on /players with a stored view', async ({ page }) => {
    const messages: string[] = [];
    page.on('console', (m) => {
      if (m.type() === 'error' || m.type() === 'warning') messages.push(m.text());
    });
    page.on('pageerror', (e) => messages.push(e.message));
    await page.addInitScript(() => window.localStorage.setItem('fo:score-view', 'z'));
    await page.goto('/players/', { waitUntil: 'networkidle' });
    await waitForSwitcher(page);
    await expect(switcher(page).getByRole('radio', { name: 'z-score' })).toBeChecked();
    const hydration = messages.filter((m) => /hydrat|did not match|server rendered HTML|Minified React error #(418|423|425)/i.test(m));
    expect(hydration).toEqual([]);
  });

  for (const v of VIEWS) {
    test(`axe passes in the ${v.label} view`, async ({ page }) => {
      test.setTimeout(180_000);
      await page.emulateMedia({ reducedMotion: 'reduce' });
      await page.addInitScript((value) => window.localStorage.setItem('fo:score-view', value), v.value);
      await page.goto('/players/', { waitUntil: 'networkidle' });
      await expect(switcher(page).getByRole('radio', { name: v.label })).toBeChecked();
      const results = await new AxeBuilder({ page })
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
        .analyze();
      const blocking = results.violations
        .filter((x) => BLOCKING.has(x.impact ?? ''))
        .map((x) => ({ id: x.id, impact: x.impact, nodes: x.nodes.slice(0, 5).map((n) => n.target.join(' ')) }));
      expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
    });
  }

});
