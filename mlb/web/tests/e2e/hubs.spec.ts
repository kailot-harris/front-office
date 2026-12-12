/**
 * Hub navigation (front-office#270 / #280): every old URL still loads, as a tab of its
 * hub, with the right hub current in the sidebar and the right tab current in the tab
 * bar. The sidebar carries at most 7 MLB links (home + 5 hubs, deduplicated).
 * MLB's Today hub has one tab (Matchups), so /matchups shows no tab bar.
 */
import { test, expect } from '@playwright/test';

// [path, hub id, active tab label, or null when the hub has a single tab]
const CASES: [string, string, string | null][] = [
  ['/', 'standings-playoffs', 'Standings'],
  ['/methodology', 'standings-playoffs', 'Standings'],
  ['/teams', 'standings-playoffs', 'Teams'],
  ['/playoffs', 'standings-playoffs', 'Playoff Simulator'],
  ['/postseason', 'standings-playoffs', 'Postseason'],
  ['/matchups', 'today', null],
  ['/matchups/methodology', 'today', null],
  ['/players', 'players', 'Ratings'],
  ['/player-dna', 'players', 'Play Style'],
  ['/clutch', 'players', 'Clutch'],
  ['/spatial', 'players', 'Spatial Charts'],
  ['/rotation-bullpen', 'players', 'Rotation & Bullpen'],
  ['/cap-sheet', 'roster-payroll', 'Payroll & Cap'],
  ['/offseason', 'roster-payroll', 'Offseason'],
  ['/offseason/methodology', 'roster-payroll', 'Offseason'],
  ['/coaches', 'roster-payroll', 'Coaching'],
  ['/diagnostics', 'model', 'Diagnostics'],
  ['/variants', 'model', 'Variants'],
  ['/variants/methodology', 'model', 'Variants'],
  ['/retrospective', 'model', 'Retrospective'],
  ['/gallery', 'model', 'Gallery'],
];

for (const [path, hub, tab] of CASES) {
  test(`${path} opens in the ${hub} hub${tab ? ` on the ${tab} tab` : ''}`, async ({ page }) => {
    const res = await page.goto(path, { waitUntil: 'load' });
    expect(res?.status()).toBeLessThan(400);

    const current = page.locator('aside nav[aria-label="Main navigation"] a[aria-current="page"]');
    await expect(current).toHaveCount(1);
    await expect(current).toHaveAttribute('data-hub', hub);

    const bar = page.getByTestId('hub-tabs');
    if (tab === null) {
      await expect(bar).toHaveCount(0);
      return;
    }
    await expect(bar).toHaveAttribute('data-hub', hub);
    await expect(bar.locator('a[aria-current="page"]')).toHaveText(tab);

    // The tab bar sits above the page heading.
    const barBox = await bar.boundingBox();
    const h1Box = await page.locator('main h1').first().boundingBox();
    expect(barBox && h1Box && barBox.y + barBox.height <= h1Box.y + 1).toBe(true);
  });
}

test('the sidebar has at most 7 MLB links', async ({ page }) => {
  await page.goto('/', { waitUntil: 'load' });
  const hrefs = await page.locator('aside:has(nav) a[href]').evaluateAll((els) =>
    Array.from(
      new Set(
        els
          .filter((a) => !a.closest('nav[aria-label="Switch sport"]'))
          .map((a) => new URL((a as HTMLAnchorElement).href).pathname),
      ),
    ).filter((p) => !/^\/front-office\/?$/.test(p)),
  );
  expect(hrefs.length).toBeGreaterThan(0);
  expect(hrefs.length).toBeLessThanOrEqual(7);
});

test('the collapsed icon strip shows one icon per hub with its name as tooltip', async ({ page }) => {
  await page.addInitScript(() => window.localStorage.setItem('fo-sidebar-collapsed', '1'));
  await page.goto('/matchups', { waitUntil: 'load' });
  const rail = page.getByTestId('sidebar-rail');
  await expect(rail).toBeVisible();
  const titles = await rail.locator('nav a').evaluateAll((els) => els.map((a) => a.getAttribute('title')));
  expect(titles).toEqual(['Today', 'Standings & Playoffs', 'Players', 'Roster & Payroll', 'Model']);
});

test.describe('phone drawer', () => {
  test.use({ viewport: { width: 390, height: 844 } });

  test('lists the 5 hubs, and a hub tab bar reaches the other pages', async ({ page }) => {
    await page.goto('/', { waitUntil: 'load' });
    await page.getByRole('button', { name: 'Toggle navigation menu' }).click();
    const drawer = page.getByRole('dialog');
    const hubs = await drawer.locator('nav[aria-label="Main navigation"] a[data-hub]').allTextContents();
    expect(hubs.map((h) => h.trim())).toEqual(['Today', 'Standings & Playoffs', 'Players', 'Roster & Payroll', 'Model']);
    // Each hop waits for the page it lands on to be ready before asserting or
    // clicking on. The app router changes the URL only once the next page has
    // rendered, and /players is heavy: its client fetches the full roster
    // (projections_season_players.json, several MB) and shows "Loading full
    // ... roster" until it is parsed and drawn. On a busy CI runner either
    // step could outlast the 5 s an expect() polls. waitFor() is bounded by
    // the test timeout, like a navigation.
    await drawer.getByRole('link', { name: /^players$/i }).click();
    await page.getByTestId('players-row').first().waitFor({ state: 'attached' });
    await expect(page).toHaveURL(/\/players\/?$/);
    await page.getByRole('status').filter({ hasText: /Loading full .* roster/ }).waitFor({ state: 'detached' });

    const tabs = page.getByTestId('hub-tabs');
    const spatial = tabs.getByRole('link', { name: /spatial charts/i });
    await spatial.scrollIntoViewIfNeeded();
    await spatial.click();
    await tabs.locator('a[aria-current="page"]', { hasText: /spatial charts/i }).waitFor();
    await expect(page).toHaveURL(/\/spatial\/?$/);
    await expect(tabs.getByRole('link', { name: /spatial charts/i })).toHaveAttribute('aria-current', 'page');
  });
});
