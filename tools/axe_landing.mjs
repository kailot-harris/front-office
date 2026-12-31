#!/usr/bin/env node
// Accessibility check for the landing page (front-office#206) and the guide pages /guide/ and
// /how-it-works/ (front-office#218): axe in light and dark mode,
// with each of the seven Front Office themes (assets/fo-themes.css, set through the switcher's
// localStorage key), failing on serious or critical violations. Serves the page with tools/serve_landing_preview.mjs,
// using tools/fixtures/landing/<sport> as digest data unless LANDING_DATA_<SPORT> is set.
// Needs playwright and @axe-core/playwright (CI installs them with --no-save).
import { spawn } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';
import { AxeBuilder } from '@axe-core/playwright';

const here = dirname(fileURLToPath(import.meta.url));
const PORT = process.env.AXE_PORT || '4191';
const env = { ...process.env, PORT };
for (const s of ['nfl', 'nba', 'wnba', 'mlb']) {
  env['LANDING_DATA_' + s.toUpperCase()] ??= join(here, 'fixtures', 'landing', s);
}
const server = spawn(process.execPath, [join(here, 'serve_landing_preview.mjs')], { env, stdio: 'ignore' });
const url = `http://localhost:${PORT}/front-office/`;
const digestLoaded = () => /loaded/i.test(document.getElementById('dg-status')?.textContent || '');
// The landing page is checked in its welcome state, its board state (followed teams,
// front-office#310) and with the team picker open.
const BOARD = { 'fo-visited': '1', 'fo-teams': '{"v":1,"teams":[{"sport":"nba","team":"LAL"},{"sport":"nfl","team":"HOU"},{"sport":"wnba","team":"LV"},{"sport":"nba","team":"BOS"},{"sport":"mlb","team":"NYY"},{"sport":"nba","team":"DEN"},{"sport":"nfl","team":"KC"}]}' };
// A live card on the page (front-office#351-#353): the recorded NBA scoreboard in
// tools/fixtures/landing/live, polled to halftime so the card shows the live win probability,
// "How this is computed" and the sparkline line; checked at desktop width and at 375 px.
const LIVE = join(here, 'fixtures', 'landing', 'live');
const liveJson = (f) => JSON.parse(readFileSync(join(LIVE, f), 'utf8'));
const STAGES = liveJson('nba_scoreboard_401909452.json').stages;
async function liveSetup(page) {
  await page.clock.install({ time: new Date('2026-12-05T19:45:00-05:00') });
  let n = 0;
  const order = ['pre', 'tipoff', 'q1_timeout', 'halftime'];
  await page.route('https://site.api.espn.com/**', (r) =>
    r.fulfill({ json: STAGES[order[Math.min(n++, order.length - 1)]], headers: { 'access-control-allow-origin': '*' } }));
  await page.route('**/front-office/nba/data/landing_digest.json', (r) => r.fulfill({ json: liveJson('nba_landing_digest.json') }));
  await page.route('**/front-office/nba/data/matchups_slates.json', (r) => r.fulfill({ json: liveJson('nba_matchups_slates.json') }));
  await page.route('**/front-office/nba/data/live_params.json', (r) => r.fulfill({ json: liveJson('nba_live_params.json') }));
}
async function liveAct(page) {
  // Advance the fake clock one card interval at a time until the line is drawn (four polls).
  // A poll schedules the next one only after it renders, so an advance can land before the
  // timer exists; then the next pass advances again.
  const drawn = () => document.querySelector('#dg-today-body .fo-wp-spark')?.getAttribute('data-state') === 'line';
  for (let i = 0; i < 20 && !(await page.evaluate(drawn)); i++) {
    await page.clock.runFor(30_000);
    await page.waitForFunction(drawn, null, { timeout: 1500 }).catch(() => {});
  }
  await page.waitForFunction(drawn);
}
// Rolled over (front-office#417): at 1:00 AM Eastern the NBA slate is all published final, so
// Today keeps an empty NBA heading and the slate is under Yesterday with a Replay row link;
// NFL, WNBA and MLB have games still to come (row links to game details; WNBA rows are not
// links). Checked at desktop width and at 375 px.
const ROLL = join(here, 'fixtures', 'landing', 'rollover');
const rollJson = (f) => JSON.parse(readFileSync(join(ROLL, f), 'utf8'));
async function rolloverSetup(page) {
  await page.clock.install({ time: new Date('2026-12-06T01:00:00-05:00') });
  const nba = liveJson('nba_landing_digest.json');
  Object.assign(nba.today[0], { status: 'final', final: true, home_score: 103, away_score: 117, hit: true });
  await page.route('https://site.api.espn.com/**', (r) => r.abort('failed'));
  await page.route('**/front-office/nba/data/landing_digest.json', (r) => r.fulfill({ json: nba }));
  await page.route('**/front-office/nba/data/flow/_state.json', (r) => r.fulfill({ json: rollJson('nba_flow_state_archived.json') }));
  for (const s of ['nfl', 'wnba', 'mlb']) {
    await page.route(`**/front-office/${s}/data/landing_digest.json`, (r) => r.fulfill({ json: rollJson(`${s}_landing_digest.json`) }));
  }
}
const rolloverReady = () => /loaded/i.test(document.getElementById('dg-status')?.textContent || '') &&
  !!document.querySelector('#dg-yesterday-body a.dg-row-link[data-row-target="replay"]');
// The settings panel (NBA_analytics#644), open with two followed teams listed: its longest state.
const settingsOpen = async (page) => {
  await page.locator('.site-header .fo-set-gear').click();
  await page.locator('dialog.fo-set-panel').getByRole('button', { name: 'Manage' }).click();
  await page.locator('#fo-set-team-list li').nth(1).waitFor();
};
const TWO_TEAMS = { 'fo-teams': '{"v":1,"teams":[{"sport":"nba","team":"LAL"},{"sport":"nfl","team":"HOU"}]}' };
const loaded = () => document.readyState === 'complete';
const PAGES = [
  { path: '', ready: digestLoaded },
  { path: '', name: '(board)', storage: BOARD, ready: digestLoaded },
  { path: '', name: '(team picker)', ready: digestLoaded, act: async (page) => {
    await page.locator('#lp-follow').click();
    await page.locator('#lp-picker fieldset[data-sport="nba"] input[type=checkbox]').first().waitFor();
  } },
  { path: '', name: '(live card)', setup: liveSetup, ready: digestLoaded, act: liveAct },
  { path: '', name: '(live card, 375 px)', viewport: { width: 375, height: 812 }, setup: liveSetup, ready: digestLoaded, act: liveAct },
  { path: '', name: '(rolled over)', setup: rolloverSetup, ready: rolloverReady },
  { path: '', name: '(rolled over, 375 px)', viewport: { width: 375, height: 812 }, setup: rolloverSetup, ready: rolloverReady },
  { path: 'guide/', ready: () => document.readyState === 'complete' },
  { path: 'how-it-works/', ready: () => document.readyState === 'complete' && !!document.querySelector('.katex') },
  { path: '', name: '(settings)', storage: TWO_TEAMS, ready: digestLoaded, act: settingsOpen },
  { path: '', name: '(settings, 390 px)', viewport: { width: 390, height: 844 }, storage: TWO_TEAMS, ready: digestLoaded, act: settingsOpen },
  { path: 'guide/', name: '(settings)', storage: TWO_TEAMS, ready: loaded, act: settingsOpen },
  { path: 'how-it-works/', name: '(settings)', storage: TWO_TEAMS, ready: loaded, act: settingsOpen },
];
// Studio theme ids in switcher order; marquee is the default. AXE_THEMES=a,b narrows a local run.
const THEMES = (process.env.AXE_THEMES || 'marquee,vermilion,terracotta,amberpress,verdant,lantern,current').split(',');
let failed = 0;
try {
  for (let i = 0; i < 50; i++) { try { await fetch(url); break; } catch { await new Promise(r => setTimeout(r, 100)); } }
  const browser = await chromium.launch();
  for (const theme of THEMES) {
  for (const colorScheme of ['light', 'dark']) {
   for (const p of PAGES) {
    const context = await browser.newContext({ colorScheme, ...(p.viewport ? { viewport: p.viewport } : {}) });
    await context.addInitScript(([t, extra]) => {
      try { localStorage.setItem('fo-theme', t); for (const k in extra) localStorage.setItem(k, extra[k]); } catch (e) {}
    }, [theme, p.storage || {}]);
    const page = await context.newPage();
    if (p.setup) await p.setup(page);
    await page.goto(url + p.path);
    await page.waitForFunction(p.ready);
    if (p.act) await p.act(page);
    const { violations } = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21aa', 'wcag22aa']).analyze();
    const bad = violations.filter(v => v.impact === 'serious' || v.impact === 'critical');
    console.log(`/${p.path}${p.name ? ' ' + p.name : ''} ${theme} ${colorScheme}: ${violations.length} violations, ${bad.length} serious or critical`);
    for (const v of bad) {
      console.log(`  ${v.impact} ${v.id}: ${v.help}`);
      for (const n of v.nodes.slice(0, 12)) console.log("    " + n.target.join(" ") + "  " + (n.any[0]?.message || ""));
    }
    failed += bad.length;
    await context.close();
   }
  }
  }
  await browser.close();
} finally { server.kill(); }
process.exit(failed ? 1 : 0);
