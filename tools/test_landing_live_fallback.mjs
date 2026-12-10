#!/usr/bin/env node
// Browser test for the landing page's live scores when ESPN fails (front-office#268).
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
