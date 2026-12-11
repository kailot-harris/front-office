#!/usr/bin/env node
// front-office#350: the shared ESPN request budget (shared-ui/liveBudget.js) loads as a plain
// ES module with no build step (so the landing page can use it), and the site-wide
// live-config.json switch is valid and turns live ON at the code's own minimum intervals.
// The full behaviour tests run in each sport repo (web/tests/unit/live/liveBudget.test.ts).
// Usage: node --test tools/test_live_budget.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const budget = await import(pathToFileURL(join(root, 'shared-ui', 'liveBudget.js')).href);

test('liveBudget.js imports with no build step and exports the budget', () => {
  assert.equal(budget.BUDGET.cardMs, 30_000);
  assert.equal(budget.BUDGET.liveMs, 10_000);
  assert.equal(budget.BUDGET.clutchMs, 5_000);
  assert.equal(budget.LIVE_CREDIT, 'Live scores: ESPN');
  for (const fn of ['isClutch', 'nextPollMs', 'parseLiveConfig', 'loadLiveConfig', 'createBudgetFetcher', 'gradePick']) {
    assert.equal(typeof budget[fn], 'function', fn);
  }
});

test('live-config.json is valid, turns live on, and does not lower any interval', () => {
  const raw = JSON.parse(readFileSync(join(root, 'live-config.json'), 'utf8'));
  const cfg = budget.parseLiveConfig(raw);
  assert.equal(cfg.enabled, true);
  assert.deepEqual(
    { cardMs: cfg.cardMs, liveMs: cfg.liveMs, clutchMs: cfg.clutchMs },
    { cardMs: raw.cardSec * 1000, liveMs: raw.liveSec * 1000, clutchMs: raw.clutchSec * 1000 },
    'every interval in live-config.json must be at or above the code minimum',
  );
});

test('a missing or invalid config means live is off', () => {
  for (const raw of [null, {}, { enabled: 'true' }, { enabled: 1 }]) {
    assert.equal(budget.parseLiveConfig(raw).enabled, false);
  }
});

test('a missing config file reads and discards the error body', async () => {
  let read = false;
  const fake = async () => ({ ok: false, status: 404, text: async () => { read = true; return '<html>'; } });
  const cfg = await budget.loadLiveConfig('/front-office/live-config.json', fake);
  assert.equal(cfg.enabled, false);
  assert.equal(read, true, 'an unread error body keeps the request open and blocks network idle');
});

test('deploy copies live-config.json to the site root', () => {
  const deploy = readFileSync(join(root, '.github', 'workflows', 'deploy.yml'), 'utf8');
  assert.match(deploy, /cp live-config\.json site\//);
  assert.match(deploy, /cp shared-ui\/liveBudget\.js site\/shared-ui\//);
});

test('every sport clutch rule matches the spec examples', () => {
  const g = (o) => ({ state: 'in', period: 4, clockSec: 100, homeScore: 0, awayScore: 0, ...o });
  assert.equal(budget.isClutch('nba', g({ homeScore: 100, awayScore: 95 })), true);
  assert.equal(budget.isClutch('wnba', g({ homeScore: 80, awayScore: 74 })), false);
  assert.equal(budget.isClutch('nfl', g({ clockSec: 800, homeScore: 24, awayScore: 16 })), true);
  assert.equal(budget.isClutch('nfl', g({ period: 2, clockSec: 119, homeScore: 30, awayScore: 0 })), true);
  assert.equal(budget.isClutch('mlb', g({ period: 9, homeScore: 4, awayScore: 3 })), true);
});

test('the landing page shows the same live-feed fallback line as the sport apps (front-office#268)', () => {
  assert.equal(budget.LIVE_UNAVAILABLE, 'Live scores unavailable; showing last published results');
  const digest = readFileSync(join(root, 'assets', 'landing', 'digest.js'), 'utf8');
  const m = digest.match(/var LIVE_UNAVAILABLE = '([^']+)';/);
  assert.ok(m, 'digest.js defines LIVE_UNAVAILABLE');
  assert.equal(m[1], budget.LIVE_UNAVAILABLE);
});
