import fs from 'fs';
import path from 'path';
import { expect, test, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { STANDARD_SCORE_STATUS_TEXT, type StandardScoreStatus } from '../../components/fo-shared/standardScores';
import { HIDDEN_BY_DECISION_TEXT, type StandardScoreOwnerDecision } from '../../lib/standardScoreDisplay';
import { DEEP_LINK_TEST_TIMEOUT_MS, gotoPlayerDeepLink } from './playerDeepLink';

/**
 * Percentiles, z-scores and the outlier marker on the Players hub (front-office#384, WNBA
 * port of NBA_analytics#475),
 * on the static export: the projection table's PRA column, the league leader cards
 * (ranked, early read, hidden), the player panel and the methodology section.
 *
 * These checks run in the Percentile view (the switcher's choice is stored under
 * fo:score-view before each page load); score-view.spec.ts covers Raw and z-score.
 *
 * Axe with a tooltip open: same tags and serious/critical gate as axe.spec.ts.
 */
// The static export is served under the app's basePath, as in a11y.spec.ts.
const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;
const DATA_DIR = path.join(__dirname, '..', '..', 'public', 'data');
const read = (f: string) => JSON.parse(fs.readFileSync(path.join(DATA_DIR, f), 'utf8'));
const PROJECTIONS = read('projections_season_players.json') as Array<Record<string, unknown>>;
const LEADERS = read('player_leaders.json');
const BLOCK = LEADERS.standard_scores;
const BLOCKING = new Set(['serious', 'critical']);

/**
 * Focus a tooltip button until its tooltip shows. /players is a large prerendered page,
 * so a focus that lands before hydration has no handler yet; retry until it does.
 */
async function openTooltip(page: Page, button: ReturnType<Page['getByTestId']>, tip: ReturnType<Page['getByTestId']>) {
  await expect(async () => {
    await button.evaluate((el) => (el as HTMLElement).blur());
    await button.focus();
    await expect(tip).toBeVisible({ timeout: 1_000 });
  }).toPass({ timeout: 60_000 });
}

async function blockingAxe(page: Page) {
  const results = await new AxeBuilder({ page })
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
    .analyze();
  return results.violations
    .filter((v) => BLOCKING.has(v.impact ?? ''))
    .map((v) => ({
      id: v.id,
      impact: v.impact,
      nodes: v.nodes.map((n) => `${n.target.join(' ')} :: ${n.failureSummary?.split('\n')[1] ?? ''}`),
    }));
}

test.describe('Players hub standard scores', () => {
  test.beforeEach(async ({ page }) => {
    test.setTimeout(120_000);
    // No launch date any more; the clock is pinned as before.
    await page.clock.setFixedTime(new Date('2026-12-17T12:00:00-05:00'));
    await page.addInitScript(() => window.localStorage.setItem('fo:score-view', 'percentile'));
    await page.goto(`${BASE}/players/`, { waitUntil: 'networkidle' });
  });

  test('the table shows a PRA percentile and a named outlier marker; the old pill and z-score are gone', async ({ page }) => {
    const header = page.getByTestId('players-pra-percentile-header');
    await expect(header).toContainText('PRA/G');
    await expect(header).toContainText('Projected percentile among players at the same position');

    const wilson = PROJECTIONS.find((p) => p.player_name === "A'ja Wilson")!;
    const search = page.getByPlaceholder(/search player/i);
    // Retry the search until hydration has wired the input.
    await expect(async () => {
      await search.fill('');
      await search.fill("A'ja Wilson");
      await expect(page.getByTestId('players-pra-cell')).toHaveCount(1, { timeout: 1_000 });
    }).toPass({ timeout: 60_000 });
    const cell = page.getByTestId('players-pra').first();
    await expect(cell).toHaveAttribute('data-state', 'ranked');
    await expect(cell.getByTestId('players-pra-ordinal')).toHaveText(/^\d+(st|nd|rd|th) percentile$/);
    await expect(cell).toContainText((wilson.proj_pra as number).toFixed(1));
    await expect(cell.getByRole('img', { name: /^Outlier: \d\.\d standard deviations above other centers$/ })).toBeVisible();

    // Raw values keep their place and formatting.
    const row = page.getByTestId('players-pra-cell').locator('xpath=..');
    // WNBA columns: Rank, Player, Team, Pos, Games, MPG, PTS/G, REB/G, AST/G, PRA, Uncertainty.
    await expect(row.locator('td').nth(6)).toHaveText((wilson.proj_pts as number).toFixed(1));
    await expect(row.locator('td').nth(7)).toHaveText((wilson.proj_reb as number).toFixed(1));
    await expect(row.locator('td').nth(8)).toHaveText((wilson.proj_ast as number).toFixed(1));

    const table = page.locator('table').filter({ has: page.locator('thead th', { hasText: 'MPG' }) });
    await expect(table).not.toContainText('OUTLIER');
    await expect(table).not.toContainText('PRA z-score');
    await expect(table).not.toContainText('|z| > 2.0');
  });

  test('the projected tooltip opens on focus and says the value is a projection', async ({ page }) => {
    // Table cells far from the viewport are static stand-ins until their row scrolls near.
    await page.getByTestId('players-pra-cell').first().scrollIntoViewIfNeeded();
    const button = page.getByTestId('players-pra-button').first();
    const tip = page.getByTestId('players-pra-tooltip').first();
    await openTooltip(page, button, tip);
    await expect(button).toHaveAttribute('aria-expanded', 'true');
    await expect(tip).toContainText('(projected)');
    await expect(tip).toContainText(/Projected: higher than \d+% of (guards|forwards|centers) \(\d+ qualified, 2026\)\./);
    await expect(tip).toContainText('square-root scale');
    await expect(tip).toContainText('League: ');
    await page.keyboard.press('Escape');
    await expect(tip).toBeHidden();
  });

  test('leader cards: ranked percentile, early read with reason, hidden with value only', async ({ page }) => {
    const pts = page.getByTestId('leader-card-pts');
    await expect(pts).toHaveAttribute('data-score-status', BLOCK.stats.pts.status);
    const ptsRow = pts.getByTestId('leader-row').first();
    const top = LEADERS.cards.find((c: { key: string }) => c.key === 'pts').leaders.all[0];
    await expect(ptsRow).toContainText(top.value.toFixed(1));
    await expect(ptsRow.getByTestId('leader-percentile')).toHaveText(/^\d+(st|nd|rd|th) percentile$/);

    const early = LEADERS.cards.filter((c: { key: string }) => BLOCK.stats[c.key]?.status === 'early_read');
    expect(early.length).toBeGreaterThan(0);
    const earlyCard = page.getByTestId(`leader-card-${early[0].key}`);
    // Leader tooltips mount once their card nears the viewport (static stand-in before).
    await earlyCard.scrollIntoViewIfNeeded();
    await expect(earlyCard.getByTestId('leader-percentile')).toHaveCount(0);
    const earlyButton = earlyCard.getByTestId('leader-score-button').first();
    await expect(earlyButton).toContainText('early read');
    const earlyTip = earlyCard.getByTestId('leader-score-tooltip').first();
    await openTooltip(page, earlyButton, earlyTip);
    await expect(earlyTip).toContainText('Early read. Not ranked yet:');

    const hidden = LEADERS.cards.filter((c: { key: string }) => BLOCK.stats[c.key]?.status === 'hidden');
    for (const c of hidden) {
      const el = page.getByTestId(`leader-card-${c.key}`);
      await expect(el.getByTestId('leader-score-button')).toHaveCount(0);
      await expect(el.getByTestId('leader-row').first()).not.toBeEmpty();
    }
  });

  test('axe passes with a percentile tooltip open', async ({ page }) => {
    test.setTimeout(180_000);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    await page.getByTestId('players-pra-cell').first().scrollIntoViewIfNeeded();
    await openTooltip(page, page.getByTestId('players-pra-button').first(), page.getByTestId('players-pra-tooltip').first());
    const blocking = await blockingAxe(page);
    expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
  });

  test('axe passes with an early-read leader tooltip open', async ({ page }) => {
    test.setTimeout(180_000);
    await page.emulateMedia({ reducedMotion: 'reduce' });
    const early = LEADERS.cards.find((c: { key: string }) => BLOCK.stats[c.key]?.status === 'early_read');
    const earlyCard = page.getByTestId(`leader-card-${early.key}`);
    await earlyCard.scrollIntoViewIfNeeded();
    await openTooltip(page, earlyCard.getByTestId('leader-score-button').first(), earlyCard.getByTestId('leader-score-tooltip').first());
    const blocking = await blockingAxe(page);
    expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
  });

  test('the player panel lists projected percentiles with the shared cell', async ({ page }) => {
    test.setTimeout(DEEP_LINK_TEST_TIMEOUT_MS);
    const wilson = PROJECTIONS.find((p) => p.player_name === "A'ja Wilson")!;
    await gotoPlayerDeepLink(page, `${BASE}/players/?player=${wilson.player_id}`);
    const table = page.getByTestId('player-projection-percentiles');
    await expect(table).toBeVisible();
    for (const key of ['proj_pts', 'proj_reb', 'proj_ast', 'proj_pra']) {
      await expect(table.getByTestId(`player-panel-${key}`)).toHaveAttribute('data-state', 'ranked');
    }
    await expect(table.getByTestId('player-panel-proj_pra').getByRole('img', { name: /^Outlier: .* other centers$/ })).toBeVisible();
    await expect(page.getByTestId('player-section-rating')).not.toContainText('OUTLIER');
  });
});

test('the methodology page lists every stat with status, z type and minimum', async ({ page }) => {
  await page.goto(`${BASE}/methodology/`, { waitUntil: 'load' });
  const table = page.getByTestId('standard-scores-table');
  await expect(table).toBeVisible();
  const projBlock = read('projections_season_players.standard_scores.json').standard_scores;
  const clutch = read('clutch_leverage_metrics.standard_scores.json').standard_scores;
  const defense = read('defensive_metrics.standard_scores.json').standard_scores;
  const keys = [...Object.keys(BLOCK.stats), ...Object.keys(projBlock.stats), ...Object.keys(clutch.stats), ...Object.keys(defense.stats)];
  await expect(table.locator('tbody tr')).toHaveCount(keys.length);
  await expect(table.getByTestId('standard-score-row-pts')).toContainText(`${BLOCK.stats.pts.sample_minimum} games played`);
  await expect(table.getByTestId('standard-score-row-proj_pra')).toContainText('No sample gate (projection)');
  // Statuses come from the published blocks, so a new study result does not break this check.
  const studied = { ...clutch.stats, ...defense.stats } as Record<string, { status: StandardScoreStatus }>;
  // A stat the owner hid says so; "None reached" would contradict the study's own figures.
  const { decisions } = read('../../../docs/research/clutch_defense_reliability_owner_decisions.json') as {
    decisions: StandardScoreOwnerDecision[];
  };
  const hiddenByDecision = new Set(decisions.filter((d) => d.status === 'hidden').map((d) => d.key));
  for (const [key, meta] of Object.entries(studied)) {
    const row = table.getByTestId(`standard-score-row-${key}`);
    if (hiddenByDecision.has(key)) {
      await expect(row).toContainText(HIDDEN_BY_DECISION_TEXT);
      await expect(row).not.toContainText('None reached');
    } else {
      await expect(row).toContainText(STANDARD_SCORE_STATUS_TEXT[meta.status]);
    }
  }
});
