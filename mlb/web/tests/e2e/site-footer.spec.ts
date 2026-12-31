import { expect, test, type Page } from '@playwright/test';
import { SPORT_CONFIG } from '../../lib/foSportConfig';

/**
 * The shared footer (NBA_analytics#645) in this app's layout: one footer on the page, this
 * sport's hubs from its own config, the other sports' hubs from nav/switcher.json, and no
 * theme strip (its controls moved to the settings panel, NBA_analytics#644).
 * The table is served by the aggregator, not this app, so it is mocked.
 */
const { sport, hubs } = SPORT_CONFIG;
const other = sport === 'nfl' ? 'nba' : 'nfl';
const OTHER_HUBS = [{ label: 'Example hub', path: '/example' }];

const footer = (page: Page) => page.locator('footer.fo-ft');
const siteMap = (page: Page) => footer(page).getByRole('navigation', { name: 'Site map' });
const sportButton = (page: Page, slug: string) => siteMap(page).getByRole('button', { name: slug.toUpperCase(), exact: true });

for (const width of [390, 1280]) {
  test.describe(`site footer at ${width} px`, () => {
    test.use({ viewport: { width, height: 900 } });

    test('is the only footer, has no theme strip and opens every sport', async ({ page }) => {
      await page.route('**/nav/switcher.json', (r) => r.fulfill({ json: { hubs: { [other]: OTHER_HUBS } } }));
      await page.goto('/', { waitUntil: 'networkidle' });
      await expect(page.getByRole('contentinfo')).toHaveCount(1);
      await expect(footer(page)).toBeVisible();
      await expect(page.locator('.fo-themes')).toHaveCount(0);

      // A wide screen starts with this sport open, a phone with the map closed.
      await expect(sportButton(page, sport)).toHaveAttribute('aria-expanded', String(width >= 768));
      if (width < 768) await sportButton(page, sport).click();
      for (const hub of hubs) {
        const path = hub.tabs[0].href;
        await expect(siteMap(page).getByRole('link', { name: hub.label, exact: true })).toHaveAttribute(
          'href',
          new RegExp(`/${sport}${path === '/' ? '/' : `${path}/`}$`),
        );
      }

      await sportButton(page, other).click();
      await expect(sportButton(page, sport)).toHaveAttribute('aria-expanded', 'false');
      await expect(siteMap(page).getByRole('link', { name: 'Example hub' })).toHaveAttribute('href', new RegExp(`/${other}/example/$`));

      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      expect(overflow).toBeLessThanOrEqual(2);
    });
  });
}
