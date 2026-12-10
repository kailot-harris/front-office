import { expect, test, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import switcherTable from './switcher-table.fixture.json';
import matchupsData from '../../public/data/matchups_current_week.json';
import crosswalk from '../../public/data/nfl_team_crosswalk.json';
import recorded from '../fixtures/live/espn_inventory/scoreboard_20261206_pre.json';

/**
 * Live win probability on the cards (front-office#352) and its browser-collected sparkline
 * (front-office#353), against the production export. ESPN is never called: every scoreboard
 * poll is served from a recorded ESPN scoreboard (tests/fixtures/live/espn_inventory), with the
 * tracked game's id, teams, clock and score filled in per poll.
 *
 *   - three polls give three points and a line whose accessible name is the text equivalent;
 *   - moving to another page and back keeps the line (sessionStorage);
 *   - a fresh browser context says "collecting…";
 *   - axe (serious/critical) on the touched pages, light and dark, desktop and 375 px.
 */
interface WeekGame {
  game_id: string;
  week: number;
  gameday: string;
  home_team: string;
  away_team: string;
  projected_margin: number | null;
  home_win_prob?: number | null;
  is_completed?: boolean;
}
const eventIds = new Map(
  ((crosswalk as { games?: { game_id?: string; espn_event_id?: unknown }[] }).games ?? [])
    .filter((g) => g.game_id && g.espn_event_id != null && g.espn_event_id !== '')
    .map((g) => [g.game_id as string, String(g.espn_event_id)]),
);
const week = matchupsData as unknown as { active_week: number; matchups: WeekGame[] };
// Same rule as live-cards.spec.ts: the earliest tracked, not yet completed game with a committed projection.
const tracked = week.matchups
  .filter(
    (m) =>
      (m.week === week.active_week || m.week === week.active_week + 1) &&
      eventIds.has(m.game_id) &&
      !m.is_completed &&
      typeof m.projected_margin === 'number' &&
      m.projected_margin !== 0,
  )
  .sort((a, b) => a.gameday.localeCompare(b.gameday))[0];

const ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard**';
/** Q3 polls (outside every clutch window, so the card polls every 30 s): [home, away, clock]. */
const POLLS: [number, number, number][] = [
  [14, 10, 600],
  [14, 17, 540],
  [21, 17, 480],
  [21, 20, 420],
];

type RecordedEvent = (typeof recorded)['events'][number];

/** One poll's scoreboard: the recorded event, re-pointed at the tracked game and put in progress. */
function scoreboard(poll: number, start: string) {
  const [home, away, clock] = POLLS[Math.min(poll, POLLS.length - 1)];
  const ev = JSON.parse(JSON.stringify(recorded.events[0])) as RecordedEvent & Record<string, unknown>;
  const id = eventIds.get(tracked.game_id)!;
  ev.id = id;
  ev.date = start;
  ev.status = {
    ...ev.status,
    clock,
    displayClock: `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')}`,
    period: 3,
    type: { ...ev.status.type, name: 'STATUS_IN_PROGRESS', state: 'in', completed: false, shortDetail: `${Math.floor(clock / 60)}:${String(clock % 60).padStart(2, '0')} - 3rd` },
  };
  const comp = ev.competitions[0] as unknown as Record<string, unknown> & { competitors: Record<string, unknown>[] };
  comp.id = id;
  delete comp.situation;
  comp.competitors = comp.competitors.map((c) => {
    const side = c.homeAway as 'home' | 'away';
    const abbr = side === 'home' ? tracked.home_team : tracked.away_team;
    return { ...c, score: String(side === 'home' ? home : away), team: { ...(c.team as object), abbreviation: abbr } };
  });
  return { ...recorded, events: [ev] };
}

const start = tracked ? `${tracked.gameday}T13:00:00-05:00` : '';

/** Routes the site's own fetches and ESPN; returns a counter of scoreboard polls served. */
async function serve(page: Page) {
  let polls = 0;
  await page.route('**/nav/switcher.json', (r) => r.fulfill({ json: switcherTable }));
  await page.route('**/live-config.json', (r) => r.fulfill({ json: { enabled: true } }));
  await page.route(ESPN_SCOREBOARD, (r) => {
    const body = scoreboard(polls, new Date(start).toISOString());
    polls += 1;
    return r.fulfill({ json: body, headers: { 'access-control-allow-origin': '*' } });
  });
  return { count: () => polls };
}

const WCAG_TAGS = ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'];
async function blockingAxe(page: Page) {
  const results = await new AxeBuilder({ page }).withTags(WCAG_TAGS).analyze();
  return results.violations
    .filter((v) => v.impact === 'serious' || v.impact === 'critical')
    .map((v) => `${v.impact} ${v.id} (${v.nodes.length}): ${v.nodes.slice(0, 3).map((n) => n.target.join(' ')).join(' | ')}`);
}

test.describe('Live win probability and sparkline (front-office#352, #353)', () => {
  test.skip(!tracked, 'no tracked, not yet completed game with a committed projection in the published data');

  test('one point per poll, the line and its name, kept across pages, "collecting…" in a fresh context', async ({ page, browser }) => {
    test.setTimeout(150_000);
    await page.clock.install({ time: new Date(start) });
    const feed = await serve(page);

    await page.goto('/matchups', { waitUntil: 'domcontentloaded' });
    const card = page.getByTestId(`live-card-${tracked.game_id}`);
    await expect(card).toHaveAttribute('data-card-phase', 'live');
    const spark = card.getByTestId('wp-sparkline');
    await expect(spark).toHaveAttribute('data-state', 'collecting');
    await expect(card.getByTestId('wp-sparkline-collecting')).toContainText('collecting…');

    // The probability has its methodology link, and the anchor it points at exists.
    const how = card.getByRole('link', { name: 'How this is computed' });
    await expect(how).toHaveAttribute('href', /\/matchups\/methodology\/#live$/);

    const key = `fo-wp-history:nfl:${tracked.game_id}`;
    const stored = () => page.evaluate((k) => (JSON.parse(sessionStorage.getItem(k) ?? '{"points":[]}') as { points: unknown[] }).points.length, key);
    await expect.poll(stored).toBe(1);
    await page.clock.runFor(31_000);
    await expect.poll(stored).toBe(2);
    await expect(spark).toHaveAttribute('data-state', 'collecting');
    await page.clock.runFor(31_000);
    await expect.poll(stored).toBe(3);
    // One scoreboard request per poll, no extra ESPN calls for the line.
    expect(feed.count()).toBe(3);

    await expect(spark).toHaveAttribute('data-state', 'line');
    const text = (await card.getByTestId('wp-sparkline-text').textContent())!;
    expect(text).toMatch(new RegExp(`^${tracked.home_team} win probability (moved from \\d+% to \\d+%|stayed at \\d+%) over the last \\d+ min$`));
    await expect(card.getByRole('img', { name: text })).toBeVisible();
    // The line's last point is the number on the card.
    const lastPct = text.match(/(\d+)% over/)![1];
    await expect(card.getByTestId(`live-wp-${tracked.game_id}`)).toContainText(`${tracked.home_team} ${lastPct}%`);

    // Another page on the site, then back: the line is still there before any new poll could make three points.
    await page.goto('/teams', { waitUntil: 'domcontentloaded' });
    await page.goto('/matchups', { waitUntil: 'domcontentloaded' });
    await expect(page.getByTestId(`live-card-${tracked.game_id}`).getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'line');
    // The methodology anchor exists on the built page.
    await page.goto('/matchups/methodology/#live', { waitUntil: 'domcontentloaded' });
    await expect(page.locator('section#live h2')).toHaveText('Live win probability');

    // A fresh browser context (a new tab of its own) has no history yet.
    const fresh = await browser.newContext();
    const other = await fresh.newPage();
    await other.clock.install({ time: new Date(start) });
    await serve(other);
    await other.goto('/matchups', { waitUntil: 'domcontentloaded' });
    const freshCard = other.getByTestId(`live-card-${tracked.game_id}`);
    await expect(freshCard).toHaveAttribute('data-card-phase', 'live');
    await expect(freshCard.getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'collecting');
    await expect(freshCard.getByTestId('wp-sparkline-collecting')).toContainText('collecting…');
    await fresh.close();
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    for (const viewport of [{ width: 1440, height: 900 }, { width: 375, height: 812 }]) {
      test(`axe on the touched pages with a line drawn (${colorScheme}, ${viewport.width}px)`, async ({ page }) => {
        test.setTimeout(150_000);
        await page.emulateMedia({ colorScheme });
        await page.setViewportSize(viewport);
        await page.clock.install({ time: new Date(start) });
        await serve(page);
        const key = `fo-wp-history:nfl:${tracked.game_id}`;
        const stored = () => page.evaluate((k) => (JSON.parse(sessionStorage.getItem(k) ?? '{"points":[]}') as { points: unknown[] }).points.length, key);

        await page.goto('/matchups', { waitUntil: 'domcontentloaded' });
        await expect(page.getByTestId(`live-card-${tracked.game_id}`)).toHaveAttribute('data-card-phase', 'live');
        await expect.poll(stored).toBe(1);
        await page.clock.runFor(31_000);
        await expect.poll(stored).toBe(2);
        await page.clock.runFor(31_000);
        await expect.poll(stored).toBe(3);
        await expect(page.getByTestId(`live-card-${tracked.game_id}`).getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'line');
        expect(await blockingAxe(page), `/matchups ${colorScheme} ${viewport.width}px`).toEqual([]);

        await page.goto('/live-wall', { waitUntil: 'domcontentloaded' });
        const tile = page.getByTestId(`wall-tile-${tracked.game_id}`);
        await expect(tile).toBeVisible();
        await expect(page.getByTestId(`wall-wp-how-${tracked.game_id}`)).toHaveText('How this is computed');
        await expect(tile.getByTestId('wp-sparkline')).toHaveAttribute('data-state', 'line');
        expect(await blockingAxe(page), `/live-wall ${colorScheme} ${viewport.width}px`).toEqual([]);

        await page.goto('/matchups/methodology', { waitUntil: 'domcontentloaded' });
        await expect(page.locator('section#live')).toBeVisible();
        expect(await blockingAxe(page), `/matchups/methodology ${colorScheme} ${viewport.width}px`).toEqual([]);
      });
    }
  }
});
