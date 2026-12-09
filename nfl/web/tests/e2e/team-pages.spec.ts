import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test, expect } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

/**
 * Per-team pages at /teams/<TEAM>/ (front-office#286, E2-5). One page per
 * `team` in team_epa_profiles.json, built with generateStaticParams.
 */
const TEAMS: string[] = (
  JSON.parse(readFileSync(join(__dirname, '..', '..', 'public', 'data', 'team_epa_profiles.json'), 'utf-8')) as {
    team: string;
  }[]
).map((t) => t.team);

const SAMPLE = 'KC';

test.describe('team pages', () => {
  test('every team page returns 200 and renders the team page', async ({ page }) => {
    test.setTimeout(120_000);
    expect(TEAMS.length).toBe(32);
    for (const team of TEAMS) {
      const res = await page.goto(`/teams/${team}/`);
      expect(res?.status(), team).toBe(200);
      await expect(page.getByTestId('team-page'), team).toBeVisible();
      await expect(page.getByTestId('team-page')).toHaveAttribute('data-team', team);
    }
  });

  test(`${SAMPLE} renders every section its data supports`, async ({ page }) => {
    await page.goto(`/teams/${SAMPLE}/`);
    for (const id of ['standing', 'schedule', 'roster', 'cap', 'coach']) {
      await expect(page.getByTestId(`team-section-${id}`)).toBeVisible();
    }
    await expect(page.getByTestId('team-section-rotations')).toHaveCount(0);
    const gameLink = page.getByTestId('team-schedule-game-link').first();
    await expect(gameLink).toHaveAttribute('href', /\/matchups\/?\?game=2026_\d\d_[A-Z]+_[A-Z]+$/);
    await expect(page.locator('[data-testid="team-roster-player"] [data-player-id]').first()).toBeVisible();
  });

  test('/teams links every team to its page', async ({ page }) => {
    await page.goto('/teams/');
    for (const team of TEAMS) {
      await expect(page.locator(`a[data-team-link="${team}"]`).first(), team).toHaveAttribute(
        'href',
        new RegExp(`/teams/${team}/?$`),
      );
    }
  });

  test('a team link on /teams opens that team page', async ({ page }) => {
    await page.goto('/teams/');
    await page.locator(`table a[data-team-link="${SAMPLE}"]`).first().click();
    await expect(page).toHaveURL(new RegExp(`/teams/${SAMPLE}/?$`));
    await expect(page.getByTestId('team-page')).toHaveAttribute('data-team', SAMPLE);
  });

  test(`axe: /teams/${SAMPLE}/ has no serious or critical violations`, async ({ page }) => {
    const res = await page.goto(`/teams/${SAMPLE}/`, { waitUntil: 'networkidle' });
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
});
