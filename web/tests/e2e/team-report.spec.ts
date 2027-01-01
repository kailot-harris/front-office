/**
 * Printable team report (NBA_analytics#710): /teams/<TEAM>/report prints on one
 * US Letter page, black on white, with only the report on it.
 */
import fs from 'fs';
import path from 'path';
import { expect, test, type Page } from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

const crosswalk = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'team_crosswalk.json'), 'utf8'),
) as { teams: { team: string }[] };
const TEAMS = crosswalk.teams.map((t) => t.team.toUpperCase());
const BLOCKING = new Set(['serious', 'critical']);

/** Pages in the printed PDF: page objects, not the /Pages tree node. */
async function printedPages(page: Page): Promise<number> {
  const pdf = await page.pdf({ format: 'Letter', preferCSSPageSize: true });
  return (pdf.toString('latin1').match(/\/Type\s*\/Page(?![A-Za-z])/g) ?? []).length;
}

async function openForPrint(page: Page, team: string) {
  await page.emulateMedia({ media: 'print' });
  const res = await page.goto(`/teams/${team}/report`, { waitUntil: 'load' });
  expect(res?.status(), team).toBe(200);
  await expect(page.getByTestId('team-report'), team).toBeVisible();
}

test.describe('team report', () => {
  test('every team report prints one US Letter page', async ({ page }) => {
    test.setTimeout(300_000);
    expect(TEAMS).toHaveLength(30);
    for (const team of TEAMS) {
      await openForPrint(page, team);
      await expect(page.getByTestId('report-figure'), team).toHaveCount(9);
      expect(await printedPages(page), team).toBe(1);
    }
  });

  test('print shows only the report, black on white, with the dark theme on', async ({ page }) => {
    await page.emulateMedia({ media: 'print', colorScheme: 'dark' });
    await page.goto('/teams/BOS/report', { waitUntil: 'load' });
    await expect(page.getByTestId('team-report')).toBeVisible();
    for (const hidden of ['[data-testid="app-header"]', '[data-testid="hub-tabs"]', 'footer.fo-ft', 'aside']) {
      for (const el of await page.locator(hidden).all()) await expect(el, hidden).toBeHidden();
    }
    await expect(page.locator('button[aria-label="Toggle navigation menu"]')).toBeHidden();
    const report = page.getByTestId('team-report');
    await expect(report).toHaveCSS('background-color', 'rgb(255, 255, 255)');
    await expect(report).toHaveCSS('color', 'rgb(0, 0, 0)');
    await expect(page.locator('body')).toHaveCSS('background-color', 'rgb(255, 255, 255)');
  });

  test('the longest team name with three standouts still fits one page', async ({ page }) => {
    await openForPrint(page, 'MIN');
    await expect(page.locator('h1')).toContainText('Minnesota Timberwolves');
    await page.evaluate(() => {
      const method = document.querySelector('[data-testid="report-method"]')!;
      document.querySelector('[data-testid="report-standouts"]')?.remove();
      const strip = document.createElement('section');
      strip.innerHTML =
        '<h2>Stands out</h2><ul>' +
        '<li>Share of opponent shots from the corner three, against the league: +5.1. 30th lowest of 30. 3,000 opponent shots</li>'.repeat(3) +
        '</ul>';
      method.parentElement!.insertBefore(strip, method);
    });
    expect(await printedPages(page)).toBe(1);
  });

  test('the team page links to the report', async ({ page }) => {
    await page.goto('/teams/BOS');
    const link = page.getByTestId('team-report-link');
    await expect(link).toHaveText('Printable report');
    await expect(link).toHaveAttribute('href', /\/teams\/BOS\/report\/?$/);
  });

  for (const colorScheme of ['light', 'dark'] as const) {
    test(`/teams/BOS/report has no serious or critical axe violations (${colorScheme})`, async ({ page }) => {
      test.setTimeout(120_000);
      await page.emulateMedia({ colorScheme, reducedMotion: 'reduce' });
      await page.goto('/teams/BOS/report', { waitUntil: 'load' });
      await expect(page.getByTestId('team-report')).toBeVisible();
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
