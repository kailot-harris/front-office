/**
 * Accessibility baseline and asset integrity, checked in a real browser.
 *
 * Deliberately a hand-rolled baseline rather than a full axe-core audit: these
 * are the rules this specific app can actually violate given how it is built
 * (every page is a data table plus logo images plus unlabelled icon buttons).
 */
import { expect, test } from '@playwright/test';
import { ROUTES, SCOPED_ROUTES } from './routes';

test.describe('accessibility baseline', () => {
  // One page load per route, with each check as its own step (front-office#306).
  // These were nine tests per route plus the broken-image test, each loading the
  // page again: about 180s of test time on a pull request. `expect.soft` keeps
  // every check reporting on its own, so one failure does not hide the others.
  // The page is checked after networkidle, as the slowest of the old tests did;
  // the Tab check runs after the read-only checks and before the scrolling one.
  for (const route of SCOPED_ROUTES) {
    test(`${route.path} meets the accessibility baseline and loads every image`, async ({ page }) => {
      await page.goto(route.path, { waitUntil: 'networkidle' });

      await test.step('declares a language and a unique page title', async () => {
        expect.soft(await page.locator('html').getAttribute('lang')).toBe('en');
        expect.soft((await page.title()).length, 'page title is too short to be useful').toBeGreaterThan(10);
      });

      await test.step('has exactly one <h1>', async () => {
        expect.soft(await page.locator('h1').count(), `${route.path} should have exactly one <h1>`).toBe(1);
      });

      await test.step('does not skip a heading level', async () => {
        const levels = await page.locator('h1,h2,h3,h4,h5,h6').evaluateAll((els) =>
          els.map((el) => Number(el.tagName.slice(1))),
        );
        const skips: string[] = [];
        for (let i = 1; i < levels.length; i++) {
          if (levels[i] - levels[i - 1] > 1) skips.push(`h${levels[i - 1]} -> h${levels[i]} at index ${i}`);
        }
        expect.soft(skips, `${route.path} skips heading levels`).toEqual([]);
      });

      await test.step('exposes a main landmark', async () => {
        expect.soft(await page.locator('main').count()).toBeGreaterThan(0);
      });

      await test.step('every image declares alt text', async () => {
        // The defect is a MISSING alt attribute, which makes a screen reader
        // announce the filename. An explicit `alt=""` is the correct markup for
        // a decorative image and must pass: the sport icons in the sidebar sit
        // directly beside their own text label, so announcing them again would
        // be noise. Asserting on a non-empty alt instead failed all ten routes
        // on those icons while flagging nothing a user would notice.
        const missing = await page.locator('img').evaluateAll((imgs) =>
          imgs
            .filter((img) => !img.hasAttribute('alt'))
            .map((img) => (img as HTMLImageElement).currentSrc || (img as HTMLImageElement).src)
            .slice(0, 5),
        );
        expect.soft(missing, `${route.path} has images with no alt attribute`).toEqual([]);
      });

      await test.step('every form control has an accessible name', async () => {
        const unlabelled = await page.locator('input, select, textarea').evaluateAll((els) =>
          els
            .filter((el) => {
              const e = el as HTMLInputElement;
              if (e.type === 'hidden') return false;
              const hasLabel =
                e.getAttribute('aria-label') ||
                e.getAttribute('aria-labelledby') ||
                e.getAttribute('placeholder') ||
                e.getAttribute('title') ||
                (e.id && document.querySelector(`label[for="${e.id}"]`)) ||
                e.closest('label');
              return !hasLabel;
            })
            .map((el) => `${el.tagName.toLowerCase()}[type=${(el as HTMLInputElement).type ?? '?'}]`)
            .slice(0, 5),
        );
        expect.soft(unlabelled, `${route.path} has form controls with no accessible name`).toEqual([]);
      });

      await test.step('every button has an accessible name', async () => {
        const unnamed = await page.locator('button').evaluateAll((els) =>
          els
            .filter((el) => {
              const text = (el.textContent ?? '').trim();
              return (
                !text &&
                !el.getAttribute('aria-label') &&
                !el.getAttribute('aria-labelledby') &&
                !el.getAttribute('title')
              );
            })
            .map((el) => (el.outerHTML.slice(0, 90)))
            .slice(0, 5),
        );
        expect.soft(
          unnamed,
          `${route.path} has icon-only buttons with no aria-label — a screen reader announces them as "button"`,
        ).toEqual([]);
      });

      await test.step('data tables have header cells', async () => {
        const tablesWithoutHeaders = await page.locator('table').evaluateAll((tables) =>
          tables.filter((t) => t.querySelectorAll('th').length === 0).length,
        );
        expect.soft(tablesWithoutHeaders, `${route.path} has a <table> with no <th>`).toBe(0);
      });

      await test.step('is keyboard reachable: tabbing moves focus into the page', async () => {
        await page.keyboard.press('Tab');
        const tag = await page.evaluate(() => document.activeElement?.tagName.toLowerCase() ?? 'body');
        expect.soft(tag, `${route.path}: the first Tab did not reach a focusable element`).not.toBe('body');
      });

      await test.step('loads every image it renders', async () => {
        // Give lazy-loaded logos a chance to resolve.
        await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));
        await page.waitForTimeout(1200);
        await page.evaluate(() => window.scrollTo(0, 0));
        await page.waitForTimeout(300);

        const broken = await page.locator('img').evaluateAll((imgs) =>
          imgs
            .filter((el) => {
              const img = el as HTMLImageElement;
              // naturalWidth === 0 after completion means the fetch failed.
              return img.complete && img.naturalWidth === 0;
            })
            .map((el) => (el as HTMLImageElement).src)
            .slice(0, 8),
        );
        expect.soft(broken, `${route.path} renders broken images`).toEqual([]);
      });
    });
  }
});

test.describe('asset integrity in the browser', () => {
  test('gallery media files all resolve over HTTP', async ({ page, request }) => {
    await page.goto('/gallery', { waitUntil: 'networkidle' });
    const srcs = [
      ...new Set(
        await page.locator('img').evaluateAll((imgs) =>
          imgs.map((i) => (i as HTMLImageElement).getAttribute('src') ?? '').filter(Boolean),
        ),
      ),
    ];
    expect(srcs.length, 'gallery rendered no images').toBeGreaterThan(0);

    const failures: string[] = [];
    for (const src of srcs) {
      const url = src.startsWith('http') ? src : new URL(src, page.url()).toString();
      // Skip next/image optimiser URLs pointed at remote hosts.
      if (url.includes('/_next/image') && url.includes('http')) continue;
      const res = await request.get(url);
      if (!res.ok()) failures.push(`${res.status()} ${url}`);
    }
    expect(failures, 'gallery assets failed to load').toEqual([]);
  });
});

test.describe('responsive layout', () => {
  // The mobile drawer has its own spec (tests/e2e/mobile.spec.ts) so it runs
  // under the mobile project with a real mobile user agent and touch support.
  for (const size of [
    { name: 'mobile', width: 390, height: 844 },
    { name: 'tablet', width: 820, height: 1180 },
    { name: 'desktop', width: 1680, height: 1050 },
  ]) {
    test(`every route renders at ${size.name} without clipping the body`, async ({ page }) => {
      // One test walks every route: scale the budget with the table (#82 added three).
      test.setTimeout(ROUTES.length * 8_000);
      await page.setViewportSize({ width: size.width, height: size.height });
      for (const route of ROUTES) {
        await page.goto(route.path, { waitUntil: 'domcontentloaded' });
        const scrollWidth = await page.evaluate(() => document.documentElement.scrollWidth);
        expect(
          scrollWidth,
          `${route.path} at ${size.name} scrolls horizontally (${scrollWidth}px > ${size.width}px)`,
        ).toBeLessThanOrEqual(size.width + 2);
      }
    });
  }
});

test.describe('document metadata', () => {
  test('every route has a unique title and a meta description', async ({ page }) => {
    test.setTimeout(ROUTES.length * 8_000);
    const titles = new Map<string, string>();
    for (const route of ROUTES) {
      await page.goto(route.path, { waitUntil: 'domcontentloaded' });
      const title = await page.title();
      const description = await page.locator('meta[name="description"]').getAttribute('content');
      expect(description?.length ?? 0, `${route.path} has no meta description`).toBeGreaterThan(20);
      for (const [otherPath, otherTitle] of titles) {
        expect(title, `${route.path} and ${otherPath} share the title "${title}"`).not.toBe(otherTitle);
      }
      titles.set(route.path, title);
    }
  });
});
