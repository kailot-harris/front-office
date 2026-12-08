/**
 * Every page the app exports answers 200 with its own HTML (front-office#306).
 *
 * A plain HTTP request per page, no browser render, so it is cheap enough to
 * run on every pull request for every route. The browser smoke and axe specs
 * only visit the core routes (plus changed ones) on a pull request; this is
 * what keeps "does every page load" complete there. tests/unit/e2e-route-scope
 * checks that ALL_PAGE_PATHS lists every page.tsx under app/.
 */
import { expect, test } from '@playwright/test';
import { OTHER_PAGE_PATHS, ROUTES } from './routes';

test.describe('every page responds 200', () => {
  for (const route of ROUTES) {
    test(`${route.path} returns its prerendered page`, async ({ request }) => {
      const res = await request.get(route.path);
      expect(res.status(), `${route.path} did not return 200`).toBe(200);
      expect(res.headers()['content-type']).toContain('text/html');
      const html = await res.text();
      // The raw HTML escapes `&` (and quotes); a browser's document.title would not.
      const title = (html.match(/<title[^>]*>([^<]*)<\/title>/i)?.[1] ?? '')
        .replace(/&#x27;|&#39;/g, "'")
        .replace(/&quot;/g, '"')
        .replace(/&amp;/g, '&');
      expect(title).toMatch(new RegExp(`${route.title}|NBA Season(-Long)? Projections`, 'i'));
      expect(html, `${route.path} has no <h1> in its prerendered HTML`).toMatch(/<h1[\s>]/i);
    });
  }

  for (const pagePath of OTHER_PAGE_PATHS) {
    test(`${pagePath} returns its prerendered page`, async ({ request }) => {
      const res = await request.get(pagePath);
      expect(res.status(), `${pagePath} did not return 200`).toBe(200);
      expect(res.headers()['content-type']).toContain('text/html');
      expect(await res.text()).toMatch(/<\/html>\s*$/i);
    });
  }
});
