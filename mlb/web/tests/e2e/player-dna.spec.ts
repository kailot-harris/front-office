import { test, expect, type Page } from '@playwright/test';

/**
 * /player-dna embeds only the first screen of profiles and fetches the full
 * player_dna_profiles.json after hydration. Checks that the fetch (under the
 * basePath) completes, that picking a player opens the shared player panel with
 * that player's peer comps, that each player type shows its published dimension
 * count, and that no team is shown as "MLB".
 *
 * The selected-player card that used to sit on this page now lives in the panel
 * (front-office#285), so the per-player checks run inside the panel.
 */
async function openFirst(page: Page) {
  await page.getByTestId('dna-roster-item').first().locator('button[data-player-open]').click();
  const panel = page.getByTestId('detail-panel');
  await expect(panel).toBeVisible();
  await expect(panel.getByTestId('player-section-dna')).toBeVisible();
  return panel;
}

async function closePanel(page: Page) {
  await page.getByTestId('detail-panel-close').click();
  await expect(page.getByTestId('detail-panel')).toHaveCount(0);
}

test('player-dna: full dataset loads, peer comps render, 16 batter / 15 pitcher skill rows, no "MLB" team', async ({ page }) => {
  const fullFetch = page.waitForResponse(
    (res) => /\/mlb\/data\/player_dna_profiles\.json$/.test(new URL(res.url()).pathname) && res.status() === 200,
  );
  const res = await page.goto('/player-dna/');
  expect(res?.status()).toBe(200);
  const full = await fullFetch;
  const body = (await full.json()) as { profiles: unknown[] };

  const status = page.getByTestId('dna-load-status');
  await expect(status).toHaveAttribute('data-state', 'complete');
  // After the fetch every batter is in the roster, not just the embedded first screen.
  const batterCount = (body.profiles as { playerType: string }[]).filter((p) => p.playerType === 'Batter').length;
  await expect(page.getByTestId('dna-roster-item')).toHaveCount(batterCount);

  // Picking the first batter opens the panel with its peer comps and 16 skill rows.
  let panel = await openFirst(page);
  await expect(panel.locator('h2')).not.toBeEmpty();
  await expect(panel.getByTestId('dna-peer-comp')).toHaveCount(5);
  await expect(panel.getByTestId('dna-skill-row')).toHaveCount(16);
  await closePanel(page);

  // Pitchers: 15 skill rows.
  await page.getByTestId('dna-type-pitcher').click();
  panel = await openFirst(page);
  await expect(panel.getByTestId('dna-skill-row')).toHaveCount(15);
  await expect(panel.getByTestId('dna-peer-comp')).toHaveCount(5);
  await closePanel(page);

  // Back to batters: 16 again.
  await page.getByTestId('dna-type-batter').click();
  panel = await openFirst(page);
  await expect(panel.getByTestId('dna-skill-row')).toHaveCount(16);
  await closePanel(page);

  // No team is ever shown as "MLB": team labels, logo fallbacks and logo alt text.
  for (const type of ['dna-type-batter', 'dna-type-pitcher']) {
    await page.getByTestId(type).click();
    panel = await openFirst(page);
    const teams = await panel.getByTestId('dna-team').allInnerTexts();
    expect(teams.length).toBeGreaterThan(0);
    expect(teams.map((t) => t.trim())).not.toContain('MLB');
    const main = page.locator('main');
    await expect(main.getByText('MLB', { exact: true })).toHaveCount(0);
    await expect(main.locator('img[alt^="MLB "]')).toHaveCount(0);
    await closePanel(page);
  }

  // A multi-club player is labelled "2+ teams" with no logo, in the roster and in the panel.
  await page.getByTestId('dna-type-batter').click();
  await page.getByPlaceholder(/Search Batter/).fill('2+ teams');
  const multi = page.getByTestId('dna-roster-item').first();
  await expect(multi.getByRole('img', { name: '2+ teams' })).toBeVisible();
  panel = await openFirst(page);
  await expect(panel.getByTestId('player-section-dna').getByTestId('dna-team').first()).toHaveText('2+ teams');
});
