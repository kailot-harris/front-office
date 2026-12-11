/**
 * Site search in the app header (front-office#318, SS-2), on the static export.
 *
 * The index lives at the site root (search-index.json, SS-1 #317), which this app's export
 * does not contain, so every test serves site-search.fixture.json in its place: entries
 * from the published index (this sport's pages, teams and players; the other sports' pages
 * and teams).
 *
 * - "/" opens the search; a team, a player and a page are found and their links followed.
 * - A result in another sport is an ordinary link to that app.
 * - "/" typed in a page's own filter box stays in that box.
 * - Phone width: the search opens as a full-width sheet.
 * - No serious or critical axe violations with the search open, light and dark.
 *
 * This spec is the same in all four sport repos except for SPORT.
 */
import { expect, test, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { readFileSync } from 'node:fs';
import path from 'node:path';

const SPORT = 'wnba';
const FIXTURE = path.join(__dirname, 'site-search.fixture.json');
type Entry = { s: string; k: 'pg' | 'tm' | 'pl'; l: string; x?: string; u: string };
const ENTRIES: Entry[] = JSON.parse(readFileSync(FIXTURE, 'utf8')).e;
const mine = (k: Entry['k']) => ENTRIES.filter((e) => e.s === SPORT && e.k === k);
const TEAM = mine('tm')[0];
const PLAYER = mine('pl')[0];
const PAGE = mine('pg').find((e) => e.u.endsWith('/coaches/')) ?? mine('pg').find((e) => e.u !== `${SPORT}/`)!;
const OTHER_TEAM = ENTRIES.find((e) => e.k === 'tm' && e.s !== SPORT && !ENTRIES.some((o) => o.s === SPORT && o.l === e.l))!;
const BLOCKING = new Set(['serious', 'critical']);
const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const endsWith = (u: string) => new RegExp(`/${escape(u)}$`);

async function serveIndex(page: Page) {
  await page.route('**/search-index.json', (route) => route.fulfill({ path: FIXTURE, contentType: 'application/json' }));
}

const panel = (page: Page) => page.getByRole('dialog', { name: 'Search Front Office' });
const box = (page: Page) => panel(page).getByRole('combobox');

/** Press "/" until the search opens (the key does nothing before hydration). */
async function openWithSlash(page: Page) {
  await expect(page.getByTestId('site-search-open')).toBeVisible();
  await expect(async () => {
    await page.keyboard.press('/');
    await expect(panel(page)).toBeVisible({ timeout: 1_000 });
  }).toPass({ timeout: 20_000 });
  await expect(box(page)).toBeFocused();
}

async function searchFor(page: Page, query: string) {
  await box(page).fill(query);
  await expect(panel(page).getByRole('option').first()).toBeVisible();
}

test.describe('Site search', () => {
  test.beforeEach(async ({ page }) => {
    await serveIndex(page);
  });

  test('the index is fetched on first open, not on page load', async ({ page }) => {
    let fetched = 0;
    page.on('request', (r) => {
      if (r.url().endsWith('/search-index.json')) fetched++;
    });
    await page.goto('/');
    await expect(page.getByRole('banner').getByTestId('site-search-open')).toBeVisible();
    expect(fetched).toBe(0);
    await openWithSlash(page);
    await expect.poll(() => fetched).toBe(1);
  });

  test('"/" opens it; a team is found and Enter follows its link', async ({ page }) => {
    await page.goto('/');
    await openWithSlash(page);
    await searchFor(page, TEAM.l);
    const first = panel(page).getByRole('group', { name: 'Teams' }).getByRole('option').first();
    await expect(first).toHaveAttribute('href', endsWith(TEAM.u));
    await expect(first).toContainText(SPORT.toUpperCase());
    await box(page).press('Enter');
    await expect(page).toHaveURL(endsWith(TEAM.u));
    await expect(page.locator('main h1').first()).toBeVisible();
  });

  test('a player is found and the link opens the player', async ({ page }) => {
    await page.goto('/');
    await openWithSlash(page);
    await searchFor(page, PLAYER.l);
    const option = panel(page).getByRole('group', { name: 'Players' }).getByRole('option').first();
    await expect(option).toHaveAttribute('href', endsWith(PLAYER.u));
    await option.click();
    await expect(page).toHaveURL(endsWith(PLAYER.u));
    await expect(page.locator('main')).toBeVisible();
  });

  test('a page is found with the arrow keys and Enter opens it', async ({ page }) => {
    await page.goto('/');
    await openWithSlash(page);
    await searchFor(page, PAGE.l);
    const hrefs = await panel(page).getByRole('option').evaluateAll((els) => els.map((e) => e.getAttribute('href') ?? ''));
    const i = hrefs.findIndex((h) => h.endsWith(`/${PAGE.u}`));
    expect(i).toBeGreaterThanOrEqual(0);
    for (let n = 0; n <= i; n++) await box(page).press('ArrowDown');
    const active = await box(page).getAttribute('aria-activedescendant');
    await expect(panel(page).locator(`[id="${active}"]`)).toHaveAttribute('href', endsWith(PAGE.u));
    await box(page).press('Enter');
    await expect(page).toHaveURL(endsWith(PAGE.u));
    await expect(page.locator('main')).toBeVisible();
  });

  test('a result in another sport is an ordinary link to that app, ranked after this sport', async ({ page }) => {
    await page.goto('/');
    await openWithSlash(page);
    await searchFor(page, OTHER_TEAM.l);
    const option = panel(page).locator(`a[role="option"][data-sport="${OTHER_TEAM.s}"][data-kind="tm"]`).first();
    await expect(option).toHaveAttribute('href', endsWith(OTHER_TEAM.u));
    await expect(option).toContainText(OTHER_TEAM.s.toUpperCase());
    // This sport's teams, if any matched, come before every other sport's.
    const sports = await panel(page)
      .getByRole('group', { name: 'Teams' })
      .getByRole('option')
      .evaluateAll((els) => els.map((e) => e.getAttribute('data-sport')));
    const firstOther = sports.findIndex((s) => s !== SPORT);
    if (firstOther >= 0) expect(sports.slice(firstOther).includes(SPORT)).toBe(false);
  });

  test('Esc closes the search and returns focus to the button', async ({ page }) => {
    await page.goto('/');
    await openWithSlash(page);
    await box(page).press('Escape');
    await expect(panel(page)).toHaveCount(0);
    await expect(page.getByTestId('site-search-open')).toBeFocused();
  });

  test('"/" typed in a page filter stays in the filter', async ({ page }) => {
    // Resolve from the home page's URL: some apps serve under their basePath and only
    // redirect the bare root to it.
    await page.goto('/');
    await page.goto(new URL('coaches/', page.url()).href);
    const filter = page.locator('main input[type="text"], main input[type="search"]').first();
    await expect(filter).toBeVisible();
    await filter.click();
    await filter.pressSequentially('a/b');
    await expect(filter).toHaveValue('a/b');
    await expect(panel(page)).toHaveCount(0);
  });

  test('at phone width the search opens as a full-width sheet', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto('/');
    await page.getByTestId('site-search-open').click();
    await expect(panel(page)).toBeVisible();
    const boxRect = await panel(page).boundingBox();
    expect(boxRect).not.toBeNull();
    expect(Math.round(boxRect!.x)).toBe(0);
    expect(Math.round(boxRect!.width)).toBe(390);
    await searchFor(page, TEAM.l);
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    test(`no serious or critical axe violations with the search open (${colorScheme})`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
      await page.goto('/');
      await openWithSlash(page);
      await searchFor(page, TEAM.l.split(' ')[0]);
      await box(page).press('ArrowDown');
      const results = await new AxeBuilder({ page })
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
        .analyze();
      const blocking = results.violations
        .filter((v) => BLOCKING.has(v.impact ?? ''))
        .map((v) => ({ id: v.id, impact: v.impact, nodes: v.nodes.map((n) => n.target.join(' ')) }));
      expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
    });
  }
});
