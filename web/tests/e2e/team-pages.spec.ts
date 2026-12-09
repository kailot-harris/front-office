/**
 * Team pages (front-office#286, E2-5): every team in team_crosswalk.json has a
 * built page at /teams/<TEAM>/, the sections with data render, schedule rows
 * open the shared game panel through /matchups?game=<id>, team names elsewhere
 * link here, and the page has no serious or critical axe violations.
 */
import fs from 'fs';
import path from 'path';
import { expect, test } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

const crosswalk = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'team_crosswalk.json'), 'utf8'),
) as { teams: { team: string }[] };
const TEAMS = crosswalk.teams.map((t) => t.team.toUpperCase());
const SECTIONS = ['standing', 'schedule', 'roster', 'cap', 'coach', 'rotations'] as const;
// BOS has a row in every payload the page reads (checked in tests/unit/teamPageData.test.ts).
const FULL_TEAM = 'BOS';
const BLOCKING = new Set(['serious', 'critical']);

test.describe('team pages', () => {
  test('every crosswalk team page returns 200 and renders the team page', async ({ page }) => {
    test.setTimeout(240_000);
    expect(TEAMS.length).toBeGreaterThan(0);
    for (const team of TEAMS) {
      const res = await page.goto(`/teams/${team}`, { waitUntil: 'domcontentloaded' });
      expect(res?.status(), `/teams/${team}`).toBe(200);
      await expect(page.getByTestId('team-page'), team).toHaveAttribute('data-team', team);
    }
  });

  test(`${FULL_TEAM} renders every section`, async ({ page }) => {
    await page.goto(`/teams/${FULL_TEAM}`);
    for (const id of SECTIONS) {
      await expect(page.getByTestId(`team-section-${id}`), id).toBeVisible();
    }
    await expect(page.locator('h1')).toContainText('Boston Celtics');
    await expect(page.getByTestId('team-roster-player').first().locator('[data-player-id]')).toHaveCount(1);
    await expect(page.getByTestId('team-rotations-link')).toHaveAttribute('href', /\/rotations\/bos\/?$/);
  });

  test('a schedule game link goes to /matchups?game=', async ({ page }) => {
    await page.goto(`/teams/${FULL_TEAM}`);
    const row = page.getByTestId('team-schedule-game').first();
    const gameId = (await row.getAttribute('data-game-id')) ?? '';
    expect(gameId).not.toBe('');
    const link = row.getByTestId('team-schedule-game-link');
    const href = (await link.getAttribute('href')) ?? '';
    expect(href.replace('/matchups/?', '/matchups?').endsWith(`/matchups?game=${gameId}`), href).toBe(true);
    await link.click();
    await page.waitForURL((url) => /\/matchups\/?$/.test(url.pathname) && url.searchParams.get('game') === gameId);
  });

  test('the standings table links each team to its page', async ({ page }) => {
    await page.goto('/teams');
    await page.waitForURL('**/?tab=table');
    for (const team of TEAMS) {
      await expect(page.locator(`a[data-team-link="${team}"]`).first(), team).toHaveAttribute(
        'href',
        new RegExp(`/teams/${team}/?$`),
      );
    }
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    test(`/teams/${FULL_TEAM} has no serious or critical axe violations (${colorScheme})`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
      await page.goto(`/teams/${FULL_TEAM}`, { waitUntil: 'load' });
      await expect(page.getByTestId('team-page')).toBeVisible();
      const results = await new AxeBuilder({ page })
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'])
        .analyze();
      const blocking = results.violations
        .filter((v) => BLOCKING.has(v.impact ?? ''))
        .map((v) => ({ id: v.id, impact: v.impact, nodes: v.nodes.slice(0, 5).map((n) => n.target.join(' ')) }));
      expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
    });
  }
});
