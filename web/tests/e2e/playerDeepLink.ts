import { expect, type Page } from '@playwright/test';

/**
 * Opening the player panel from a deep link (/players/?player=<id>).
 *
 * `waitUntil: 'networkidle'` returns once the files are in, about 1-2 s after the start.
 * The page then still has to hydrate (a 1.3 MB static page with 221 player rows) before
 * the panel reads ?player= and fetches its six data files. On the shared CI host, with
 * three jobs at once, that took about 10 s (WNBA_analytics#373 run 48908095538: files in
 * by 14:41:58.5, panel files fetched at 14:42:08.4), which used up the whole 10 s expect
 * timeout before the first assertion (front-office#444). Locally with the CPU slowed 6x,
 * the panel shows after 11-22 s, the same before and after WNBA_analytics#369.
 *
 * So the first wait is for the loaded panel body, with a budget sized for hydration
 * under load; every assertion after it keeps the normal 10 s.
 */
export const PANEL_LOAD_TIMEOUT_MS = 30_000;

/** Test budget for a test that opens a deep link: the panel wait plus its own steps. */
export const DEEP_LINK_TEST_TIMEOUT_MS = 90_000;

export async function gotoPlayerDeepLink(page: Page, url: string): Promise<void> {
  await page.goto(url, { waitUntil: 'networkidle' });
  await expect(page.getByTestId('detail-panel').getByTestId('player-panel')).toBeVisible({
    timeout: PANEL_LOAD_TIMEOUT_MS,
  });
}
