import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import { routesInScope } from './routes';

/**
 * Every top-level route in app/. Keep in step with the app directory.
 *
 * On a pull request only the core routes plus the ones the PR changed are
 * audited; the nightly schedule audits all of them (front-office#306).
 */
export const ROUTES = [
  '/',
  '/cap-sheet/',
  '/clutch/',
  '/diagnostics/',
  '/gallery/',
  '/matchups/',
  '/offseason/',
  '/player-dna/',
  '/players/',
  '/postseason/',
  '/retrospective/',
  '/playoffs/',
  '/spatial/',
  '/teams/',
  '/variants/',
];

for (const route of routesInScope(ROUTES)) {
  test(`axe: ${route} has no serious or critical violations`, async ({ page }) => {
    const res = await page.goto(route, { waitUntil: 'networkidle' });
    expect(res?.status()).toBe(200);
    const results = await new AxeBuilder({ page })
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
      .analyze();
    const blocking = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
    const summary = blocking.map((v) => ({
      id: v.id,
      impact: v.impact,
      nodes: v.nodes.slice(0, 5).map((n) => `${n.target.join(' ')} :: ${n.failureSummary?.split('\n').slice(0, 2).join(' ')}`),
      count: v.nodes.length,
    }));
    expect(summary, JSON.stringify(summary, null, 2)).toEqual([]);
  });
}

/**
 * /players shows a "Loading full ... roster" status until its client has
 * fetched and drawn projections_season_players.json (several MB). The route
 * scan above only sees it when it runs before that finishes, which on a busy
 * CI runner it did: the status text failed colour contrast in light mode
 * (MLB-Analytics#269). This holds the roster response so the status is
 * certainly on screen while axe runs.
 */
test('axe: /players/ while the full roster is still loading', async ({ page }) => {
  let release: () => void = () => {};
  const held = new Promise<void>((resolve) => {
    release = resolve;
  });
  await page.route('**/data/projections_season_players.json', async (route) => {
    await held;
    await route.continue().catch(() => {});
  });
  await page.goto('/players/', { waitUntil: 'load' });
  await page.getByRole('status').filter({ hasText: /Loading full .* roster/ }).waitFor();
  const results = await new AxeBuilder({ page })
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
    .analyze();
  release();
  const blocking = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
  const summary = blocking.map((v) => ({
    id: v.id,
    impact: v.impact,
    nodes: v.nodes.slice(0, 5).map((n) => `${n.target.join(' ')} :: ${n.failureSummary?.split('\n').slice(0, 2).join(' ')}`),
    count: v.nodes.length,
  }));
  expect(summary, JSON.stringify(summary, null, 2)).toEqual([]);
});
