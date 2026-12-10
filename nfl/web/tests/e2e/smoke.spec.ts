/**
 * Route smoke tests — every page loads, renders its own data, and logs nothing.
 *
 * These run against `next start` on a production build, so a failure here is a
 * failure a visitor would see.
 *
 * On a pull request (E2E_SCOPE=core) the per-route block visits the core routes
 * plus the ones the PR changed; everywhere else every route (front-office#306,
 * see routes.ts). routes-200.spec.ts requests every page in both scopes.
 */
import { expect, test } from '@playwright/test';
import switcherTable from './switcher-table.fixture.json';
import matchupsData from '../../public/data/matchups_current_week.json';
import crosswalk from '../../public/data/nfl_team_crosswalk.json';
import {
  BASE_PATH,
  ROUTES,
  SCOPED_ROUTES,
  LINKED_ROUTES,
  SIDEBAR_ROUTE_HREFS,
  isRealConsoleError,
  isRealRequestFailure,
  linkHref,
} from './routes';

for (const route of SCOPED_ROUTES) {
  test.describe(`${route.path}`, () => {
    // One page load for the checks that run without network stubs (front-office#306):
    // these were three tests, each loading the page again. The console and
    // request check below stays separate, because it stubs the switcher table
    // and ESPN before its page load and these checks never did.
    test('responds 200, renders its data, no placeholder text and no overflow', async ({ page }) => {
      await test.step('responds 200 and renders its heading, title and data', async () => {
        const response = await page.goto(route.path, { waitUntil: 'domcontentloaded' });
        expect.soft(response?.status(), `${route.path} did not return 200`).toBe(200);

        await expect.soft(page).toHaveTitle(new RegExp(route.title, 'i'));

        const h1 = page.locator('h1').first();
        await expect.soft(h1, `${route.path} has no <h1>`).toBeVisible();
        await expect.soft(h1).toContainText(new RegExp(route.heading.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i'));

        // Assert PRESENCE IN THE DOM, not visibility. Several markers are table
        // headers that are deliberately hidden at narrow widths, so a
        // `toBeVisible()` check would resolve to the hidden copy and fail even
        // though the dataset rendered fine. `textContent` (unlike `innerText`)
        // includes text in hidden subtrees, which is the question being asked
        // here: did the data reach the page at all?
        await page.waitForLoadState('networkidle');
        const text = (await page.locator('body').textContent()) ?? '';
        for (const marker of route.dataMarkers) {
          expect.soft(text, `${route.path} is missing "${marker}" — its dataset did not render`).toContain(marker);
        }
      });

      await test.step('renders no placeholder text where a value should be', async () => {
        const body = (await page.locator('body').innerText()).replace(/\s+/g, ' ');

        for (const bad of ['NaN', 'undefined', 'Infinity', '[object Object]']) {
          expect.soft(body, `${route.path} renders "${bad}" to the user`).not.toContain(bad);
        }
        // A bare "null" is a real leak; "nullify"/"annull" are not, so require
        // word boundaries.
        expect.soft(body, `${route.path} renders a bare "null"`).not.toMatch(/\bnull\b/);
      });

      await test.step('has no horizontally overflowing content', async () => {
        const overflow = await page.evaluate(() => {
          const docWidth = document.documentElement.clientWidth;
          /**
           * Content wider than the viewport is only a bug if the user cannot
           * reach it. Deliberately scrollable rails (the 18-week selector on
           * /matchups, wide data tables) sit inside an `overflow-x: auto`
           * ancestor, so walk up and exclude those.
           */
          const insideScroller = (el: Element): boolean => {
            for (let node: Element | null = el.parentElement; node; node = node.parentElement) {
              const overflowX = getComputedStyle(node).overflowX;
              if (overflowX === 'auto' || overflowX === 'scroll') return true;
            }
            return false;
          };
          /** Empty, non-interactive decoration (a blurred glow behind a card): nothing to read or reach. */
          const decorative = (el: Element): boolean =>
            !el.textContent?.trim() && getComputedStyle(el).pointerEvents === 'none';
          return Array.from(document.querySelectorAll('*'))
            .filter((el) => {
              const r = el.getBoundingClientRect();
              return r.width > 0 && r.right > docWidth + 2 && !insideScroller(el) && !decorative(el);
            })
            .slice(0, 5)
            .map((el) => `${el.tagName.toLowerCase()}.${String(el.className).split(' ')[0]}`);
        });
        expect.soft(
          overflow,
          `${route.path} has content overflowing the viewport that the user cannot scroll to`,
        ).toEqual([]);
      });
    });

    test('logs no console errors and makes no failed requests', async ({ page }) => {
      const consoleErrors: string[] = [];
      const failedRequests: string[] = [];

      page.on('console', (msg) => {
        if (msg.type() === 'error' && isRealConsoleError(msg.text())) consoleErrors.push(msg.text());
      });
      page.on('pageerror', (err) => consoleErrors.push(`pageerror: ${err.message}`));
      page.on('requestfailed', (req) => {
        const failure = req.failure()?.errorText ?? '';
        if (!isRealRequestFailure(req.url(), failure)) return;
        failedRequests.push(`${req.method()} ${req.url()} — ${failure}`);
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
      // On game days the live companion polls ESPN's public feed from the
      // browser. Keep this test off the live network: an ESPN outage or a
      // blocked CI runner would otherwise fail a route that rendered fine.
      // An empty slate is a valid scoreboard; the live panels have their own
      // fixture-driven tests.
      await page.route('https://site.api.espn.com/**', (r) =>
        r.fulfill({ json: { events: [] }, headers: { 'access-control-allow-origin': '*' } }),
      );
      await page.goto(route.path, { waitUntil: 'networkidle' });

      expect(consoleErrors, `${route.path} logged console errors`).toEqual([]);
      expect(failedRequests, `${route.path} had failed same-origin requests`).toEqual([]);
    });
  });
}

test.describe('navigation', () => {
  test('the sidebar hubs and their tab bars reach every route', async ({ page }) => {
    await page.goto('/', { waitUntil: 'networkidle' });
    // front-office#278: the sidebar links each hub's first page; that page's hub tab bar
    // links the rest of the hub. Visit every hub and collect both.
    const hubHrefs = await page.locator('aside nav[aria-label="Main navigation"] a[data-hub]').evaluateAll((els) =>
      els.map((el) => el.getAttribute('href')).filter((h): h is string => Boolean(h)),
    );
    expect(hubHrefs).toHaveLength(5);
    const hrefs: string[] = [...hubHrefs];
    for (const hub of hubHrefs) {
      await page.goto(hub, { waitUntil: 'domcontentloaded' });
      const tabs = page.getByTestId('hub-tabs');
      if ((await tabs.count()) === 0) continue;
      hrefs.push(
        ...(await tabs.locator('a').evaluateAll((els) =>
          els.map((el) => el.getAttribute('href')).filter((h): h is string => Boolean(h && h.startsWith('/'))),
        )),
      );
    }
    // Compared against the basePath-prefixed, trailing-slashed form, because
    // that is what Next renders into the markup — see linkHref in routes.ts.
    // #226: a sub-page linked from its parent page (RouteSpec.linkedFrom) is checked below instead.
    for (const href of SIDEBAR_ROUTE_HREFS) {
      expect([...new Set(hrefs)], `no navigation link to ${href}`).toContain(href);
    }
  });

  test('every sub-page is linked from its parent page', async ({ page }) => {
    for (const route of LINKED_ROUTES) {
      await page.goto(route.linkedFrom!, { waitUntil: 'networkidle' });
      const hrefs = await page.locator('a').evaluateAll((els) => els.map((el) => el.getAttribute('href')));
      expect(hrefs, `${route.linkedFrom} does not link to ${route.path}`).toContain(linkHref(route.path));
    }
  });

  test('every navigation link leads to a working page', async ({ page }) => {
    // Visits every in-app link on the home page one after another (all 32 team
    // pages among them), so it needs more than the 45 s default per test; each
    // new hub tab adds a page. 2026-12-10: NFL_analytics#371 timed out at /teams/DAL.
    test.setTimeout(150_000);
    await page.goto('/', { waitUntil: 'domcontentloaded' });
    // Scoped to links inside this app's basePath. The sidebar also links to the
    // sibling sports (/nba/, /mlb/, /wnba/), which only exist once every sport's
    // export is assembled into the combined Pages site — they are correctly
    // unreachable against this app's own `out/` and are not this suite's to assert.
    const hrefs = [
      ...new Set(
        await page.locator('a').evaluateAll(
          (els, base) =>
            els
              .map((el) => el.getAttribute('href'))
              .filter((h): h is string => Boolean(h && h.startsWith(`${base}/`))),
          BASE_PATH,
        ),
      ),
    ];
    for (const href of hrefs) {
      const res = await page.goto(href, { waitUntil: 'domcontentloaded' });
      expect(res?.status(), `navigation link ${href} is broken`).toBeLessThan(400);
      await expect(page.locator('h1').first(), `${href} rendered no heading`).toBeVisible();
    }
  });

  test('an unknown route renders the not-found page rather than crashing', async ({ page }) => {
    const res = await page.goto('/this-route-does-not-exist', { waitUntil: 'domcontentloaded' });
    expect(res?.status()).toBe(404);
    await expect(page.locator('body')).toBeVisible();
  });

  test('client-side navigation between pages preserves the shell', async ({ page }) => {
    // The nav links live in two places: the desktop <aside> and the mobile
    // drawer. Target whichever copy is actually on screen.
    await page.goto('/', { waitUntil: 'networkidle' });
    const link = (href: string) => page.locator(`a[href="${href}"]:visible`).first();

    if (!(await link(linkHref('/teams')).count())) {
      // Mobile: open the drawer first.
      await page.locator('button:visible').first().click();
      await page.waitForTimeout(300);
    }
    await link(linkHref('/teams')).click();
    await expect(page.locator('h1').first()).toContainText(/Team Ratings/i);
  });
});

/**
 * ESPN live-score failure (front-office#268). The "Live today" panel reads ESPN's scoreboard from
 * the browser. When ESPN fails (a network error, or an error response with no CORS header), the
 * page backs off (front-office#350), keeps the published results with a muted note and logs nothing. The
 * clock is pinned to a day with tracked games so the feed runs.
 */
test.describe('Live scores: ESPN failure fallback (front-office#268)', () => {
  const ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard**';
  // The same tracked-game rule as app/matchups/page.tsx: this week and next, with an ESPN event id.
  const withEvent = new Set(
    ((crosswalk as { games?: { game_id?: string; espn_event_id?: unknown }[] }).games ?? [])
      .filter((g) => g.espn_event_id != null && g.espn_event_id !== '')
      .map((g) => g.game_id),
  );
  const week = matchupsData as { active_week: number; matchups: { week: number; game_id: string; gameday: string }[] };
  const trackedDate = week.matchups
    .filter((m) => (m.week === week.active_week || m.week === week.active_week + 1) && withEvent.has(m.game_id))
    .map((m) => m.gameday)
    .sort()[0];

  test.beforeEach(async ({ page }) => {
    test.skip(!trackedDate, 'no tracked game in the published data');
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

    const ymd = trackedDate.replace(/-/g, '');
    expect(requests.every((u) => u.includes(`dates=${ymd}`)), requests.join('\n')).toBe(true);
    // One request; the next try waits 30 s (front-office#350).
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
    await expect(page.getByRole('heading', { name: 'Live today' })).toBeVisible();
    expect(requests).toHaveLength(1);
    await expect(page.getByTestId('live-scores-unavailable')).toHaveCount(0);
    expect([...messages]).toEqual([]);
    expect(messages.browserNetworkLines).toEqual([]);
  });
});
