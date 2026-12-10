import { expect, test } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import switcherTable from './switcher-table.fixture.json';
import matchupsData from '../../public/data/matchups_current_week.json';
import crosswalk from '../../public/data/nfl_team_crosswalk.json';

/**
 * Live cards (front-office#351): a Today card walks scheduled -> live -> final (graded, labelled)
 * with no page reload, from a scoreboard fixture in ESPN's shape. CI never calls ESPN. The game is
 * the earliest tracked, not yet completed game with a committed projection (same rule as
 * app/matchups/page.tsx: this week and next, with an ESPN event id).
 */
interface WeekGame {
  game_id: string;
  week: number;
  gameday: string;
  home_team: string;
  away_team: string;
  projected_margin: number | null;
  is_completed?: boolean;
}
const eventIds = new Map(
  ((crosswalk as { games?: { game_id?: string; espn_event_id?: unknown }[] }).games ?? [])
    .filter((g) => g.game_id && g.espn_event_id != null && g.espn_event_id !== '')
    .map((g) => [g.game_id as string, String(g.espn_event_id)]),
);
const week = matchupsData as unknown as { active_week: number; matchups: WeekGame[] };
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

function scoreboard(phase: 'pre' | 'in' | 'post', start: string) {
  const g = tracked;
  const [name, period, clock, home, away] =
    phase === 'pre' ? ['STATUS_SCHEDULED', 0, 900, '0', '0'] : phase === 'in' ? ['STATUS_IN_PROGRESS', 2, 300, '14', '10'] : ['STATUS_FINAL', 4, 0, '24', '17'];
  return {
    events: [
      {
        id: eventIds.get(g.game_id),
        date: start,
        status: {
          clock,
          displayClock: `${Math.floor(Number(clock) / 60)}:${String(Number(clock) % 60).padStart(2, '0')}`,
          period,
          type: { name, state: phase, completed: phase === 'post', shortDetail: phase === 'post' ? 'Final' : phase === 'in' ? '5:00 - 2nd' : '1:00 PM' },
        },
        competitions: [
          {
            competitors: [
              { homeAway: 'home', score: home, team: { id: '1', abbreviation: g.home_team } },
              { homeAway: 'away', score: away, team: { id: '2', abbreviation: g.away_team } },
            ],
          },
        ],
      },
    ],
  };
}

test.describe('Live cards (front-office#351)', () => {
  test.skip(!tracked, 'no tracked, not yet completed game with a committed projection in the published data');

  for (const viewport of [{ width: 1280, height: 900 }, { width: 390, height: 844 }]) {
    test(`a Today card goes scheduled -> live -> final without a reload (${viewport.width}px)`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.setViewportSize(viewport);
      const start = `${tracked.gameday}T13:00:00-05:00`;
      await page.clock.install({ time: new Date(start) });
      await page.route('**/nav/switcher.json', (r) => r.fulfill({ json: switcherTable }));
      await page.route('**/live-config.json', (r) => r.fulfill({ json: { enabled: true } }));
      let phase: 'pre' | 'in' | 'post' = 'pre';
      await page.route(ESPN_SCOREBOARD, (r) =>
        r.fulfill({ json: scoreboard(phase, new Date(start).toISOString()), headers: { 'access-control-allow-origin': '*' } }),
      );

      await page.goto('/matchups', { waitUntil: 'domcontentloaded' });
      const card = page.getByTestId(`live-card-${tracked.game_id}`);
      await expect(card).toHaveAttribute('data-card-phase', 'scheduled');

      phase = 'in';
      await page.clock.runFor(31_000);
      await expect(card).toHaveAttribute('data-card-phase', 'live');

      phase = 'post';
      await page.clock.runFor(31_000);
      await expect(card).toHaveAttribute('data-card-phase', 'final-unpublished');
      await expect(page.getByTestId(`live-card-unpublished-${tracked.game_id}`)).toHaveText('Final, not yet in season totals');
      // The fixture's final is home 24, away 17; the committed pick is the side projected_margin favours.
      const want = (tracked.projected_margin as number) > 0 ? 'Pick correct' : 'Pick incorrect';
      await expect(page.getByTestId(`live-card-grade-${tracked.game_id}`)).toContainText(want);

      const results = await new AxeBuilder({ page })
        .include(`[data-testid="live-card-${tracked.game_id}"]`)
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
        .analyze();
      expect(results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical')).toEqual([]);
    });
  }
});
