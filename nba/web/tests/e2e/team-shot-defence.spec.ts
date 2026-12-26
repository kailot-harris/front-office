/**
 * Team defensive shot chart (front-office#337 DS-1, team level) on the built
 * export: the Defense page's "Team shot defence" tab (court map, contest
 * toggle, plain sentence, team scatter with tiers), the team-page section,
 * labelled early-read / not-enough states, no causal wording, and axe (WCAG
 * 2.2 AA, serious or critical) in light and dark on both pages.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

const dir = path.join(__dirname, '..', '..', 'public', 'data', 'team_shot_defence');
const index = JSON.parse(readFileSync(path.join(dir, 'index.json'), 'utf8')) as {
  teams: { team: string; file: string }[];
  scatter: { team: string; rim: { value: number | null }; three: { value: number | null } }[];
};
const TEAM = index.teams.find((t) => t.team === 'BOS')?.team ?? index.teams[0].team;
const CAUSAL = /\b(caused|causes|forced|forces|because of (the|this) defense)\b/i;
const BLOCKING = new Set(['serious', 'critical']);

async function axeBlocking(page: Page) {
  const results = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
  return results.violations
    .filter((v) => BLOCKING.has(v.impact ?? ''))
    .map((v) => ({ id: v.id, nodes: v.nodes.slice(0, 5).map((n) => n.target.join(' ')) }));
}

test.use({ viewport: { width: 1440, height: 900 } });

test.describe('team shot defence', () => {
  test('the Defense page keeps its defender view and adds the team tab', async ({ page }) => {
    await page.goto('/defense', { waitUntil: 'networkidle' });
    await expect(page.getByTestId('defense-tab-defenders')).toHaveAttribute('aria-selected', 'true');
    await expect(page.locator('[data-player-open]').first()).toBeVisible();
    await page.getByTestId('defense-tab-team-shots').click();
    await expect(page.getByTestId('defense-tab-team-shots')).toHaveAttribute('aria-selected', 'true');
    const panel = page.getByTestId('tsd-panel');
    await expect(panel).toBeVisible();
    await expect(page.getByTestId('tsd-court')).toHaveAttribute('data-kind', 'share');
    await expect(page.getByTestId('tsd-sentence')).toContainText('Against this defense, opponents');
    await expect(panel).toContainText('not accounted for');
    // Rim and paint shares and rim accuracy are held (NBA_analytics#626).
    await expect(page.getByTestId('tsd-hold-note')).toContainText('under review');
    await expect(page.getByTestId('tsd-row-rim')).toContainText('Under review');
    await expect(page.getByTestId('tsd-scatter-held')).toBeVisible();
    await page.getByTestId('tsd-toggle-contest').click();
    await expect(page.getByTestId('tsd-court')).toHaveAttribute('data-kind', 'contest');
    await expect(page.getByTestId('tsd-court')).toContainText('not enough shots');
    await expect(page.getByTestId('tsd-sentence')).toContainText('How well opponents shot at the rim against this defense is under review');
    const shown = index.scatter.filter((r) => r.rim.value !== null && r.three.value !== null).length;
    await expect(page.getByTestId('tsd-scatter-dot')).toHaveCount(shown);
    await expect(page.getByTestId('tsd-idea-rim')).toContainText('Idea 1');
    await expect(page.getByTestId('tsd-idea-mid')).toContainText('Idea 2');
    expect(await panel.innerText()).not.toMatch(CAUSAL);
  });

  test('?view=team-shots&team= opens the tab on that defence', async ({ page }) => {
    await page.goto(`/defense?view=team-shots&team=${TEAM}`, { waitUntil: 'networkidle' });
    await expect(page.getByTestId('tsd-court')).toHaveAttribute('data-team', TEAM);
  });

  test('the team page has the shot defence section', async ({ page }) => {
    await page.goto(`/teams/${TEAM}`, { waitUntil: 'networkidle' });
    const sec = page.getByTestId('team-section-shot-defence');
    await expect(sec).toBeVisible();
    await expect(sec.getByTestId('team-tsd-court')).toHaveAttribute('data-team', TEAM);
    await expect(sec.getByTestId('team-tsd-sentence')).toContainText('Against this defense');
    await expect(sec.getByTestId('team-tsd-tier-note')).toContainText('early read');
    expect(await sec.innerText()).not.toMatch(CAUSAL);
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    test(`axe: Defense team tab (${colorScheme})`, async ({ page }) => {
      test.setTimeout(180_000);
      await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
      await page.goto('/defense?view=team-shots', { waitUntil: 'networkidle' });
      await expect(page.getByTestId('tsd-panel')).toBeVisible();
      const blocking = await axeBlocking(page);
      expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
    });

    test(`axe: team page with the shot defence section (${colorScheme})`, async ({ page }) => {
      test.setTimeout(180_000);
      await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
      await page.goto(`/teams/${TEAM}`, { waitUntil: 'networkidle' });
      await expect(page.getByTestId('team-section-shot-defence')).toBeVisible();
      const blocking = await axeBlocking(page);
      expect(blocking, JSON.stringify(blocking, null, 2)).toEqual([]);
    });
  }
});
