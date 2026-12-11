import { expect, test, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import matchupsData from '../../public/data/matchups_slates.json';

/**
 * Live cards (front-office#351): a matchups-page Today card walks scheduled -> live -> final
 * (graded where refresh_live_results.R would grade, and labelled) with no page reload, from a
 * scoreboard fixture in ESPN's shape. CI never calls ESPN: the scoreboard and live-config.json
 * are both routed, and the clock is installed at the tracked game's tip-off.
 */
const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;

type Row = {
  game_id: string;
  game_date: string;
  home_team: string;
  away_team: string;
  is_completed: boolean;
  predicted_winner: string | null;
  has_logged_prediction: boolean;
  projection_basis: string | null;
};
const tracked = (matchupsData as unknown as { matchups: Row[] }).matchups
  .filter((g) => !g.is_completed)
  .sort((a, b) => a.game_date.localeCompare(b.game_date) || a.game_id.localeCompare(b.game_id))[0];

/** Same rule as lib/live/cardState.ts committedPick (and refresh_live_results.R can_grade). */
function expectedPick(g: Row): string | null {
  const b = g.projection_basis;
  const can = g.has_logged_prediction === true || b === 'logged_model' || b === 'logged_model_prob_only';
  return can && b !== 'team_rating_differential' && g.predicted_winner ? g.predicted_winner : null;
}

const ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports/basketball/wnba/scoreboard**';
type Phase = 'pre' | 'in' | 'post';

/** One event in ESPN's scoreboard shape. The final is home 81, away 79. */
function scoreboard(phase: Phase, start: string) {
  const g = tracked;
  const [name, period, clock, home, away, detail] =
    phase === 'pre'
      ? ['STATUS_SCHEDULED', 0, 600, '0', '0', '7:00 PM EDT']
      : phase === 'in'
        ? ['STATUS_IN_PROGRESS', 2, 300, '40', '38', '5:00 - 2nd']
        : ['STATUS_FINAL', 4, 0, '81', '79', 'Final'];
  return {
    events: [
      {
        id: g.game_id,
        date: start,
        status: {
          clock,
          displayClock: `${Math.floor(Number(clock) / 60)}:${String(Number(clock) % 60).padStart(2, '0')}`,
          period,
          type: { name, state: phase, completed: phase === 'post', shortDetail: detail },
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

async function setUp(page: Page, initial: Phase) {
  const start = `${tracked.game_date}T19:00:00-04:00`;
  await page.clock.install({ time: new Date(start) });
  await page.route('**/live-config.json', (r) => r.fulfill({ json: { enabled: true } }));
  const state = { phase: initial };
  await page.route(ESPN_SCOREBOARD, (r) =>
    r.fulfill({ json: scoreboard(state.phase, new Date(start).toISOString()), headers: { 'access-control-allow-origin': '*' } }),
  );
  return state;
}

async function expectNoSeriousAxe(page: Page, selector: string) {
  const results = await new AxeBuilder({ page })
    .include(selector)
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
    .analyze();
  expect(results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical')).toEqual([]);
}

test.describe('Live cards (front-office#351)', () => {
  test.skip(!tracked, 'no game without a published result in matchups_slates.json (offseason)');

  for (const viewport of [{ width: 1280, height: 900 }, { width: 390, height: 844 }]) {
    test(`a Today card goes scheduled -> live -> final without a reload (${viewport.width}px)`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.setViewportSize(viewport);
      const feed = await setUp(page, 'pre');
      await page.goto(`${BASE}/matchups/`, { waitUntil: 'domcontentloaded' });
      // A reload would wipe this marker.
      await page.evaluate(() => ((window as unknown as { __liveCardsNoReload?: boolean }).__liveCardsNoReload = true));
      const strip = page.getByTestId('matchups-live');
      const card = strip.locator(`[data-testid="matchups-live-game"][data-game-id="${tracked.game_id}"]`);
      await expect(card).toHaveAttribute('data-card-phase', 'scheduled');
      await expect(card).toContainText(`${tracked.away_team} @ ${tracked.home_team}`);
      const totals = await page.locator('header', { has: page.locator('h1') }).innerText();

      feed.phase = 'in';
      await page.clock.runFor(31_000);
      await expect(card).toHaveAttribute('data-card-phase', 'live');
      await expect(card).toContainText(`${tracked.away_team} 38 @ ${tracked.home_team} 40`);
      await expect(card).toContainText('5:00 - 2nd');

      feed.phase = 'post';
      await page.clock.runFor(31_000);
      await expect(card).toHaveAttribute('data-card-phase', 'final-unpublished');
      await expect(card).toContainText(`${tracked.away_team} 79 @ ${tracked.home_team} 81`);
      await expect(card.getByTestId('matchups-live-unpublished')).toHaveText('Final, not yet in season totals');
      const pick = expectedPick(tracked);
      if (pick) {
        await expect(card.getByTestId('matchups-live-grade')).toContainText(pick === tracked.home_team ? 'Pick correct' : 'Pick incorrect');
      } else {
        // refresh_live_results.R would not grade this game, so the card carries no mark.
        await expect(card.getByTestId('matchups-live-grade')).toHaveCount(0);
      }

      // Season totals are never overlaid, and the page never reloaded.
      expect(await page.locator('header', { has: page.locator('h1') }).innerText()).toBe(totals);
      expect(await page.evaluate(() => (window as unknown as { __liveCardsNoReload?: boolean }).__liveCardsNoReload)).toBe(true);
      await expectNoSeriousAxe(page, '[data-testid="matchups-live"]');
    });
  }

  test('the team schedule and the game panel show the unpublished final too', async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 900 });
    await setUp(page, 'post');

    await page.goto(`${BASE}/teams/${tracked.home_team}/`, { waitUntil: 'domcontentloaded' });
    const teamRow = page.locator(`[data-testid="team-live-results-game"][data-game-id="${tracked.game_id}"]`);
    await expect(teamRow).toHaveAttribute('data-card-phase', 'final-unpublished');
    await expect(teamRow).toContainText('Final, not yet in season totals');
    await expectNoSeriousAxe(page, '[data-testid="team-live-results"]');

    await page.goto(`${BASE}/matchups/?game=${tracked.game_id}`, { waitUntil: 'domcontentloaded' });
    const panelRow = page.locator(`[data-testid="game-panel-live-game"][data-game-id="${tracked.game_id}"]`);
    await expect(panelRow).toHaveAttribute('data-card-phase', 'final-unpublished');
    await expect(panelRow).toContainText(`${tracked.away_team} 79 @ ${tracked.home_team} 81`);
  });

  test('a failing feed leaves the published data with a muted note', async ({ page }) => {
    await page.clock.install({ time: new Date(`${tracked.game_date}T19:00:00-04:00`) });
    await page.route('**/live-config.json', (r) => r.fulfill({ json: { enabled: true } }));
    await page.route(ESPN_SCOREBOARD, (r) => r.fulfill({ status: 503, body: '' }));
    await page.goto(`${BASE}/matchups/`, { waitUntil: 'domcontentloaded' });
    await expect(page.getByTestId('matchups-live-unavailable')).toHaveText('Live scores unavailable; showing last published results');
    await expect(page.getByTestId('matchups-live-game')).toHaveCount(0);
  });
});
