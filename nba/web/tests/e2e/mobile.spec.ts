import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

test.describe('Mobile Viewport & Drawer Navigation', () => {
  test.use({ viewport: { width: 393, height: 851 } }); // Pixel 7 viewport

  test('mobile navigation drawer opens, displays links, and navigates', async ({ page }) => {
    await page.goto('/', { waitUntil: 'domcontentloaded' });

    // Desktop sidebar should be hidden
    const desktopSidebar = page.locator('aside');
    await expect(desktopSidebar).toBeHidden();

    // Mobile header toggle button should be visible
    const menuButton = page.getByRole('button', { name: /toggle navigation menu/i });
    await expect(menuButton).toBeVisible();

    // Open mobile drawer
    await menuButton.click();

    // The drawer lists the 5 hubs (front-office#277); Spatial Charts is a tab of Players.
    const drawer = page.getByRole('dialog');
    const playersHub = drawer.getByRole('link', { name: /^players$/i });
    await expect(playersHub).toBeVisible();
    await playersHub.click();
    await expect(page).toHaveURL(/.*\/players\/?$/);

    const tabs = page.getByTestId('hub-tabs');
    await expect(tabs).toBeVisible();
    const shotsTab = tabs.getByRole('link', { name: /spatial charts/i });
    await shotsTab.scrollIntoViewIfNeeded();
    await shotsTab.click();
    await expect(page).toHaveURL(/.*\/shots/);
    await expect(tabs.getByRole('link', { name: /spatial charts/i })).toHaveAttribute('aria-current', 'page');

    // Confirm Shots page loaded
    await expect(page.locator('h1')).toContainText(/shot/i);
  });

  test('the hub tab bar is one sideways-scrolling row with the active tab in view', async ({ page }) => {
    await page.goto('/shots', { waitUntil: 'load' });
    const row = page.getByTestId('hub-tabs').locator('div').first();
    const box = await row.evaluate((el) => {
      const tabs = Array.from(el.querySelectorAll('a'));
      const tops = new Set(tabs.map((a) => Math.round(a.getBoundingClientRect().top)));
      const active = el.querySelector('a[aria-current="page"]')!.getBoundingClientRect();
      const r = el.getBoundingClientRect();
      return { rows: tops.size, overflow: getComputedStyle(el).overflowX, inView: active.left >= r.left - 1 && active.right <= r.right + 1 };
    });
    expect(box.rows).toBe(1);
    expect(box.overflow).toBe('auto');
    expect(box.inView).toBe(true);
  });

  test('mobile pages render without horizontal overflow', async ({ page }) => {
    const mobileRoutes = ['/', '/standings', '/players', '/shots', '/cap-sheet'];

    for (const path of mobileRoutes) {
      await page.goto(path, { waitUntil: 'domcontentloaded' });
      await page.waitForTimeout(300);

      const scrollWidth = await page.evaluate(() => document.documentElement.scrollWidth);
      const clientWidth = await page.evaluate(() => document.documentElement.clientWidth);

      expect(
        scrollWidth,
        `Expected mobile ${path} scrollWidth (${scrollWidth}) <= clientWidth (${clientWidth})`
      ).toBeLessThanOrEqual(clientWidth + 2);
    }
  });

  // Percentiles on the Players table (front-office#383): visible on a phone too, with the
  // shared outlier marker named in words, and axe clean with the tooltip open (axe.spec.ts gate).
  test('players table shows the PRA percentile and a named outlier marker; axe passes with the tooltip open', async ({ page }) => {
    test.setTimeout(180_000);
    // Percentile view of the Raw / Percentile / z-score switcher (front-office#383).
    await page.addInitScript(() => window.localStorage.setItem('fo:score-view', 'percentile'));
    await page.goto('/players', { waitUntil: 'networkidle' });
    const search = page.getByPlaceholder(/search player/i);
    // Retry until hydration has wired the input (large prerendered page).
    await expect(async () => {
      await search.fill('');
      await search.fill('Luka Doncic');
      await expect(page.getByTestId('players-pra-cell')).toHaveCount(1, { timeout: 1_000 });
    }).toPass({ timeout: 60_000 });
    const cell = page.getByTestId('players-pra').first();
    await cell.scrollIntoViewIfNeeded();
    await expect(cell).toHaveAttribute('data-state', 'ranked');
    await expect(cell.getByTestId('players-pra-ordinal')).toHaveText(/^\d+(st|nd|rd|th) percentile$/);
    await expect(cell.getByRole('img', { name: /^Outlier: \d\.\d standard deviations above other guards$/ })).toBeVisible();

    await page.getByTestId('players-pra-button').first().tap();
    await expect(page.getByTestId('players-pra-tooltip').first()).toBeVisible();
    await expect(page.getByTestId('players-pra-button').first()).toHaveAttribute('aria-expanded', 'true');
    const results = await new AxeBuilder({ page })
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    const blocking = results.violations
      .filter((v) => v.impact === 'serious' || v.impact === 'critical')
      .map((v) => ({ id: v.id, impact: v.impact, nodes: v.nodes.map((n) => n.target.join(' ')) }));
    expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
  });
});
