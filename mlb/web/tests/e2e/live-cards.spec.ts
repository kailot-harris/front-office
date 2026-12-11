import { expect, test, type Page } from '@playwright/test';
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
 * The tracked game is game_pk 849801, TB @ MIL on 2026-10-30, still "Scheduled" in the published
 * matchups/week-32.json with home_win_prob 0.5737, so the committed pick is MIL.
 * The projects (light, dark) run every test in both colour schemes; each test runs at desktop
 * and at 375 px.
 */
const GAME = { id: '849801', home: 'MIL', away: 'TB', pick: 'MIL' };
const START = new Date('2026-10-31T00:08:00Z'); // 20:08 ET on 2026-10-30
const ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports/baseball/mlb/scoreboard**';
type Phase = 'pre' | 'in' | 'post';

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
  for (const vp of VIEWPORTS) {
    test(`a Today card goes scheduled -> live -> final without a reload (${vp.name})`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.setViewportSize({ width: vp.width, height: vp.height });
      const feed = await setUp(page, 'pre');
      await page.goto('/matchups/', { waitUntil: 'domcontentloaded' });
      // A reload would wipe this marker.
      await page.evaluate(() => ((window as unknown as { __liveCardsNoReload?: boolean }).__liveCardsNoReload = true));
      const card = page.locator(`[data-testid="matchups-live-game"][data-game-id="${GAME.id}"]`);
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

      await page.goto(`/matchups/?game=${GAME.id}`, { waitUntil: 'domcontentloaded' });
      const panelRow = page.locator(`[data-testid="game-panel-live-game"][data-game-id="${GAME.id}"]`);
      await expect(panelRow).toHaveAttribute('data-card-phase', 'final-unpublished');
      await expect(panelRow).toContainText(`${GAME.away} 3 @ ${GAME.home} 4`);
      await expect(panelRow.getByTestId('game-panel-live-grade')).toContainText('Pick correct');
      await expect(panelRow).toContainText('Final, not yet in season totals');
      // The published panel content is still there underneath.
      await expect(page.getByTestId('game-panel-status')).toHaveText('Scheduled');
      await expectNoSeriousAxe(page, '[data-testid="game-panel"]');

      await page.goto(`/teams/${GAME.home}/`, { waitUntil: 'domcontentloaded' });
      const teamRow = page.locator(`[data-testid="team-live-results-game"][data-game-id="${GAME.id}"]`);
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
      await page.goto('/matchups/', { waitUntil: 'domcontentloaded' });
      await expect(page.getByTestId('matchups-live-unavailable')).toHaveText('Live scores unavailable; showing last published results');
      await expect(page.getByTestId('matchups-live-game')).toHaveCount(0);
      await expect(page.getByText('Season Record')).toBeVisible();
      await expectNoSeriousAxe(page, '[data-testid="matchups-live-unavailable"]');

      await page.goto(`/teams/${GAME.home}/`, { waitUntil: 'domcontentloaded' });
      await expect(page.getByTestId('team-live-results-unavailable')).toHaveText('Live scores unavailable; showing last published results');
      await expect(page.locator(`[data-testid="team-schedule-game"][data-game-id="${GAME.id}"]`)).toBeVisible();
    });
  }
});
