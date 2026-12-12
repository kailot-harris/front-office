/**
 * Hub navigation (front-office#270 / #279): every old URL still loads, as a tab of its
 * hub, with the right hub current in the sidebar and the right tab current in the tab
 * bar. The sidebar carries at most 7 WNBA links (home + 5 hubs, deduplicated).
 */
import { test, expect } from '@playwright/test';
import fs from 'fs';
import path from 'path';

const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;
const FIRST_TEAM = (
  JSON.parse(
    fs.readFileSync(path.join(__dirname, '..', '..', 'public', 'data', 'projections_season_teams.json'), 'utf-8'),
  ) as { team: string }[]
)[0].team;

// [path, hub id, active tab label, or null for a one-tab hub (no tab bar)]
const CASES: [string, string, string | null][] = [
  ['/', 'standings-playoffs', 'Standings'],
  ['/methodology/', 'standings-playoffs', 'Standings'],
  // /teams/ redirects to the standings table (/?tab=table); WNBA has no Teams tab, so it
  // and the team pages under it mark Standings.
  ['/teams/', 'standings-playoffs', 'Standings'],
  [`/teams/${FIRST_TEAM}/`, 'standings-playoffs', 'Standings'],
  ['/playoffs/', 'standings-playoffs', 'Playoff Simulator'],
  ['/postseason/', 'standings-playoffs', 'Postseason'],
  ['/postseason/methodology/', 'standings-playoffs', 'Postseason'],
  // Today holds only Matchups, so it shows no tab bar.
  ['/matchups/', 'today', null],
  ['/matchups/methodology/', 'today', null],
  ['/players/', 'players', 'Ratings'],
  ['/player-dna/', 'players', 'Play Style'],
  ['/clutch/', 'players', 'Clutch'],
  ['/clutch/methodology/', 'players', 'Clutch'],
  ['/defense/', 'players', 'Defense'],
  ['/defense/methodology/', 'players', 'Defense'],
  ['/shots/', 'players', 'Spatial Charts'],
  ['/cap-sheet/', 'roster-payroll', 'Payroll & Cap'],
  ['/coaches/', 'roster-payroll', 'Coaching'],
  ['/coaches/methodology/', 'roster-payroll', 'Coaching'],
  ['/offseason/', 'roster-payroll', 'Offseason'],
  ['/offseason/methodology/', 'roster-payroll', 'Offseason'],
  ['/diagnostics/', 'model', 'Diagnostics'],
  ['/variants/', 'model', 'Variants'],
  ['/variants/methodology/', 'model', 'Variants'],
  ['/retrospective/', 'model', 'Retrospective'],
  ['/gallery/', 'model', 'Gallery'],
];

for (const [route, hub, tab] of CASES) {
  test(`${route} opens in the ${hub} hub${tab ? ` on the ${tab} tab` : ''}`, async ({ page }) => {
    const res = await page.goto(`${BASE}${route}`, { waitUntil: 'load' });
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

test('the sidebar has at most 7 WNBA links', async ({ page }) => {
  await page.goto(`${BASE}/`, { waitUntil: 'load' });
  const hrefs = await page.locator('aside:has(nav) a[href]').evaluateAll((els) =>
    Array.from(new Set(els.map((a) => new URL((a as HTMLAnchorElement).href).pathname)))
      .filter((p) => /^(\/front-office)?\/wnba(\/|$)/.test(p)),
  );
  expect(hrefs.length).toBeGreaterThan(0);
  expect(hrefs.length).toBeLessThanOrEqual(7);
});

test('the collapsed icon strip shows one icon per hub with its name as tooltip', async ({ page }) => {
  await page.addInitScript(() => window.localStorage.setItem('fo-sidebar-collapsed', '1'));
  await page.goto(`${BASE}/matchups/`, { waitUntil: 'load' });
  const rail = page.getByTestId('sidebar-rail');
  await expect(rail).toBeVisible();
  const titles = await rail.locator('nav a').evaluateAll((els) => els.map((a) => a.getAttribute('title')));
  expect(titles).toEqual(['Today', 'Standings & Playoffs', 'Players', 'Roster & Payroll', 'Model']);
});
