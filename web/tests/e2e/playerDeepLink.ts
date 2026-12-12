import { expect, type Page } from '@playwright/test';

/**
 * Opening the player panel from a deep link (/players?player=<id>, /defense?player=<id>).
 *
 * `waitUntil: 'networkidle'` returns once the files are in. The page then still has to
 * hydrate before the shared panel (useDetailQuery) reads ?player= and fetches its data
 * files. On the shared CI host, with several jobs at once, hydration alone has taken
 * about 10 s, which used up the whole 10 s expect timeout before the first assertion,
 * and the failure snapshot shows no panel at all (NBA_analytics#492; the same cause was
 * traced in WNBA_analytics#381 from run 48908095538).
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
