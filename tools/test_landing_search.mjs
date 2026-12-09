#!/usr/bin/env node
// Browser test for the landing-page site search (front-office#317, SS-1), run on an
// assembled static site (the same layout deploy.yml builds in site/, with
// search-index.json written by tools/build_search_index.mjs).
//
// Checks:
//   1. search-index.json is not requested on page load, only on first focus.
//   2. "/" focuses the box, but not while typing in another field.
//   3. For each sport: typing a page, a player and (when the sport has teams in the
//      index) a team, then arrows and Enter, opens a URL the site serves (HTTP 200);
//      player URLs open that player's detail panel on the Players hub.
//   4. Results are grouped (Teams, Players, Pages), each option names its sport;
//      a followed team (My Teams storage) comes first; Esc clears.
//
// Needs playwright (CI installs it with --no-save, as for tools/axe_landing.mjs).
// Usage: SEARCH_SITE_DIR=<assembled site dir> node --test tools/test_landing_search.mjs
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { readFile, stat } from 'node:fs/promises';
import { readFileSync } from 'node:fs';
import { join, extname, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const here = dirname(fileURLToPath(import.meta.url));
const { chromium } = process.env.PLAYWRIGHT_FROM
  ? createRequire(join(process.env.PLAYWRIGHT_FROM, 'noop.js'))('playwright')
  : await import('playwright');

const SITE = process.env.SEARCH_SITE_DIR;
if (!SITE) throw new Error('Set SEARCH_SITE_DIR to an assembled site (with search-index.json).');
const PORT = Number(process.env.SEARCH_TEST_PORT || 4195);
const BASE = `http://localhost:${PORT}/front-office/`;
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json',
  '.txt': 'text/plain', '.svg': 'image/svg+xml', '.png': 'image/png', '.webp': 'image/webp', '.woff2': 'font/woff2', '.mp4': 'video/mp4' };
const index = JSON.parse(readFileSync(join(SITE, 'search-index.json'), 'utf8'));
const SPORT = { nfl: 'NFL', nba: 'NBA', wnba: 'WNBA', mlb: 'MLB' };

// A static file server for the site under /front-office/, like GitHub Pages.
let server;
let browser;
before(async () => {
  server = createServer(async (req, res) => {
    const p = decodeURIComponent(req.url.split('?')[0]);
    if (!p.startsWith('/front-office/') || p.split('/').includes('..')) { res.writeHead(404); return res.end(); }
    let file = join(SITE, p.slice('/front-office/'.length));
    try {
      if ((await stat(file)).isDirectory()) {
        if (!p.endsWith('/')) { res.writeHead(301, { Location: `${p}/` }); return res.end(); }
        file = join(file, 'index.html');
      }
      const body = await readFile(file);
      res.writeHead(200, { 'Content-Type': TYPES[extname(file)] || 'application/octet-stream' });
      res.end(body);
    } catch {
      res.writeHead(404); res.end('not found');
    }
  });
  await new Promise((r) => server.listen(PORT, r));
  browser = await chromium.launch();
});
after(async () => {
  await browser?.close();
  server?.close();
});

async function openLanding({ teams } = {}) {
  const context = await browser.newContext();
  if (teams) await context.addInitScript((v) => localStorage.setItem('fo-teams', v), JSON.stringify({ v: 1, teams }));
  // Keep the test offline: block ESPN and other outside requests.
  await context.route((url) => !url.href.startsWith(`http://localhost:${PORT}/`), (r) => r.abort());
  const page = await context.newPage();
  const indexRequests = [];
  page.on('request', (r) => { if (r.url().includes('search-index.json')) indexRequests.push(r.url()); });
  await page.goto(BASE);
  return { context, page, indexRequests };
}

async function typeQuery(page, q) {
  const input = page.locator('#fo-search-input');
  await input.fill('');
  await input.pressSequentially(q);
  await page.waitForFunction(() => {
    const l = document.getElementById('fo-search-list');
    return l && !l.hidden && l.querySelector('[role=option]');
  });
}

/** Option rows as { sport, label, url, group }. */
function options(page) {
  return page.$$eval('#fo-search-list [role=option]', (els) => els.map((o) => ({
    sport: o.querySelector('.fo-search__sport').textContent,
    label: o.querySelector('.fo-search__label').textContent,
    url: o.getAttribute('data-url'),
    group: o.closest('[role=group]').getAttribute('aria-label'),
  })));
}

test('index is fetched on first focus, not on load; "/" focuses the box except in another field', async () => {
  const { context, page, indexRequests } = await openLanding();
  await page.waitForLoadState('networkidle');
  assert.equal(await page.locator('#fo-search').isVisible(), true);
  assert.deepEqual(indexRequests, [], 'no index request on load');
  // "/" while typing in another field does nothing.
  await page.evaluate(() => {
    const f = document.createElement('input'); f.id = 'other-field'; document.body.appendChild(f);
  });
  await page.focus('#other-field');
  await page.keyboard.press('/');
  assert.equal(await page.evaluate(() => document.activeElement.id), 'other-field');
  assert.equal(await page.inputValue('#other-field'), '/');
  await page.evaluate(() => document.getElementById('other-field').remove());
  await page.evaluate(() => document.activeElement && document.activeElement.blur());
  await page.keyboard.press('/');
  assert.equal(await page.evaluate(() => document.activeElement.id), 'fo-search-input');
  assert.equal(await page.inputValue('#fo-search-input'), '', '"/" is not typed into the box');
  await page.waitForResponse((r) => r.url().includes('search-index.json'));
  assert.equal(indexRequests.length, 1);
  // Esc clears.
  await typeQuery(page, 'playoff');
  await page.keyboard.press('Escape');
  assert.equal(await page.inputValue('#fo-search-input'), '');
  assert.equal(await page.locator('#fo-search-list').isHidden(), true);
  await context.close();
});

test('results are grouped by kind and each names its sport', async () => {
  const { context, page } = await openLanding();
  await page.focus('#fo-search-input');
  await typeQuery(page, 'player');
  const rows = await options(page);
  const groups = [...new Set(rows.map((r) => r.group))];
  assert.ok(groups.includes('Pages'));
  const order = ['Teams', 'Players', 'Pages'];
  assert.deepEqual(groups, order.filter((g) => groups.includes(g)), 'groups in Teams, Players, Pages order');
  for (const r of rows) assert.ok(Object.values(SPORT).includes(r.sport), `sport label on ${r.label}`);
  await context.close();
});

const teamSports = Object.keys(SPORT).filter((s) => index.e.some((e) => e.s === s && e.k === 'tm'));

test('a followed team comes first among teams', { skip: teamSports.length ? false : 'no teams in this index' }, async () => {
  // Pick a query matching two or more teams, follow the one that would rank last.
  const teams = index.e.filter((e) => e.k === 'tm');
  const base = await openLanding();
  await base.page.focus('#fo-search-input');
  let q = null;
  let before_ = null;
  for (const word of ['new', 'city', 'los', 'san', 'a']) {
    if (teams.filter((t) => t.l.toLowerCase().split(/\W+/).some((w) => w.startsWith(word))).length < 2) continue;
    await typeQuery(base.page, word);
    const t = (await options(base.page)).filter((r) => r.group === 'Teams');
    if (t.length >= 2) { q = word; before_ = t; break; }
  }
  await base.context.close();
  assert.ok(q, 'found a query matching two teams');
  const last = before_[before_.length - 1];
  const entry = teams.find((t) => t.u === last.url);
  const { context, page } = await openLanding({ teams: [{ sport: entry.s, team: entry.x }] });
  await page.focus('#fo-search-input');
  await typeQuery(page, q);
  const after_ = (await options(page)).filter((r) => r.group === 'Teams');
  assert.equal(after_[0].url, last.url);
  assert.match(await page.locator('#fo-search-list [role=option]').first().innerText(), /Following/);
  await context.close();
});

/** Search, move with the arrows to the wanted option, press Enter, return the response. */
async function openVia(page, query, url) {
  await page.focus('#fo-search-input');
  await typeQuery(page, query);
  const rows = await options(page);
  const at = rows.findIndex((r) => r.url === url);
  assert.ok(at >= 0, `"${query}" lists ${url}; got ${rows.map((r) => r.url).join(', ')}`);
  for (let i = 0; i <= at; i++) await page.keyboard.press('ArrowDown');
  assert.equal(await page.getAttribute('#fo-search-input', 'aria-activedescendant'), `fo-search-o${at}`);
  const [resp] = await Promise.all([page.waitForNavigation(), page.keyboard.press('Enter')]);
  return resp;
}

for (const sport of Object.keys(SPORT)) {
  const pick = (k, pred = () => true) => index.e.find((e) => e.s === sport && e.k === k && pred(e));
  const cases = [
    ['page', pick('pg', (e) => e.u !== `${sport}/`)],
    ['player', pick('pl')],
    ['team', pick('tm')],
  ];
  for (const [kind, entry] of cases) {
    test(`${SPORT[sport]} ${kind}: typing it on the landing page opens a URL the site serves`,
      { skip: entry ? false : `no ${kind} in the index for ${sport}` }, async () => {
        const { context, page } = await openLanding();
        const query = `${SPORT[sport]} ${entry.l}`;
        const resp = await openVia(page, query, entry.u);
        assert.equal(resp.status(), 200, `${entry.u} -> ${resp.status()}`);
        assert.equal(page.url(), new URL(entry.u, BASE).href);
        if (kind === 'player') {
          // The Players hub opens this player's detail panel from ?player=<id>.
          // NFL names are play-by-play style ("A.Rodgers"); the panel may show the full name.
          const surname = entry.l.split(/[ .]/).filter((w) => w && !/^(jr|sr|ii|iii|iv)$/i.test(w)).pop();
          const dialog = page.getByRole('dialog');
          await dialog.filter({ hasText: surname }).first().waitFor({ timeout: 20000 });
          console.log(`    panel open: ${(await dialog.first().innerText()).split(/\n/).slice(0, 2).join(' / ')}`);
        }
        console.log(`  ${SPORT[sport]} ${kind}: "${query}" -> ${entry.u} (HTTP ${resp.status()})`);
        await context.close();
      });
  }
}
