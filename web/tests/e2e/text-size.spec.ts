import fs from 'node:fs';
import path from 'node:path';
import { expect, test, type Page } from '@playwright/test';
import { DEEP_LINK_TEST_TIMEOUT_MS, gotoPlayerDeepLink } from './playerDeepLink';
import { ALL_PAGE_PATHS, pageUrl, routesInScope } from './routes';

/**
 * Text size 90% and 115% (WNBA#436). The setting scales the root font size, so it
 * is simulated here by setting that on <html>.
 *
 * The content column is overflow-x-hidden: the document never scrolls sideways,
 * and anything too wide is cut off without a trace. So these tests look for text
 * and controls past the column's edge, not at the document's scroll width.
 * Content inside its own scrolling or truncating box is fine.
 */
const WIDTHS = [390, 1280];
const SIZES = ['90%', '115%'];

const setTextSize = (page: Page, size: string) =>
  page.evaluate((s) => {
    document.documentElement.style.fontSize = s;
  }, size);

const cutOff = (page: Page) =>
  page.evaluate(() => {
    const column = document.getElementById('main-content')!.parentElement!;
    const edge = Math.min(column.getBoundingClientRect().right, document.documentElement.clientWidth) + 1;
    return Array.from(column.querySelectorAll('*'))
      .filter((el) => {
        const box = el.getBoundingClientRect();
        if (!box.width || box.right <= edge) return false;
        const hasText = Array.from(el.childNodes).some((n) => n.nodeType === 3 && n.textContent!.trim());
        if (!hasText && !el.matches('input,select,button,svg')) return false;
        let parent = el.parentElement!;
        while (parent !== column && getComputedStyle(parent).overflowX === 'visible') parent = parent.parentElement!;
        return parent === column;
      })
      .map((el) => `${el.tagName.toLowerCase()} "${el.textContent!.trim().slice(0, 40)}"`);
  });

const panelOverflow = (page: Page) =>
  page.getByTestId('detail-panel').evaluate((el) => {
    const body = el.querySelector('.fo-detail-body') as HTMLElement;
    return Math.max(el.scrollWidth - el.clientWidth, body.scrollWidth - body.clientWidth);
  });

const data = (file: string) =>
  JSON.parse(fs.readFileSync(path.join(__dirname, '../../public/data', file), 'utf8'));

for (const width of WIDTHS) {
  test.describe(`text size at ${width}px`, () => {
    test.use({ viewport: { width, height: 844 } });

    for (const route of routesInScope(ALL_PAGE_PATHS)) {
      test(`${route} cuts nothing off at 90% or 115%`, async ({ page }) => {
        await page.goto(pageUrl(route), { waitUntil: 'networkidle' });
        for (const size of SIZES) {
          await setTextSize(page, size);
          await expect.poll(() => cutOff(page), { message: size }).toEqual([]);
        }
      });
    }

    test('player panel has no sideways overflow at 90% or 115%', async ({ page }) => {
      test.setTimeout(DEEP_LINK_TEST_TIMEOUT_MS);
      const id = data('shots_index.json')[0].player_id;
      await gotoPlayerDeepLink(page, `${pageUrl('/players')}?player=${id}`);
      for (const size of SIZES) {
        await setTextSize(page, size);
        await expect.poll(() => panelOverflow(page), { message: size }).toBeLessThanOrEqual(1);
      }
    });

    test('game panel has no sideways overflow at 90% or 115%', async ({ page }) => {
      const games: { game_id: string; season_type: string; is_completed: boolean }[] =
        data('matchups_slates.json').matchups;
      const game = [...games].reverse().find((m) => m.season_type === 'postseason' && m.is_completed) ?? games[0];
      await page.goto(`${pageUrl('/matchups')}?game=${game.game_id}`, { waitUntil: 'networkidle' });
      await expect(page.getByTestId('detail-panel')).toBeVisible();
      for (const size of SIZES) {
        await setTextSize(page, size);
        await expect.poll(() => panelOverflow(page), { message: size }).toBeLessThanOrEqual(1);
      }
    });
  });
}

test.describe('sidebar at 115% text', () => {
  test.use({ viewport: { width: 1280, height: 844 } });

  test('stays inside the window, with nothing unreachable', async ({ page }) => {
    await page.goto(pageUrl('/players'), { waitUntil: 'networkidle' });
    await setTextSize(page, '115%');
    const sidebar = page.locator('aside').first();
    const fit = await sidebar.evaluate((el) => ({
      bottom: el.getBoundingClientRect().bottom,
      wider: el.scrollWidth - el.clientWidth,
      taller: el.scrollHeight - el.clientHeight,
    }));
    expect(fit.bottom).toBeLessThanOrEqual(845);
    expect(fit.wider).toBeLessThanOrEqual(1);
    // The sidebar's middle scrolls by itself, so the sidebar never needs to.
    expect(fit.taller).toBeLessThanOrEqual(1);
  });
});
