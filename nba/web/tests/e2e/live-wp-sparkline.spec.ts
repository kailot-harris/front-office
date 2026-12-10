import { expect, test, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import switcherTable from './switcher-table.fixture.json';
import matchupsData from '../../public/data/matchups_slates.json';
import tipoff from '../fixtures/live/espn_inventory/nba_401909452_tipoff_scoreboard.json';
import q1Timeout from '../fixtures/live/espn_inventory/nba_401909452_q1_timeout_scoreboard.json';
import halftime from '../fixtures/live/espn_inventory/nba_401909452_halftime_scoreboard.json';

/**
 * Live win probability and its sparkline on the NBA cards (front-office#352, #353).
 *
 * The scoreboard is ESPN's own recorded payloads (tests/fixtures/live/espn_inventory: tip-off,
 * a first-quarter timeout and halftime of 401909452), re-pointed at the first tracked game in
 * the published data, served one per poll. CI never calls ESPN.
 *
 * Checks: one point per poll, the line after 3 polls with its text equivalent as the
 * accessible name, the line kept across in-site navigation (sessionStorage), "collecting…" in
 * a fresh context, the history dropped for a published final, and axe (serious/critical) on
 * /matchups and /live-wall in light and dark at desktop and 375 px.
 */
type Row = {
  game_id: string;
  game_date: string;
  home_team: string;
  away_team: string;
  is_completed: boolean;
  has_projection: boolean;
  predicted_winner: string | null;
};
const rows = (matchupsData as { matchups: Row[] }).matchups;
const tracked = rows
  .filter((g) => !g.is_completed && g.has_projection && g.predicted_winner)
  .sort((a, b) => a.game_date.localeCompare(b.game_date))[0];

const ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard**';
const KEY = (id: string) => `fo-wp-history:nba:${id}`;
const RECORDED = [tipoff, q1Timeout, halftime] as unknown as { events: Record<string, unknown>[] }[];

/** A recorded scoreboard with its one event re-pointed at the tracked game (status and score kept). */
function recorded(i: number, start: string) {
  const board = JSON.parse(JSON.stringify(RECORDED[Math.min(i, RECORDED.length - 1)])) as { events: Record<string, unknown>[] };
  const ev = board.events[0] as {
    id: string;
    date: string;
    competitions: { id?: string; competitors: { homeAway: string; team: { abbreviation: string } }[] }[];
  };
  ev.id = tracked.game_id;
  ev.date = start;
  for (const c of ev.competitions[0].competitors) c.team.abbreviation = c.homeAway === 'home' ? tracked.home_team : tracked.away_team;
  return { events: [ev] };
}

/**
 * Serves the recorded board for `state.phase` (the test moves it on before each poll, so the
 * nav badge's own scoreboard read cannot skip a board).
 */
async function serveRecorded(page: Page, start: string) {
  const state = { phase: 0 };
  await page.route('**/nav/switcher.json', (r) => r.fulfill({ json: switcherTable }));
  await page.route('**/live-config.json', (r) => r.fulfill({ json: { enabled: true } }));
  await page.route(ESPN_SCOREBOARD, (r) => {
    const body = recorded(state.phase, new Date(start).toISOString());
    return r.fulfill({ json: body, headers: { 'access-control-allow-origin': '*' } });
  });
  return state;
}

const storedPoints = (page: Page) =>
  page.evaluate((k) => {
    const raw = sessionStorage.getItem(k);
    return raw ? (JSON.parse(raw) as { points: [number, number][] }).points.length : 0;
  }, KEY(tracked.game_id));

const blocking = <T extends { impact?: string | null }>(v: T[]) => v.filter((x) => x.impact === 'serious' || x.impact === 'critical');

test.describe('Live win-probability sparkline (front-office#352, #353)', () => {
  test.skip(!tracked, 'no upcoming game with a projection in the published data');
  const start = tracked ? `${tracked.game_date}T19:00:00-05:00` : '';

  test('one point per poll, the line after 3 polls, kept across navigation, collecting in a fresh context', async ({ page, browser }) => {
    test.setTimeout(150_000);
    await page.clock.install({ time: new Date(start) });
    const served = await serveRecorded(page, start);

    await page.goto('/matchups', { waitUntil: 'domcontentloaded' });
    const card = page.getByTestId(`live-card-${tracked.game_id}`);
    await expect(card).toHaveAttribute('data-card-phase', 'live');
    const spark = card.getByTestId('wp-sparkline');
    await expect(spark).toHaveAttribute('data-state', 'collecting');
    await expect(card.getByTestId('wp-sparkline-collecting')).toContainText('collecting…');
    await expect(card.getByRole('link', { name: 'How this is computed' })).toHaveAttribute('href', /\/matchups\/methodology\/#live$/);
    await expect.poll(() => storedPoints(page)).toBe(1);

    served.phase = 1;
    await page.clock.runFor(31_000);
    await expect.poll(() => storedPoints(page)).toBe(2);
    await expect(spark).toHaveAttribute('data-state', 'collecting');

    served.phase = 2;
    await page.clock.runFor(31_000);
    // One point per poll: three polls, three points.
    await expect.poll(() => storedPoints(page)).toBe(3);
    await expect(spark).toHaveAttribute('data-state', 'line');

    // The accessible name is the text equivalent, which is also in the page.
    const text = (await card.getByTestId('wp-sparkline-text').textContent()) ?? '';
    expect(text).toMatch(new RegExp(`^${tracked.home_team} win probability (moved from \\d+% to \\d+%|stayed at \\d+%) over the last \\d+ min$`));
    await expect(card.getByRole('img', { name: text })).toBeVisible();
    // The line ends at the number the card shows now.
    const shown = await card.getByTestId(`live-card-wp-${tracked.game_id}`).textContent();
    const last = text.match(/(\d+)% over/)![1];
    expect(shown).toContain(`${tracked.home_team} ${last}%`);

    // Another page on the site and back: the line is still there (sessionStorage).
    await page.goto('/coaches', { waitUntil: 'domcontentloaded' });
    await expect(page.locator('main')).toBeVisible();
    await page.goto('/matchups', { waitUntil: 'domcontentloaded' });
    const back = page.getByTestId(`live-card-${tracked.game_id}`);
    await expect(back).toHaveAttribute('data-card-phase', 'live');
    await expect(back.getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'line');
    expect(await storedPoints(page)).toBeGreaterThanOrEqual(3);

    // A fresh context (a new tab with no history) collects from scratch.
    const fresh = await browser.newContext();
    const other = await fresh.newPage();
    await other.clock.install({ time: new Date(start) });
    await serveRecorded(other, start);
    await other.goto('/matchups', { waitUntil: 'domcontentloaded' });
    const freshCard = other.getByTestId(`live-card-${tracked.game_id}`);
    await expect(freshCard).toHaveAttribute('data-card-phase', 'live');
    await expect(freshCard.getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'collecting');
    await expect(freshCard.getByTestId('wp-sparkline-collecting')).toContainText('collecting…');
    await fresh.close();
  });

  test('a game the published data has as final keeps no history', async ({ page }) => {
    // The page lists published finals within 3 days of its build (app/matchups/page.tsx).
    const finals = rows
      .filter((g) => g.is_completed && Math.abs(Date.parse(`${g.game_date}T12:00:00Z`) - Date.now()) <= 3 * 86_400_000)
      .sort((a, b) => b.game_date.localeCompare(a.game_date));
    test.skip(finals.length === 0, 'no published final near this build');
    const done = finals[0];
    await page.route('**/nav/switcher.json', (r) => r.fulfill({ json: switcherTable }));
    await page.route('**/live-config.json', (r) => r.fulfill({ json: { enabled: false } }));
    await page.addInitScript(
      ([k]) => sessionStorage.setItem(k, JSON.stringify({ v: 1, points: [[Date.now(), 0.6]] })),
      [KEY(done.game_id)],
    );
    await page.goto('/matchups', { waitUntil: 'load' });
    // The init script re-seeds on every load; the page's own effect must then clear it.
    await expect.poll(() => page.evaluate((k) => sessionStorage.getItem(k), KEY(done.game_id))).toBeNull();
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    for (const viewport of [{ width: 1280, height: 900 }, { width: 375, height: 812 }]) {
      for (const route of ['/matchups', '/live-wall'] as const) {
        test(`axe: ${route} with a live line, ${colorScheme}, ${viewport.width}px`, async ({ page }) => {
          test.setTimeout(150_000);
          await page.setViewportSize(viewport);
          await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
          await page.clock.install({ time: new Date(start) });
          const served = await serveRecorded(page, start);
          await page.goto(route, { waitUntil: 'load' });
          const scope = route === '/matchups' ? `live-card-${tracked.game_id}` : `wall-spark-${tracked.game_id}`;
          await expect(page.getByTestId(scope)).toBeVisible();
          for (const phase of [1, 2]) {
            // Each poll's response must land (and schedule the next poll) before time moves on.
            await expect.poll(() => storedPoints(page)).toBe(phase);
            served.phase = phase;
            await page.clock.runFor(route === '/matchups' ? 31_000 : 11_000);
          }
          await expect.poll(() => storedPoints(page)).toBe(3);
          await expect(page.getByTestId(scope).getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'line');
          await expect(page.getByRole('link', { name: 'How this is computed' }).first()).toBeVisible();
          const results = await new AxeBuilder({ page })
            .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
            .analyze();
          const bad = blocking(results.violations).map((v) => ({ id: v.id, nodes: v.nodes.map((n) => n.target.join(' ')) }));
          expect(bad, JSON.stringify(bad, null, 2)).toEqual([]);
        });
      }
    }
  }
});
