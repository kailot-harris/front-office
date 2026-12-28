import { expect, test, type Locator, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import fixture from '../fixtures/mlb-scoreboard-20261030.json';

/**
 * MLB live cards (front-office#351): the Matchups Today card walks scheduled -> live -> final
 * (graded against the committed pick, and labelled) with no page reload, and the game panel and
 * team page show the unpublished final, all from the recorded scoreboard fixture
 * (tests/fixtures/mlb-scoreboard-20261030.json). CI never calls ESPN: the scoreboard and
 * live-config.json are routed, any other ESPN request is aborted, and the clock is installed at
 * the tracked game's first pitch.
 *
 * The tracked game is game_pk 849801, TB @ MIL on 2026-10-30, "Scheduled" with home_win_prob
 * 0.5737 (so the committed pick is MIL) in the recorded slate
 * tests/fixtures/mlb-matchups-week32-20261030.json. The pages under test are the real Matchups
 * body and team schedule section rendered from that slate by the test-only fixture pages in
 * app/e2e-fixtures/live-cards/ (served by the FO_E2E_FIXTURES=1 server), so the spec does not
 * depend on the published data still holding an unplayed game: after the season, it holds none.
 * The projects (light, dark) run every test in both colour schemes; each test runs at desktop
 * and at 375 px.
 */
const GAME = { id: '849801', home: 'MIL', away: 'TB', pick: 'MIL' };
const START = new Date('2026-10-31T00:08:00Z'); // 20:08 ET on 2026-10-30
const ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports/baseball/mlb/scoreboard**';
type Phase = 'pre' | 'in' | 'post';

// Test-only fixture pages (front-office#382 pattern); only the FO_E2E_FIXTURES=1 server serves them.
const FIXTURE_BASE = process.env.E2E_FIXTURE_BASE_URL;
const MATCHUPS_URL = `${FIXTURE_BASE}/e2e-fixtures/live-cards/matchups/`;
const TEAM_URL = `${FIXTURE_BASE}/e2e-fixtures/live-cards/team/`;

const VIEWPORTS = [
  { name: 'desktop', width: 1280, height: 900 },
  { name: '375px', width: 375, height: 812 },
];

async function setUp(page: Page, initial: Phase | 'fail') {
  await page.clock.install({ time: START });
  await page.route('**/live-config.json', (r) => r.fulfill({ json: { enabled: true } }));
  const feed = { phase: initial, calls: 0 };
  await page.route('https://site.api.espn.com/**', (r) => r.abort());
  await page.route(ESPN_SCOREBOARD, (r) => {
    feed.calls += 1;
    if (feed.phase === 'fail') return r.fulfill({ status: 503, body: '' });
    return r.fulfill({ json: fixture[feed.phase], headers: { 'access-control-allow-origin': '*' } });
  });
  return feed;
}

/**
 * Waits for the first live element after a navigation, so the assertions after it check
 * content rather than race the page start. goto() returns at domcontentloaded, but the live
 * strip is rendered only in the browser: after hydration, then the slate, then the first
 * scoreboard answer. On a busy CI runner that can take longer than the 5 s an expect() polls
 * (MLB-Analytics#334; the same fault as waitForPlayerPanel in player-panel.spec.ts). The wait
 * has its own bound because without one a strip that never renders would hold a worker for
 * the whole test timeout, in every live-cards test. Every assertion keeps its normal 5 s.
 */
const LIVE_READY_MS = 60_000;
async function waitForLive(element: Locator): Promise<void> {
  await element.waitFor({ timeout: LIVE_READY_MS });
}

async function expectNoSeriousAxe(page: Page, selector: string) {
  const results = await new AxeBuilder({ page })
    .include(selector)
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
    .analyze();
  const blocking = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
  expect(blocking.map((v) => `${v.id}: ${v.nodes.map((n) => n.target.join(' ')).join(', ')}`)).toEqual([]);
}

const seasonRecord = (page: Page) => page.getByText('Season Record').locator('..').innerText();

test.describe('MLB live cards (front-office#351)', () => {
  test.skip(!FIXTURE_BASE, 'E2E_FIXTURE_BASE_URL is set by playwright.config.ts (fixture server)');
  for (const vp of VIEWPORTS) {
    test(`a Today card goes scheduled -> live -> final without a reload (${vp.name})`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.setViewportSize({ width: vp.width, height: vp.height });
      const feed = await setUp(page, 'pre');
      await page.goto(MATCHUPS_URL, { waitUntil: 'domcontentloaded' });
      // A reload would wipe this marker.
      await page.evaluate(() => ((window as unknown as { __liveCardsNoReload?: boolean }).__liveCardsNoReload = true));
      const card = page.locator(`[data-testid="matchups-live-game"][data-game-id="${GAME.id}"]`);
      await waitForLive(card);
      await expect(card).toHaveAttribute('data-card-phase', 'scheduled');
      await expect(card).toContainText(`${GAME.away} @ ${GAME.home}`);
      const totals = await seasonRecord(page);
      await expectNoSeriousAxe(page, '[data-testid="matchups-live"]');

      feed.phase = 'in';
      await page.clock.runFor(31_000);
      await expect(card).toHaveAttribute('data-card-phase', 'live');
      await expect(card).toContainText(`${GAME.away} 3 @ ${GAME.home} 2`);
      await expect(card.getByTestId('matchups-live-state')).toHaveText('Bottom 7th · 1 out · Runners on 1st and 3rd');
      await expect(card.getByTestId('matchups-live-last-play')).toContainText('Single to right field');
      await expectNoSeriousAxe(page, '[data-testid="matchups-live"]');

      feed.phase = 'post';
      await page.clock.runFor(31_000);
      await expect(card).toHaveAttribute('data-card-phase', 'final-unpublished');
      await expect(card).toContainText(`${GAME.away} 3 @ ${GAME.home} 4`);
      await expect(card.getByTestId('matchups-live-grade')).toContainText(`Pick correct (picked ${GAME.pick})`);
      await expect(card.getByTestId('matchups-live-unpublished')).toHaveText('Final, not yet in season totals');

      // Season totals are never overlaid, and the page never reloaded.
      expect(await seasonRecord(page)).toBe(totals);
      expect(await page.evaluate(() => (window as unknown as { __liveCardsNoReload?: boolean }).__liveCardsNoReload)).toBe(true);
      expect(feed.calls).toBeGreaterThanOrEqual(3);
      await expectNoSeriousAxe(page, '[data-testid="matchups-live"]');
    });

    test(`the game panel and the team page show the unpublished final (${vp.name})`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.setViewportSize({ width: vp.width, height: vp.height });
      await setUp(page, 'post');

      await page.goto(`${MATCHUPS_URL}?game=${GAME.id}`, { waitUntil: 'domcontentloaded' });
      const panelRow = page.locator(`[data-testid="game-panel-live-game"][data-game-id="${GAME.id}"]`);
      await waitForLive(panelRow);
      await expect(panelRow).toHaveAttribute('data-card-phase', 'final-unpublished');
      await expect(panelRow).toContainText(`${GAME.away} 3 @ ${GAME.home} 4`);
      await expect(panelRow.getByTestId('game-panel-live-grade')).toContainText('Pick correct');
      await expect(panelRow).toContainText('Final, not yet in season totals');
      // The published panel content is still there underneath.
      await expect(page.getByTestId('game-panel-status')).toHaveText('Scheduled');
      await expectNoSeriousAxe(page, '[data-testid="game-panel"]');

      await page.goto(TEAM_URL, { waitUntil: 'domcontentloaded' });
      const teamRow = page.locator(`[data-testid="team-live-results-game"][data-game-id="${GAME.id}"]`);
      await waitForLive(teamRow);
      await expect(teamRow).toHaveAttribute('data-card-phase', 'final-unpublished');
      await expect(teamRow).toContainText('Final, not yet in season totals');
      await expect(teamRow.getByTestId('team-live-results-grade')).toContainText('Pick correct');
      // The published schedule row is unchanged.
      await expect(page.locator(`[data-testid="team-schedule-game"][data-game-id="${GAME.id}"]`)).toHaveAttribute('data-completed', 'false');
      await expectNoSeriousAxe(page, '[data-testid="team-live-results"]');
    });

    test(`a failing feed leaves the published data with "Live scores unavailable" (${vp.name})`, async ({ page }) => {
      await page.setViewportSize({ width: vp.width, height: vp.height });
      await setUp(page, 'fail');
      await page.goto(MATCHUPS_URL, { waitUntil: 'domcontentloaded' });
      await waitForLive(page.getByTestId('matchups-live-unavailable'));
      await expect(page.getByTestId('matchups-live-unavailable')).toHaveText('Live scores unavailable; showing last published results');
      await expect(page.getByTestId('matchups-live-game')).toHaveCount(0);
      await expect(page.getByText('Season Record')).toBeVisible();
      await expectNoSeriousAxe(page, '[data-testid="matchups-live-unavailable"]');

      await page.goto(TEAM_URL, { waitUntil: 'domcontentloaded' });
      await waitForLive(page.getByTestId('team-live-results-unavailable'));
      await expect(page.getByTestId('team-live-results-unavailable')).toHaveText('Live scores unavailable; showing last published results');
      await expect(page.locator(`[data-testid="team-schedule-game"][data-game-id="${GAME.id}"]`)).toBeVisible();
    });
  }
});
