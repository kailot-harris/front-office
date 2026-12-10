/**
 * The live game view in the shared detail panel on /matchups (front-office#283, spec
 * decision 6). The ESPN feeds are routed: the scoreboard reports one tracked game as in
 * progress and the summary is the recorded KC @ LAR play-by-play
 * (tests/fixtures/live/espn_summary_kc_la_final.json). No request reaches ESPN.
 *
 * The browser decides "today", so the clock is pinned to the tracked game's date. The
 * game comes from the published matchups and crosswalk files at run time, with the same
 * tracked-game rule as app/matchups/page.tsx (this week and next, with an ESPN event id).
 */
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';
import switcherTable from './switcher-table.fixture.json';
import summary from '../fixtures/live/espn_summary_kc_la_final.json';
import matchupsData from '../../public/data/matchups_current_week.json';
import crosswalk from '../../public/data/nfl_team_crosswalk.json';

interface WeekGame {
  game_id: string;
  week: number;
  gameday: string;
  home_team: string;
  away_team: string;
  projected_margin: number | null;
  has_projection?: boolean;
}

const LIVE_TABS = ['Game flow', 'Box score', 'Team stats', 'Drives', 'Key moments', 'Hot & cold'];

const eventIds = new Map(
  ((crosswalk as { games?: { game_id?: string; espn_event_id?: unknown }[] }).games ?? [])
    .filter((g) => g.game_id && g.espn_event_id != null && g.espn_event_id !== '')
    .map((g) => [g.game_id as string, String(g.espn_event_id)]),
);
const week = matchupsData as unknown as { active_week: number; matchups: WeekGame[] };
/** The earliest tracked game with a pre-game projection. */
const liveGame = week.matchups
  .filter(
    (m) =>
      (m.week === week.active_week || m.week === week.active_week + 1) &&
      eventIds.has(m.game_id) &&
      m.projected_margin != null,
  )
  .sort((a, b) => a.gameday.localeCompare(b.gameday))[0];

const panel = (page: Page) => page.getByTestId('detail-panel');
const query = (page: Page, k: string) => new URL(page.url()).searchParams.get(k);

/** Pin the clock to game night, stand in for the switcher table, and serve both ESPN feeds. */
async function setUp(page: Page) {
  const g = liveGame!;
  const eventId = eventIds.get(g.game_id)!;
  // 21:30 ET on game day: after 06:00, so the page asks for exactly today's scoreboard.
  await page.clock.setFixedTime(new Date(`${g.gameday}T21:30:00-05:00`));
  await page.route('**/nav/switcher.json', (r) => r.fulfill({ json: switcherTable }));
  await page.route('**/live-config.json', (r) => r.fulfill({ json: { enabled: true } }));
  const cors = { 'access-control-allow-origin': '*' };
  const scoreboard = {
    events: [
      {
        id: eventId,
        date: `${g.gameday}T01:15Z`,
        status: {
          clock: 600,
          displayClock: '10:00',
          period: 3,
          type: { name: 'STATUS_IN_PROGRESS', state: 'in', completed: false, shortDetail: '10:00 - 3rd' },
        },
        competitions: [
          {
            competitors: [
              { homeAway: 'home', score: '17', team: { id: '1', abbreviation: g.home_team } },
              { homeAway: 'away', score: '14', team: { id: '2', abbreviation: g.away_team } },
            ],
          },
        ],
      },
    ],
  };
  await page.route('https://site.api.espn.com/**', (r) => {
    const url = r.request().url();
    if (url.includes('/scoreboard')) return r.fulfill({ json: scoreboard, headers: cors });
    if (url.includes('/summary') && url.includes(`event=${eventId}`)) return r.fulfill({ json: summary, headers: cors });
    return r.fulfill({ status: 404, json: {}, headers: cors });
  });
}

async function expectLiveTabs(page: Page) {
  const p = panel(page);
  await expect(p).toBeVisible();
  await expect(p).toHaveAttribute('data-detail-id', liveGame!.game_id);
  await expect(p.getByTestId(`live-detail-${liveGame!.game_id}`)).toBeVisible();
  await expect(p.getByRole('tab')).toHaveText(LIVE_TABS);
}

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('live game in the detail panel on /matchups', () => {
  test.beforeEach(async ({ page }) => {
    test.skip(!liveGame, 'no tracked game with a projection in the published data');
    await setUp(page);
  });

  test('the Live today tile opens the panel with the live tabs, Hot & cold included; nothing renders inline', async ({ page }) => {
    await page.goto('/matchups', { waitUntil: 'networkidle' });
    const follow = page.getByTestId(`live-follow-${liveGame!.game_id}`);
    await expect(follow).toBeVisible();
    await follow.click();

    await expectLiveTabs(page);
    expect(query(page, 'game')).toBe(liveGame!.game_id);
    // The only live view on the page is the one in the panel.
    await expect(page.locator('section[data-testid^="live-detail-"]')).toHaveCount(1);
    await expect(panel(page).getByRole('tab', { name: /Model Attribution/ })).toHaveCount(0);
    await expect(panel(page).getByTestId('recent-plays').locator('li').first()).toBeVisible();

    await panel(page).getByRole('tab', { name: 'Hot & cold' }).click();
    await expect(panel(page).getByRole('tab', { name: 'Hot & cold' })).toHaveAttribute('aria-selected', 'true');
    await expect(panel(page).locator('[data-testid^="hotcold-"]').first()).toBeVisible();
    // Team names link to team pages, and no link sits in a button or another link.
    expect(await panel(page).locator('a[data-team-link]').count()).toBeGreaterThan(0);
    expect(await page.locator('button a, a a').count()).toBe(0);

    // Closing clears the query.
    await page.getByTestId('detail-panel-close').click();
    await expect(panel(page)).toHaveCount(0);
    expect(query(page, 'game')).toBeNull();
    expect(query(page, 'live')).toBeNull();
  });

  test('a ?live=<id> deep link opens the panel with the live tabs, and close clears the query', async ({ page }) => {
    await page.goto(`/matchups?live=${liveGame!.game_id}`, { waitUntil: 'networkidle' });
    await expectLiveTabs(page);
    expect(query(page, 'game')).toBe(liveGame!.game_id);
    expect(query(page, 'live')).toBeNull();

    await page.keyboard.press('Escape');
    await expect(panel(page)).toHaveCount(0);
    expect(query(page, 'game')).toBeNull();
    expect(query(page, 'live')).toBeNull();
  });

  test('the live wall link (?game=<id>&live=<id>) opens one panel with the live tabs', async ({ page }) => {
    await page.goto(`/matchups/?game=${liveGame!.game_id}&live=${liveGame!.game_id}`, { waitUntil: 'networkidle' });
    await expectLiveTabs(page);
    await expect(page.getByTestId('detail-panel')).toHaveCount(1);
    await expect(page.locator('section[data-testid^="live-detail-"]')).toHaveCount(1);
  });

  test('axe finds no serious or critical violations with the live panel open', async ({ page }) => {
    test.setTimeout(120_000);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(`/matchups?game=${liveGame!.game_id}`, { waitUntil: 'networkidle' });
    await expectLiveTabs(page);
    await expect(panel(page).getByTestId('recent-plays').locator('li').first()).toBeVisible();

    const blocking: string[] = [];
    for (const name of LIVE_TABS) {
      await panel(page).getByRole('tab', { name }).click();
      const results = await new AxeBuilder({ page })
        .include('[data-testid="detail-panel"]')
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
        .analyze();
      for (const v of results.violations) {
        if (v.impact !== 'serious' && v.impact !== 'critical') continue;
        blocking.push(`${name}: ${v.id} (${v.impact}): ${v.nodes.map((n) => `${n.target.join(' ')} :: ${n.failureSummary ?? ''}`).join('; ')}`);
      }
    }
    expect(blocking).toEqual([]);
  });

  test('on a 375px viewport the live panel is a full-height sheet with no sideways overflow on any tab', async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 812 });
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.goto(`/matchups?game=${liveGame!.game_id}`, { waitUntil: 'networkidle' });
    await expectLiveTabs(page);
    await expect(panel(page).getByTestId('recent-plays').locator('li').first()).toBeVisible();

    const box = await panel(page).boundingBox();
    expect(box).not.toBeNull();
    expect(Math.round(box!.x)).toBe(0);
    expect(Math.round(box!.y)).toBe(0);
    expect(Math.round(box!.width)).toBe(375);
    expect(Math.round(box!.height)).toBe(812);

    for (const name of LIVE_TABS) {
      await panel(page).getByRole('tab', { name }).click();
      const overflow = await panel(page).evaluate((el) => {
        const body = el.querySelector('.fo-detail-body') as HTMLElement;
        return Math.max(el.scrollWidth - el.clientWidth, body.scrollWidth - body.clientWidth);
      });
      expect(overflow, `${name} overflows the sheet`).toBeLessThanOrEqual(1);
    }
    // The page behind the sheet does not scroll sideways either.
    const pageOverflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
    expect(pageOverflow).toBeLessThanOrEqual(1);
  });
});
