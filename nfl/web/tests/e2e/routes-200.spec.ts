/**
 * Every page the app exports answers 200 with its own HTML (front-office#306).
 *
 * A plain HTTP request per page, no browser render, so it is cheap enough to
 * run on every pull request for every route. The per-route browser loops only
 * visit the core routes (plus changed ones) on a pull request; this is what
 * keeps "does every page load" complete there. route-coverage.test.tsx keeps
 * ROUTES equal to every page.tsx under app/.
 */
import { expect, test } from '@playwright/test';
import { ROUTES } from './routes';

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
      expect(title).toMatch(new RegExp(route.title, 'i'));
      expect(html, `${route.path} has no <h1> in its prerendered HTML`).toMatch(/<h1[\s>]/i);
    });
  }
});
