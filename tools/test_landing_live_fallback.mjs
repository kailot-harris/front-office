#!/usr/bin/env node
// Browser test for the landing page's live scores when ESPN fails (front-office#268), and for
// the live cards (front-office#351-#353) on a recorded scoreboard (see the end of this file).
// Serves the page with tools/serve_landing_preview.mjs on the tools/fixtures/landing data,
// pins the clock to the fixture slate (so the NBA Today list polls ESPN) and checks:
//   1. ESPN aborted: one request per date and no immediate retry (front-office#350), then the muted fallback line, the published
//      rows still listed, and no console errors or warnings from the page.
//   2. ESPN answering: each scoreboard date is requested once.
// Chrome prints its own "Failed to load resource" line for each failed request; page code
// cannot suppress it, so those lines (only for the ESPN URL) are counted, not failed on.
// Needs playwright (CI installs it with --no-save, as for tools/axe_landing.mjs).
// Usage: node --test tools/test_landing_live_fallback.mjs
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { join, dirname } from 'node:path';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const here = dirname(fileURLToPath(import.meta.url));
// PLAYWRIGHT_FROM=<dir with node_modules/playwright> lets a local run borrow an existing install.
const { chromium } = process.env.PLAYWRIGHT_FROM
  ? createRequire(join(process.env.PLAYWRIGHT_FROM, 'noop.js'))('playwright')
  : await import('playwright');

const PORT = process.env.LIVE_TEST_PORT || '4193';
const URL_ = `http://localhost:${PORT}/front-office/`;
const ESPN_NBA = 'https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard';
const FALLBACK = 'Live scores unavailable; showing last published results';
const digest = JSON.parse(readFileSync(join(here, 'fixtures', 'landing', 'nba', 'landing_digest.json'), 'utf8'));
const ymds = [...new Set(digest.today.map((g) => g.game_date.replace(/-/g, '')))];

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

async function openLanding(handler) {
  const context = await browser.newContext();
  const page = await context.newPage();
  // 19:00 ET on the fixture slate date: the digest is not stale and its games are still to come.
  await page.clock.setFixedTime(new Date(`${digest.slate_date}T19:00:00-05:00`));
  const requests = [];
  await page.route(`${ESPN_NBA}**`, (r) => { requests.push(r.request().url()); return handler(r); });
  const messages = [];
  const browserNetworkLines = [];
  page.on('console', (msg) => {
    if (msg.type() !== 'error' && msg.type() !== 'warning') return;
    const from = msg.location().url || '';
    if (/^Failed to load resource: net::/.test(msg.text()) && from.startsWith(ESPN_NBA)) { browserNetworkLines.push(from); return; }
    // The preview serves only the digest fixtures; missing same-origin media and data files 404
    // here and are not what this test is about.
    if (/^Failed to load resource: the server responded with a status of 404/.test(msg.text()) && from.startsWith(URL_)) return;
    messages.push(`${msg.type()}: ${msg.text()} (${from})`);
  });
  page.on('pageerror', (e) => messages.push(`pageerror: ${e.message}`));
  await page.goto(URL_);
  await page.waitForFunction(() => /loaded/i.test(document.getElementById('dg-status')?.textContent || ''));
  return { context, page, requests, messages, browserNetworkLines };
}

test('landing: a failed ESPN fetch is not retried at once (backoff, front-office#350) and shows the fallback line with no console errors', async () => {
  const { context, page, requests, messages, browserNetworkLines } = await openLanding((r) => r.abort('failed'));
  try {
    const note = page.locator('#dg-today-body .dg-live-unavailable');
    await note.waitFor({ state: 'visible', timeout: 10000 });
    assert.equal(await note.textContent(), FALLBACK);
    // The published rows stay listed.
    assert.ok((await page.locator('#dg-today-body .dg-list li').count()) >= digest.today.length);
    // One request per date; the next try waits for the 30 s backoff (front-office#350).
    assert.equal(requests.length, ymds.length, requests.join('\n'));
    assert.deepEqual(messages, []);
    assert.ok(browserNetworkLines.length <= requests.length);
  } finally {
    await context.close();
  }
});

test('landing: each scoreboard date is fetched once per page load', async () => {
  const { context, page, requests, messages } = await openLanding((r) =>
    r.fulfill({ json: { events: [] }, headers: { 'access-control-allow-origin': '*' } }));
  try {
    await page.waitForTimeout(2500);
    assert.deepEqual(requests.map((u) => new URL(u).searchParams.get('dates')).sort(), [...ymds].sort());
    assert.equal(await page.locator('.dg-live-unavailable').count(), 0);
    assert.deepEqual(messages, []);
  } finally {
    await context.close();
  }
});

// ---- live cards (front-office#351-#353) ----
// A recorded NBA scoreboard (tools/fixtures/landing/live/nba_scoreboard_401909452.json, trimmed
// ESPN recordings) is served one stage per request: pre, tipoff, Q1 timeout, halftime, then the
// final. The page's clock is a fake one, advanced 30 s (the card poll rate) at a time.
const nbaLiveWp = await import('../shared-ui/live/wp/nbaLiveWp.js');
const LIVE = join(here, 'fixtures', 'landing', 'live');
const liveJson = (f) => JSON.parse(readFileSync(join(LIVE, f), 'utf8'));
const STAGES = liveJson('nba_scoreboard_401909452.json').stages;
const LIVE_DIGEST = liveJson('nba_landing_digest.json');
const HISTORY_KEY = 'fo-wp-history:nba:401909452';

async function openLive(stageFor, digest = LIVE_DIGEST) {
  const context = await browser.newContext();
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  page.on('console', (m) => { if (m.type() === 'error' && !/status of 404/.test(m.text())) errors.push(m.text()); });
  // 19:45 ET on the recorded game's date: the 7:30 PM tip has passed, so the card polls every 30 s.
  await page.clock.install({ time: new Date('2026-12-05T19:45:00-05:00') });
  const espn = [];
  await page.route('https://site.api.espn.com/**', (r) => {
    const u = r.request().url();
    espn.push(u);
    if (!u.startsWith(ESPN_NBA)) return r.abort('failed');
    return r.fulfill({ json: STAGES[stageFor(espn.length)], headers: { 'access-control-allow-origin': '*' } });
  });
  await page.route('**/front-office/nba/data/landing_digest.json', (r) => r.fulfill({ json: digest }));
  await page.route('**/front-office/nba/data/matchups_slates.json', (r) => r.fulfill({ json: liveJson('nba_matchups_slates.json') }));
  await page.route('**/front-office/nba/data/live_params.json', (r) => r.fulfill({ json: liveJson('nba_live_params.json') }));
  return { context, page, errors, espn };
}
const card = (page) => page.locator('#dg-today-body li[data-game-id="401909452"]');
async function phase(page, want) {
  await page.waitForFunction((w) => document.querySelector('#dg-today-body li[data-game-id="401909452"]')?.getAttribute('data-card-phase') === w, want, { timeout: 10000 });
}
// Advances the fake clock one card interval (30 s) and waits for `done`. A poll schedules the
// next one only after it renders, so an advance can land before that timer exists; only then
// (nothing changed within 2 s) is the clock advanced again. Each advance fires at most one poll.
async function advanceUntil(page, done, arg) {
  for (let i = 0; i < 10; i++) {
    await page.clock.runFor(30_000);
    try { await page.waitForFunction(done, arg, { timeout: 2000 }); return; } catch { /* timer not set yet */ }
  }
  await page.waitForFunction(done, arg, { timeout: 5000 });
}
const atPhase = (w) => document.querySelector('#dg-today-body li[data-game-id="401909452"]')?.getAttribute('data-card-phase') === w;
const pointsAtLeast = (n) => { try { return JSON.parse(sessionStorage.getItem('fo-wp-history:nba:401909452')).points.length >= n; } catch (e) { return false; } };
const historyPoints = (page) => page.evaluate((k) => JSON.parse(sessionStorage.getItem(k) || '{"points":[]}').points, HISTORY_KEY);

test('landing live card: scheduled -> live (figure, link, sparkline) -> final, graded, with no reload; history survives navigation', async () => {
  const order = ['pre', 'tipoff', 'q1_timeout', 'halftime', 'halftime', 'final'];
  const { context, page, errors, espn } = await openLive((n) => order[Math.min(n, order.length) - 1]);
  try {
    await page.goto(URL_);
    await page.waitForFunction(() => /loaded/i.test(document.getElementById('dg-status')?.textContent || ''));
    // 1. Scheduled: published data only.
    await phase(page, 'scheduled');
    assert.match(await card(page).innerText(), /BOS at DET/);
    assert.equal(await card(page).locator('.dg-wp').count(), 0);
    for (let i = 0; i < 50 && espn.length < 1; i++) await page.waitForTimeout(100);
    assert.equal(espn.length, 1, 'the first poll on load');

    // 2. Live: ESPN's score and clock, the live win probability, the link, "collecting…".
    await advanceUntil(page, pointsAtLeast, 1);
    await phase(page, 'live');
    let text = await card(page).innerText();
    assert.match(text, /BOS 0, DET 0/);
    assert.match(text, /Live · 11:56 - 1st/);
    assert.match(text, /Live win probability: BOS \d+%, DET \d+%/);
    const how = card(page).getByRole('link', { name: /How this is computed/ });
    assert.equal(await how.getAttribute('href'), `${URL_}nba/matchups/methodology/#live`);
    assert.equal(await card(page).locator('.fo-wp-spark').getAttribute('data-state'), 'collecting');
    assert.match(await card(page).locator('.fo-wp-spark').innerText(), /collecting…/);
    assert.equal((await historyPoints(page)).length, 1, 'one point per poll');

    await advanceUntil(page, pointsAtLeast, 2);
    await page.waitForFunction(() => /6:45 - 1st/.test(document.querySelector('#dg-today-body li[data-game-id="401909452"]')?.textContent || ''));
    assert.equal((await historyPoints(page)).length, 2);
    assert.equal(await card(page).locator('.fo-wp-spark').getAttribute('data-state'), 'collecting');

    // Third poll: the line, named by its text equivalent.
    await advanceUntil(page, pointsAtLeast, 3);
    await page.waitForFunction(() => document.querySelector('#dg-today-body .fo-wp-spark')?.getAttribute('data-state') === 'line');
    assert.equal((await historyPoints(page)).length, 3);
    const svg = card(page).locator('.fo-wp-spark svg[role="img"]');
    const labelId = await svg.getAttribute('aria-labelledby');
    const label = await page.locator(`#${labelId}`).textContent();
    assert.match(label, /^DET win probability (moved from \d+% to \d+%|stayed at \d+%) over the last \d+ min$/);
    // The accessible name of the line is that text.
    const snap = await page.locator('#dg-today-body').ariaSnapshot();
    assert.ok(snap.includes(`img "${label}"`), snap);
    // The figure beside the line is the newest point, and both are the NBA card's own number
    // for this state (shared nbaLiveWp on the halftime score, DET 59 BOS 51, Q2 0:00).
    const pts = await historyPoints(page);
    const home = Math.round(pts[2][1] * 100);
    assert.match(await card(page).innerText(), new RegExp(`DET ${home}%`));
    const sigma = liveJson('nba_live_params.json').win_probability.margin_sigma;
    const row = liveJson('nba_matchups_slates.json').matchups[0];
    const pm = nbaLiveWp.pregameMargin(row, sigma);
    assert.equal(pts[2][1], nbaLiveWp.liveHomeWp({ state: 'in', lead: 8, period: 2, clockSec: 0, margin: pm.margin, sigma }));
    assert.equal(espn.length, 4, 'one ESPN request per poll, nothing extra');

    // Away and back: the history is still there and the line is drawn again.
    await page.goto(URL_ + 'guide/');
    await page.goto(URL_);
    await page.waitForFunction(() => document.querySelector('#dg-today-body .fo-wp-spark')?.getAttribute('data-state') === 'line', null, { timeout: 10000 });
    assert.ok((await historyPoints(page)).length >= 3);

    // 3. Final, not yet published: ESPN's final score, graded against the committed pick, labelled.
    await advanceUntil(page, atPhase, 'final-unpublished');
    text = await card(page).innerText();
    assert.match(text, /BOS 117, DET 103/);
    assert.match(text, /Final, not yet in season totals · Picked BOS/);
    assert.match(text, /✓ Pick correct/);
    assert.equal(await card(page).locator('.dg-wp').count(), 0);
    assert.deepEqual(errors, []);
  } finally {
    await context.close();
  }
});

test('landing live card: the published final takes over and drops the sparkline history', async () => {
  const published = JSON.parse(JSON.stringify(LIVE_DIGEST));
  Object.assign(published.today[0], { status: 'final', final: true, home_score: 103, away_score: 117, hit: true });
  const { context, page, errors } = await openLive(() => 'final', published);
  try {
    await context.addInitScript((k) => {
      if (!sessionStorage.getItem(k)) sessionStorage.setItem(k, JSON.stringify({ v: 1, points: [[Date.now(), 0.5]] }));
    }, HISTORY_KEY);
    await page.goto(URL_);
    await phase(page, 'published');
    const text = await card(page).innerText();
    assert.match(text, /BOS 117, DET 103/);
    assert.match(text, /Hit/);
    assert.doesNotMatch(text, /not yet in season totals/);
    await page.waitForFunction((k) => sessionStorage.getItem(k) === null, HISTORY_KEY, { timeout: 10000 });
    assert.deepEqual(errors, []);
  } finally {
    await context.close();
  }
});
