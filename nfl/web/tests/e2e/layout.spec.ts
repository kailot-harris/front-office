/**
 * Layout regression tests for the app shell.
 *
 * `app/layout.tsx` lays the body out as `flex md:flex-row` with <Sidebar />
 * as the first child. The desktop sidebar is `hidden md:flex ... sticky top-0
 * z-30` with a `w-64 lg:w-72` fixed basis, so from the `md:` breakpoint up it
 * does occupy a column — but it is sticky and high z-index, so anything the
 * content column positions on top of that strip is still unreachable.
 *
 * These tests assert the invariant that actually matters to a visitor: no
 * interactive control may sit underneath the fixed sidebar, because clicking
 * it activates the sidebar link on top instead of the control the user aimed
 * at.
 */
import { expect, test } from '@playwright/test';
import { ROUTES, SCOPED_ROUTES, linkHref } from './routes';
import { measureSidebar, resizeTo } from './sidebar-measure';

/** Viewport widths at or above the sidebar's `md:` breakpoint. */
const DESKTOP_WIDTHS = [1024, 1280, 1366, 1440, 1600, 1920];

test.describe('the fixed sidebar must not overlap page content', () => {
  // One page load per route, then the viewport steps through every desktop width
  // (front-office#306). This used to be six tests, each reloading every route at
  // one width: about 190s of test time per run. Every width here is at or above
  // `md:`, and the desktop <aside>'s only JS state is the collapsed flag read from
  // localStorage on mount, so a resize cannot leave stale state behind; mobile
  // widths are still checked on fresh loads (the drawer has JS state), in
  // mobile.spec.ts and the responsive-layout tests.
  // On a pull request, the core routes plus the ones it changed (SCOPED_ROUTES,
  // front-office#306); every route on push to main, nightly and dispatch. A root
  // layout change selects every route.
  for (const route of SCOPED_ROUTES) {
    test(`${route.path}: content clears the sidebar at every desktop width`, async ({ page }) => {
      await page.setViewportSize({ width: DESKTOP_WIDTHS[0], height: 900 });
      await page.goto(route.path, { waitUntil: 'networkidle' });
      const overlaps: string[] = [];

      for (const width of DESKTOP_WIDTHS) {
        await resizeTo(page, width);
        const result = await measureSidebar(page);
        if (!result) continue;
        if (result.contentLeft < result.sidebarRight) {
          overlaps.push(
            `${width}px: content starts at ${result.contentLeft}px but the sidebar occupies ` +
              `0-${result.sidebarRight}px (${result.sidebarRight - result.contentLeft}px hidden)`,
          );
        }
      }

      expect(
        overlaps,
        `On ${route.path} the sidebar covers the left edge of the page content. ` +
          `app/layout.tsx needs a left offset on the content column (e.g. lg:pl-64) to match the ` +
          `fixed w-64 sidebar, or the sidebar needs to participate in the flex flow.`,
      ).toEqual([]);
    });
  }

  for (const route of SCOPED_ROUTES) {
    test(`${route.path} has no control hidden under the sidebar at 1440px`, async ({ page }) => {
      await page.setViewportSize({ width: 1440, height: 900 });
      await page.goto(route.path, { waitUntil: 'networkidle' });

      const obscured = await page.evaluate(() => {
        const aside = document.querySelector('aside');
        if (!aside || aside.getBoundingClientRect().width === 0) return [];
        const hidden: string[] = [];
        const controls = document.querySelectorAll('main button, main a, main input, main select, main th');
        for (const el of Array.from(controls)) {
          const box = el.getBoundingClientRect();
          if (box.width === 0 || box.height === 0) continue;
          if (box.top < 0 || box.top > window.innerHeight) continue;
          const topMost = document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2);
          if (topMost && aside.contains(topMost)) {
            hidden.push(`${el.tagName.toLowerCase()} "${(el.textContent ?? '').trim().slice(0, 40)}"`);
          }
        }
        return hidden;
      });

      expect(
        obscured,
        `${route.path}: these controls are underneath the fixed sidebar at 1440x900, so clicking them ` +
          `activates a sidebar nav link instead`,
      ).toEqual([]);
    });
  }
});

test.describe('the sidebar itself stays usable', () => {
  // components/Sidebar.tsx switches at `md:` (768px), not `lg:` — the desktop
  // <aside> is `hidden md:flex` and the mobile header is `md:hidden`. 820px,
  // which this test used to assert on, is ABOVE that breakpoint, so the sidebar
  // was correctly on screen and the assertion was simply measuring the wrong
  // viewport.
  test('is hidden below the md breakpoint', async ({ page }) => {
    await page.setViewportSize({ width: 720, height: 1180 });
    await page.goto('/', { waitUntil: 'networkidle' });
    const width = await page.evaluate(() => {
      const aside = document.querySelector('aside');
      return aside ? aside.getBoundingClientRect().width : 0;
    });
    expect(width, 'the desktop sidebar should not occupy space on a tablet viewport').toBe(0);
  });

  test('stays pinned while the page scrolls', async ({ page }) => {
    await page.setViewportSize({ width: 1920, height: 900 });
    await page.goto('/?view=table', { waitUntil: 'networkidle' });
    const before = await page.evaluate(() => document.querySelector('aside')?.getBoundingClientRect().top ?? null);
    await page.evaluate(() => window.scrollTo(0, 800));
    await page.waitForTimeout(200);
    const after = await page.evaluate(() => document.querySelector('aside')?.getBoundingClientRect().top ?? null);
    expect(after).toBe(before);
  });

  test('marks the current route as active', async ({ page }) => {
    await page.setViewportSize({ width: 1920, height: 900 });
    await page.goto('/teams', { waitUntil: 'networkidle' });
    // front-office#278: the sidebar highlights the hub; the hub tab bar marks the page.
    const active = await page.locator('aside nav[aria-label="Main navigation"] a[aria-current="page"]').evaluateAll((els) =>
      els.map((el) => ({ hub: el.getAttribute('data-hub'), accent: /bg-fo-accent|bg-accent/.test(el.className) })),
    );
    expect(active, 'the Standings & Playoffs hub is not highlighted on /teams').toEqual([
      { hub: 'standings-playoffs', accent: true },
    ]);
    await expect(page.getByTestId('hub-tabs').locator('a[aria-current="page"]')).toHaveAttribute('href', linkHref('/teams'));
  });
});

test.describe('footer', () => {
  // One test per route, as for the sidebar above. A single test that loaded
  // every route in turn took about 26 s of its 45 s budget on a quiet runner
  // and ran out on a busy one (NFL_analytics#389, run 48791714363).
  for (const route of ROUTES) {
    test(`${route.path}: is present and below the content`, async ({ page }) => {
      await page.setViewportSize({ width: 1920, height: 900 });
      await page.goto(route.path, { waitUntil: 'domcontentloaded' });
      const footer = page.locator('footer');
      await expect(footer, `${route.path} has no footer`).toHaveCount(1);
      const ok = await page.evaluate(() => {
        const f = document.querySelector('footer')!.getBoundingClientRect();
        const m = document.querySelector('main')!.getBoundingClientRect();
        return f.top >= m.top;
      });
      expect(ok, `${route.path}: the footer is not below the main content`).toBe(true);
    });
  }
});
