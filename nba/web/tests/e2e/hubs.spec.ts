/**
 * Hub navigation (front-office#270 / #277): every old URL still loads, as a tab of its
 * hub, with the right hub current in the sidebar and the right tab current in the tab
 * bar. The sidebar carries at most 7 NBA links (home + 5 hubs, deduplicated).
 */
import { test, expect } from '@playwright/test';

// [path, hub id, active tab label]
const CASES: [string, string, string][] = [
  ['/', 'standings-playoffs', 'Standings'],
  ['/methodology', 'standings-playoffs', 'Standings'],
  // /teams redirects to the standings table (/?tab=table); NBA has no Teams tab.
  ['/teams', 'standings-playoffs', 'Standings'],
  ['/playoffs', 'standings-playoffs', 'Playoff Simulator'],
  ['/postseason', 'standings-playoffs', 'Postseason'],
  ['/matchups', 'today', 'Matchups'],
  ['/matchups/methodology', 'today', 'Matchups'],
  ['/live-wall', 'today', 'Live wall'],
  ['/momentum', 'today', 'Momentum'],
  ['/momentum/methodology', 'today', 'Momentum'],
  ['/players', 'players', 'Ratings'],
  ['/players/leaders/methodology', 'players', 'Ratings'],
  ['/hot-players', 'players', 'Hot Players'],
  ['/change', 'players', 'Change'],
  ['/player-dna', 'players', 'Play Style'],
  ['/clutch', 'players', 'Clutch'],
  ['/defense', 'players', 'Defense'],
  ['/defense/methodology', 'players', 'Defense'],
  ['/rotations', 'players', 'Rotations'],
  ['/shots', 'players', 'Spatial Charts'],
  ['/cap-sheet', 'roster-payroll', 'Payroll & Cap'],
  ['/coaches', 'roster-payroll', 'Coaching'],
  ['/coaches/methodology', 'roster-payroll', 'Coaching'],
  ['/offseason', 'roster-payroll', 'Offseason'],
  ['/diagnostics', 'model', 'Diagnostics'],
  ['/diagnostics/methodology', 'model', 'Diagnostics'],
  ['/variants', 'model', 'Variants'],
  ['/variants/methodology', 'model', 'Variants'],
  ['/gallery', 'model', 'Gallery'],
];

for (const [path, hub, tab] of CASES) {
  test(`${path} opens in the ${hub} hub on the ${tab} tab`, async ({ page }) => {
    const res = await page.goto(path, { waitUntil: 'load' });
    expect(res?.status()).toBeLessThan(400);

    const current = page.locator('aside nav[aria-label="Main navigation"] a[aria-current="page"]');
    await expect(current).toHaveCount(1);
    await expect(current).toHaveAttribute('data-hub', hub);

    const bar = page.getByTestId('hub-tabs');
    await expect(bar).toHaveAttribute('data-hub', hub);
    await expect(bar.locator('a[aria-current="page"]')).toHaveText(tab);

    // The tab bar sits above the page heading.
    const barBox = await bar.boundingBox();
    const h1Box = await page.locator('main h1').first().boundingBox();
    expect(barBox && h1Box && barBox.y + barBox.height <= h1Box.y + 1).toBe(true);
  });
}

test('the sidebar has at most 7 NBA links', async ({ page }) => {
  await page.goto('/', { waitUntil: 'load' });
  const hrefs = await page.locator('aside:has(nav) a[href]').evaluateAll((els) =>
    Array.from(new Set(els.map((a) => new URL((a as HTMLAnchorElement).href).pathname)))
      .filter((p) => /^(\/front-office)?\/nba(\/|$)/.test(p)),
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
