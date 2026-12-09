import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import fs from 'fs';
import path from 'path';

/**
 * front-office#286 (E2-5): one static page per team at /teams/<TEAM>/, built from
 * payloads the site already publishes. Team list comes from the same payload the
 * page's generateStaticParams reads.
 */
const BASE = `${process.env.PAGES_BASE_PATH ?? ''}/wnba`;
const TEAMS: string[] = (
  JSON.parse(
    fs.readFileSync(path.join(__dirname, '..', '..', 'public', 'data', 'projections_season_teams.json'), 'utf-8'),
  ) as { team: string }[]
).map((t) => t.team);

test('the team list is not empty', () => {
  expect(TEAMS.length).toBeGreaterThan(0);
});

for (const team of TEAMS) {
  test(`/teams/${team}/ returns 200 and renders the team page`, async ({ page }) => {
    const res = await page.goto(`${BASE}/teams/${team}/`, { waitUntil: 'load' });
    expect(res?.status()).toBe(200);
    await expect(page.getByTestId('team-page')).toBeVisible();
    await expect(page.getByTestId('team-page')).toHaveAttribute('data-team', team);
  });
}

test('a team page renders every section its data supports', async ({ page }) => {
  await page.goto(`${BASE}/teams/NY/`, { waitUntil: 'load' });
  for (const id of ['standing', 'schedule', 'roster', 'cap', 'coach']) {
    await expect(page.getByTestId(`team-section-${id}`)).toBeVisible();
  }
  // WNBA has no rotations route, so no rotations section.
  await expect(page.getByTestId('team-section-rotations')).toHaveCount(0);
  const gameLink = page.getByTestId('team-schedule-game-link').first();
  await expect(gameLink).toHaveAttribute('href', /\/matchups\/?\?game=\d+/);
  await expect(page.locator('[data-testid="team-roster-player"] [data-player-id]').first()).toBeVisible();
});

test('team names on the standings table link to their team pages', async ({ page }) => {
  await page.goto(`${BASE}/?tab=table`, { waitUntil: 'load' });
  const link = page.locator('a[data-team-link="NY"]').first();
  await expect(link).toHaveAttribute('href', /\/teams\/NY\/?$/);
  await link.click();
  await expect(page).toHaveURL(/\/teams\/NY\/?$/);
  await expect(page.getByTestId('team-page')).toBeVisible();
});

test('a team page has no serious or critical axe violations', async ({ page }) => {
  test.setTimeout(180_000);
  await page.goto(`${BASE}/teams/NY/`, { waitUntil: 'load' });
  const results = await new AxeBuilder({ page })
    .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
    .analyze();
  const blocking = results.violations.filter((v) => v.impact === 'serious' || v.impact === 'critical');
  const report = blocking.map(
    (v) => `${v.id} (${v.impact}): ${v.nodes.length} node(s) e.g. ${v.nodes[0]?.target.join(' ')}`,
  );
  expect(report, report.join('\n')).toEqual([]);
});
