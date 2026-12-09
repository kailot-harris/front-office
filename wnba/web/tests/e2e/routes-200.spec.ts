/**
 * Every page the app exports answers 200 with its own HTML (front-office#306).
 *
 * A plain HTTP request per page, no browser render, so it is cheap enough to
 * run on every pull request for every page. The axe loop in a11y.spec.ts only
 * visits the core routes (plus changed ones) on a pull request; this is what
 * keeps "does every page load" complete there. tests/unit/e2e-route-scope
 * checks that ALL_PAGE_PATHS lists every page.tsx under app/.
 */
import { expect, test } from '@playwright/test';
import { ALL_PAGE_PATHS, pageUrl } from './routes';

/**
 * Pages whose page.tsx only calls redirect(): the export holds the redirect,
 * not a page, so they are checked for their target instead of an <h1>.
 */
const REDIRECTS: Record<string, string> = {
  '/teams': '/?tab=table',
};

test.describe('every page responds 200', () => {
  for (const path of ALL_PAGE_PATHS) {
    test(`${path} returns its prerendered page`, async ({ request }) => {
      const res = await request.get(pageUrl(path));
      expect(res.status(), `${path} did not return 200`).toBe(200);
      expect(res.headers()['content-type']).toContain('text/html');
      const html = await res.text();
      expect(html, `${path} has no <title>`).toMatch(/<title[^>]*>[^<]+<\/title>/i);
      const target = REDIRECTS[path];
      if (target) {
        expect(html, `${path} does not redirect to ${target}`).toContain(`NEXT_REDIRECT;replace;${target};`);
      } else {
        expect(html, `${path} has no <h1> in its prerendered HTML`).toMatch(/<h1[\s>]/i);
      }
      expect(html).toMatch(/<\/html>\s*$/i);
    });
  }
});
