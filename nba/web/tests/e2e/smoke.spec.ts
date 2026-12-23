/**
 * Route smoke tests — every page loads, renders its own data, and logs nothing.
 *
 * On a pull request (E2E_SCOPE=core) this visits the core routes plus the ones
 * the PR changed; everywhere else every route (front-office#306, see routes.ts).
 * routes-200.spec.ts requests every page in both scopes.
 */
import { expect, test } from '@playwright/test';
import switcherTable from './switcher-table.fixture.json';
import matchupsData from '../../public/data/matchups_slates.json';
import { ROUTES, isRealConsoleError, isSpeculativePrefetchAbort, routesInScope } from './routes';

const IN_SCOPE = new Set(routesInScope(ROUTES.map((r) => r.path)));

for (const route of ROUTES.filter((r) => IN_SCOPE.has(r.path))) {
  test.describe(`${route.path}`, () => {
    test('responds 200 and renders its heading, title and data', async ({ page }) => {
      const response = await page.goto(route.path, { waitUntil: 'domcontentloaded' });
      expect(response?.status(), `${route.path} did not return 200`).toBe(200);

      const expectedTitlePattern = new RegExp(`${route.title}|NBA Season(-Long)? Projections`, 'i');
      await expect(page).toHaveTitle(expectedTitlePattern);

      const h1 = page.locator('h1').first();
      await expect(h1, `${route.path} has no <h1>`).toBeVisible();
      await expect(h1).toContainText(new RegExp(route.heading.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i'));

      await page.waitForLoadState('networkidle');
      const text = (await page.locator('body').textContent()) ?? '';
      for (const marker of route.dataMarkers) {
        expect(text, `${route.path} is missing "${marker}" — its dataset did not render`).toContain(marker);
      }
    });

    test('logs no console errors and makes no failed same-origin requests', async ({ page }) => {
      const consoleErrors: string[] = [];
      const failedRequests: string[] = [];

      page.on('console', (msg) => {
        if (msg.type() === 'error' && isRealConsoleError(msg.text())) consoleErrors.push(msg.text());
      });
      page.on('pageerror', (err) => consoleErrors.push(`pageerror: ${err.message}`));
      page.on('requestfailed', (req) => {
        // Exclude external ESPN CDN logo request failures if offline
        if (new URL(req.url()).origin !== new URL(page.url() || 'http://x').origin) return;
        // Exclude the router's own cancelled RSC prefetches (see routes.ts).
        if (isSpeculativePrefetchAbort(req.url(), req.failure()?.errorText)) return;
        failedRequests.push(`${req.method()} ${req.url()} — ${req.failure()?.errorText}`);
      });
      page.on('response', (res) => {
        if (res.status() >= 400 && new URL(res.url()).origin === new URL(page.url() || 'http://x').origin) {
          failedRequests.push(`${res.status()} ${res.url()}`);
        }
      });

      // The sport switcher table (front-office#212) is served by the aggregator,
      // not this app; stand in for it the way production serves it.
      await page.route('**/nav/switcher.json', (r) => r.fulfill({ json: switcherTable }));
      // The site-wide live switch (front-office#350) is served by the aggregator at the site root.
      await page.route('**/live-config.json', (r) => r.fulfill({ json: { enabled: true } }));
      // The live companion polls ESPN from the browser. ESPN's CDN answers 403 (with no CORS
      // header) to the HeadlessChrome user agent, so a real call here would fail for reasons
      // that say nothing about this app. Stand in for it with an empty scoreboard.
      await page.route('https://site.api.espn.com/apis/site/v2/sports/basketball/nba/**', (r) =>
        r.fulfill({ json: { events: [], plays: [] }, headers: { 'access-control-allow-origin': '*' } }),
      );
      await page.goto(route.path, { waitUntil: 'networkidle' });

      expect(consoleErrors, `${route.path} logged console errors`).toEqual([]);
      expect(failedRequests, `${route.path} had failed same-origin requests`).toEqual([]);
    });

    test('renders no placeholder text where a value should be', async ({ page }) => {
      await page.goto(route.path, { waitUntil: 'networkidle' });
      const body = (await page.locator('body').innerText()).replace(/\s+/g, ' ');

      for (const bad of ['NaN', 'undefined', 'Infinity', '[object Object]']) {
        expect(body, `${route.path} renders "${bad}" to the user`).not.toContain(bad);
      }
      expect(body, `${route.path} renders a bare "null"`).not.toMatch(/\bnull\b/);
    });

    test('has no horizontally overflowing content', async ({ page }) => {
      await page.goto(route.path, { waitUntil: 'networkidle' });
      const overflow = await page.evaluate(() => {
        const docWidth = document.documentElement.clientWidth;
        const insideScroller = (el: Element): boolean => {
          for (let node: Element | null = el.parentElement; node; node = node.parentElement) {
            const overflowX = getComputedStyle(node).overflowX;
            if (overflowX === 'auto' || overflowX === 'scroll') return true;
          }
          return false;
        };
        return Array.from(document.querySelectorAll('*'))
          .filter((el) => {
            const r = el.getBoundingClientRect();
            return r.width > 0 && r.right > docWidth + 2 && !insideScroller(el);
          })
          .slice(0, 5)
          .map((el) => `${el.tagName.toLowerCase()}.${String(el.className).split(' ')[0]}`);
      });
      expect(
        overflow,
        `${route.path} has content overflowing the viewport that the user cannot scroll to`
      ).toEqual([]);
    });
  });
}

test.describe('Redirects and navigation', () => {
  test('/teams redirects to /?tab=table', async ({ page }) => {
    await page.goto('/teams');
    await page.waitForURL('**/?tab=table');
    expect(page.url()).toContain('/?tab=table');
  });

  // Hot Players folded into the League Leaders panel; the old address must still land there.
  test('/hot-players lands on /players with the 9-game window', async ({ page }) => {
    await page.goto('/hot-players');
    await page.waitForURL((url) => /\/players\/?$/.test(url.pathname) && url.searchParams.get('window') === '9');
    expect(new URL(page.url()).pathname).toMatch(/\/players\/?$/);
    expect(new URL(page.url()).searchParams.get('window')).toBe('9');
    await expect(page.getByTestId('league-leaders')).toBeVisible();
  });
});

/**
 * ESPN live-score failure (front-office#268). The live panel and the nav's live count both read
 * ESPN's scoreboard from the browser. When ESPN fails (a network error, or an error response with
 * no CORS header), the page retries once, then keeps the published results with a muted note and
 * logs nothing. The clock is pinned to an evening that has tracked games, so the feed runs.
 */
test.describe('Live scores: ESPN failure fallback (front-office#268)', () => {
  const ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard**';
  const trackedDate = (matchupsData as { matchups: { game_date: string; is_completed: boolean; has_projection: boolean }[] }).matchups
    .filter((g) => !g.is_completed && g.has_projection)
    .map((g) => g.game_date)
    .sort()[0];

  test.beforeEach(async ({ page }) => {
    test.skip(!trackedDate, 'no upcoming game in the published data');
    // 19:00 ET: after 06:00, so the page asks for exactly one scoreboard date.
    await page.clock.setFixedTime(new Date(`${trackedDate}T19:00:00-05:00`));
    await page.route('**/nav/switcher.json', (r) => r.fulfill({ json: switcherTable }));
    await page.route('**/live-config.json', (r) => r.fulfill({ json: { enabled: true } }));
  });

  /**
   * Console errors and warnings from the page. Chrome itself prints one "Failed to load resource"
   * network line for every failed request; no page code can suppress it (it is not a console call
   * and not an uncaught error), so those lines, and only those for the ESPN scoreboard URL, are
   * counted separately in `browserNetworkLines` instead of failing the test.
   */
  const watchConsole = (page: import('@playwright/test').Page) => {
    const messages: string[] = [];
    const browserNetworkLines: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() !== 'error' && msg.type() !== 'warning') return;
      if (!isRealConsoleError(msg.text())) return;
      const fromUrl = msg.location().url ?? '';
      if (/^Failed to load resource: net::/.test(msg.text()) && fromUrl.startsWith(ESPN_SCOREBOARD.replace(/\*+$/, ''))) {
        browserNetworkLines.push(fromUrl);
        return;
      }
      messages.push(`${msg.type()}: ${msg.text()}`);
    });
    page.on('pageerror', (err) => messages.push(`pageerror: ${err.message}`));
    return Object.assign(messages, { browserNetworkLines });
  };

  test('a failed ESPN fetch is not retried at once (backoff, front-office#350) and shows the fallback line with no console errors', async ({ page }) => {
    const messages = watchConsole(page);
    const requests: string[] = [];
    await page.route(ESPN_SCOREBOARD, (r) => {
      requests.push(r.request().url());
      return r.abort('failed');
    });

    await page.goto('/matchups', { waitUntil: 'domcontentloaded' });
    await expect(page.getByTestId('live-scores-unavailable')).toHaveText(
      'Live scores unavailable; showing last published results',
    );
    // The published results stay on the page.
    await expect(page.locator('h1').first()).toBeVisible();

    // One request, shared by the nav badge and the live panel; the next try waits 30 s.
    const ymd = trackedDate.replace(/-/g, '');
    expect(requests.every((u) => u.includes(`dates=${ymd}`)), requests.join('\n')).toBe(true);
    expect(requests).toHaveLength(1);
    expect([...messages], 'console errors or warnings from the page').toEqual([]);
    // At most Chrome's own network line per failed request, nothing more.
    expect(messages.browserNetworkLines.length).toBeLessThanOrEqual(requests.length);
  });

  test('each scoreboard date is fetched once per page load', async ({ page }) => {
    const messages = watchConsole(page);
    const requests: string[] = [];
    await page.route(ESPN_SCOREBOARD, (r) => {
      requests.push(r.request().url());
      return r.fulfill({ json: { events: [] }, headers: { 'access-control-allow-origin': '*' } });
    });

    await page.goto('/matchups', { waitUntil: 'networkidle' });
    await expect(page.getByRole('heading', { name: 'Live tonight' })).toBeVisible();
    // The live panel can mount after network idle on a busy runner ("Waiting for the live feed"
    // in CI): wait for the first request, then give a second caller time to show up.
    await expect.poll(() => requests.length, { timeout: 10_000 }).toBeGreaterThan(0);
    await page.waitForTimeout(2_000);
    expect(new Set(requests).size).toBe(requests.length);
    expect(requests).toHaveLength(1);
    await expect(page.getByTestId('live-scores-unavailable')).toHaveCount(0);
    expect([...messages]).toEqual([]);
    expect(messages.browserNetworkLines).toEqual([]);
  });
});
