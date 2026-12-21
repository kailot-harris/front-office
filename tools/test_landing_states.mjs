#!/usr/bin/env node
// Browser test for the landing page's adaptive top (front-office#307: #309 welcome, #310 board,
// #311 card trophies). Serves the page with tools/serve_landing_preview.mjs on the
// tools/fixtures/landing data, pins the clock to the fixture slate, keeps ESPN offline, and checks:
//   - first visit: the welcome with a live example; fo-visited is stored;
//   - repeat visit: the shortened welcome (no large example);
//   - JavaScript off: the sentence, the three links and the static example;
//   - one followed team: the board replaces the welcome; another tab's follow/unfollow
//     adds/removes cards; clearing storage brings the welcome back;
//   - the team picker follows a team, and the board updates;
//   - a failed digest for one sport leaves the other sports' cards intact;
//   - reduced motion: hovering a card never requests its trophy loop.
// Needs playwright (CI installs it with --no-save, as for tools/axe_landing.mjs).
// Usage: node --test tools/test_landing_states.mjs
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { join, dirname } from 'node:path';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const here = dirname(fileURLToPath(import.meta.url));
const { chromium } = process.env.PLAYWRIGHT_FROM
  ? createRequire(join(process.env.PLAYWRIGHT_FROM, 'noop.js'))('playwright')
  : await import('playwright');

const PORT = process.env.STATES_TEST_PORT || '4197';
const URL_ = `http://localhost:${PORT}/front-office/`;
const fixture = (n) => readFileSync(join(here, 'fixtures', 'landing', 'states', n + '.json'), 'utf8').trim();
const SLATE = JSON.parse(readFileSync(join(here, 'fixtures', 'landing', 'nba', 'landing_digest.json'), 'utf8')).slate_date;

let server;
let browser;
before(async () => {
  const env = { ...process.env, PORT };
  for (const s of ['nfl', 'nba', 'wnba', 'mlb']) env['LANDING_DATA_' + s.toUpperCase()] = join(here, 'fixtures', 'landing', s);
  server = spawn(process.execPath, [join(here, 'serve_landing_preview.mjs')], { env, stdio: 'ignore' });
  for (let i = 0; i < 50; i++) { try { await fetch(URL_); break; } catch { await new Promise((r) => setTimeout(r, 100)); } }
  browser = await chromium.launch();
});
after(async () => {
  await browser?.close();
  server?.kill();
});

async function open({ storage = {}, js = true, reducedMotion = 'no-preference', failSport = null, time = null, nbaDigest = null } = {}) {
  const context = await browser.newContext({ javaScriptEnabled: js, reducedMotion });
  await context.addInitScript((o) => {
    if (sessionStorage.getItem('seeded')) return;   // seed once, so reloads keep later changes
    sessionStorage.setItem('seeded', '1');
    for (const k in o) localStorage.setItem(k, o[k]);
  }, storage);
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  await page.clock.setFixedTime(time || new Date(`${SLATE}T19:00:00-05:00`));
  if (nbaDigest) await page.route('**/nba/data/landing_digest.json', (r) => r.fulfill({ json: nbaDigest }));
  await page.route('https://site.api.espn.com/**', (r) => r.abort('failed'));
  if (failSport) await page.route(`**/${failSport}/data/landing_digest.json`, (r) => r.fulfill({ status: 500, body: 'x' }));
  await page.goto(URL_);
  if (js) await page.waitForFunction(() => /loaded/i.test(document.getElementById('dg-status')?.textContent || ''));
  return { context, page, errors };
}

test('first visit: welcome with a live, labelled example; fo-visited is stored', async () => {
  const { context, page, errors } = await open();
  try {
    await page.locator('#lp-example[data-example="live"]').waitFor();
    const text = await page.locator('#lp-example').innerText();
    assert.match(text, /Today’s example · NBA/i);
    assert.match(text, /Win chance for the Charlotte Hornets/);
    assert.match(text, /Win chance for the Atlanta Hawks/);
    assert.match(text, /The model’s NBA record this season/);
    assert.match(await page.locator('#lp-example a.lp-ex-link').getAttribute('href'), /nba\/matchups\/\?game=401909305&section=why$/);
    assert.ok(await page.locator('#lp-follow').isVisible());
    assert.ok(!(await page.locator('#lp-board').isVisible()));
    assert.equal(await page.evaluate(() => localStorage.getItem('fo-visited')), '1');
    assert.deepEqual(errors, []);
  } finally { await context.close(); }
});

test('repeat visit, no teams: shortened welcome without the large example', async () => {
  const { context, page } = await open({ storage: { 'fo-visited': '1' } });
  try {
    assert.ok(await page.locator('.lp-lede').isVisible());
    assert.equal(await page.locator('.lp-questions a').count(), 3);
    assert.ok(await page.locator('.lp-questions').isVisible());
    assert.ok(!(await page.locator('#lp-example').isVisible()));
  } finally { await context.close(); }
});

test('JavaScript off: sentence, three links and the static example render from the HTML', async () => {
  const { context, page } = await open({ js: false });
  try {
    assert.ok(await page.locator('.lp-lede').isVisible());
    assert.equal(await page.locator('.lp-questions a:visible').count(), 3);
    const ex = page.locator('#lp-example[data-example="static"]');
    assert.ok(await ex.isVisible());
    assert.match(await ex.innerText(), /Example · NBA, Nov 19, 2026/i);
    assert.ok(!(await page.locator('#lp-board').isVisible()));
    assert.ok(!(await page.locator('#lp-follow').isVisible()));
  } finally { await context.close(); }
});

test('one followed team: the board replaces the welcome; other tabs add and remove cards; clearing storage restores the welcome', async () => {
  const { context, page, errors } = await open({ storage: { 'fo-visited': '1', 'fo-teams': fixture('board_one_team') } });
  try {
    const board = page.locator('#lp-board');
    assert.ok(await board.isVisible());
    assert.ok(!(await page.locator('.lp-questions').isVisible()));
    const card = page.locator('#lp-board-cards .lp-bc');
    await page.locator('#lp-board-cards .lp-bc[data-state="games"]').waitFor();
    assert.equal(await card.count(), 1);
    assert.match(await card.innerText(), /Los Angeles Lakers/);
    assert.match(await card.innerText(), /Win chance for LAL: 78%/);
    // Another tab (or a sport app) follows a team: the storage event reaches this page.
    const fromOtherTab = (value) => page.evaluate((v) => {
      if (v === null) localStorage.removeItem('fo-teams'); else localStorage.setItem('fo-teams', v);
      window.dispatchEvent(new StorageEvent('storage', { key: 'fo-teams', newValue: v }));
    }, value);
    await fromOtherTab(fixture('board_offseason_team').replace('[', '[{"sport":"nba","team":"LAL"},'));
    await page.locator('#lp-board-cards .lp-bc[data-team="LV"][data-state="offseason"]').waitFor();
    assert.match(await page.locator('.lp-bc[data-team="LV"]').innerText(), /Off-season\. Next: 2027 WNBA Draft/);
    await fromOtherTab('{"v":1,"teams":[]}');
    await board.waitFor({ state: 'hidden' });
    assert.ok(await page.locator('.lp-questions').isVisible());
    // Clearing storage and reloading: welcome again, full size.
    await page.evaluate(() => localStorage.clear());
    await page.reload();
    await page.waitForFunction(() => /loaded/i.test(document.getElementById('dg-status')?.textContent || ''));
    assert.ok(await page.locator('#lp-example').isVisible());
    assert.ok(!(await board.isVisible()));
    assert.deepEqual(errors, []);
  } finally { await context.close(); }
});

test('eight followed teams: six cards and two compact rows', async () => {
  const { context, page } = await open({ storage: { 'fo-teams': fixture('board_eight_teams') } });
  try {
    await page.locator('#lp-board-cards .lp-bc:not([data-state="loading"])').first().waitFor();
    assert.equal(await page.locator('#lp-board-cards .lp-bc').count(), 6);
    assert.equal(await page.locator('#lp-board-rows .lp-br').count(), 2);
    assert.ok(await page.locator('#lp-board-rows').isVisible());
  } finally { await context.close(); }
});

test('team picker: follow a team, reorder, remove; the board follows along', async () => {
  const { context, page } = await open();
  try {
    await page.locator('#lp-follow').click();
    const dialog = page.locator('#lp-picker');
    await dialog.waitFor();
    await page.locator('#lp-picker fieldset[data-sport="nba"] input[data-team="BOS"]').check();
    await page.locator('#lp-picker fieldset[data-sport="nfl"] input[data-team="KC"]').check();
    assert.equal(await page.evaluate(() => localStorage.getItem('fo-teams')),
      '{"v":1,"teams":[{"sport":"nba","team":"BOS"},{"sport":"nfl","team":"KC"}]}');
    await page.getByRole('button', { name: 'Move Kansas City Chiefs (NFL) up' }).click();
    assert.match(await page.evaluate(() => localStorage.getItem('fo-teams')), /^\{"v":1,"teams":\[\{"sport":"nfl","team":"KC"\}/);
    await page.getByRole('button', { name: 'Stop following Boston Celtics (NBA)' }).click();
    await page.keyboard.press('Escape');
    await dialog.waitFor({ state: 'hidden' });
    assert.equal(await page.locator('#lp-board-cards .lp-bc').count(), 1);
    assert.equal(await page.locator('#lp-board-cards .lp-bc').getAttribute('data-team'), 'KC');
  } finally { await context.close(); }
});

test('a failed digest for one sport does not break the other cards', async () => {
  const { context, page } = await open({ storage: { 'fo-teams': fixture('board_eight_teams') }, failSport: 'nba' });
  try {
    await page.locator('#lp-board-cards .lp-bc[data-team="HOU"][data-state="games"]').waitFor();
    assert.equal(await page.locator('#lp-board-cards .lp-bc[data-sport="nba"][data-state="failed"]').count(), 3);
    assert.match(await page.locator('.lp-bc[data-team="HOU"]').innerText(), /IND 3, HOU 26/);
    // The welcome's example falls back too (NBA failed, so yesterday's NFL game).
    assert.equal(await page.locator('#lp-example').getAttribute('data-sport'), 'nfl');
  } finally { await context.close(); }
});

test('reduced motion: hovering a card shows the still and never requests the loop', async () => {
  const { context, page } = await open({ reducedMotion: 'reduce' });
  try {
    const clips = [];
    page.on('request', (r) => { if (r.url().endsWith('.mp4')) clips.push(r.url()); });
    await page.locator('.card[data-sport="nba"]').hover();
    await page.waitForTimeout(300);
    assert.equal(await page.locator('.card[data-sport="nba"] .card-trophy video').getAttribute('src'), null);
    assert.deepEqual(clips, []);
    await page.locator('.card[data-sport="nba"] .card-trophy img').scrollIntoViewIfNeeded();
    assert.ok(await page.locator('.card[data-sport="nba"] .card-trophy img').evaluate((i) => i.complete && i.naturalWidth > 0));
  } finally { await context.close(); }
});

test('the digest names its sources beside the freshness chips (front-office#267, D4)', async () => {
  const { context, page, errors } = await open();
  try {
    const line = page.getByTestId('dg-sources');
    assert.ok(await line.isVisible());
    assert.match(await line.innerText(), /^Source: nflverse \(NFL\), ESPN via hoopR \(NBA\) and wehoop \(WNBA\), both SportsDataverse, CC BY 4\.0; MLB Stats API and FanGraphs \(MLB\)\. Live scores: ESPN\.$/);
    assert.deepEqual(errors, []);
  } finally { await context.close(); }
});

test('rolled-over NBA slate (front-office#417): the board and the welcome still render from FODigest', async () => {
  const nba = JSON.parse(readFileSync(join(here, 'fixtures', 'landing', 'nba', 'landing_digest.json'), 'utf8'));
  nba.today.forEach((g, i) => Object.assign(g, { status: 'final', final: true, home_score: 100 + i, away_score: 90, hit: true }));
  const next = new Date(new Date(`${SLATE}T12:00:00Z`).getTime() + 86400000).toISOString().slice(0, 10);
  const time = new Date(`${next}T01:00:00-05:00`);
  const board = await open({ storage: { 'fo-visited': '1', 'fo-teams': fixture('board_one_team') }, time, nbaDigest: nba });
  try {
    // The Today list keeps an empty NBA heading; the slate is under Yesterday.
    assert.equal(await board.page.locator('#dg-today-body .dg-group[data-sport="nba"]').getAttribute('data-rolled-over'), 'true');
    assert.equal(await board.page.locator('#dg-yesterday-body .dg-group[data-sport="nba"] li').count(), nba.today.length);
    // The board card still shows the team's slate game (FODigest.todayGamesLive is unchanged).
    await board.page.locator('#lp-board-cards .lp-bc[data-state="games"]').waitFor();
    assert.match(await board.page.locator('#lp-board-cards .lp-bc').innerText(), /SAC 90, LAL 108/);
    assert.deepEqual(board.errors, []);
  } finally { await board.context.close(); }
  const welcome = await open({ time, nbaDigest: nba });
  try {
    await welcome.page.locator('#lp-example[data-example="live"]').waitFor();
    assert.deepEqual(welcome.errors, []);
  } finally { await welcome.context.close(); }
});
