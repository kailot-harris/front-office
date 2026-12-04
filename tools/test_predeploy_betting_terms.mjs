#!/usr/bin/env node
/**
 * Tests for gate 4 (betting terms, front-office#250) in
 * scripts/predeploy_gate.mjs.
 *
 * - A clean per-game WP curve fixture passes; a dirty one (ESPN odds fields
 *   left in) fails.
 * - checkBettingTerms() scans <sport>/web/public/data/**.json recursively,
 *   including a wp_curves/ folder, in an isolated temp tree.
 * - Term-matching unit cases for the banned list and the allow-list.
 *
 * Usage: node tools/test_predeploy_betting_terms.mjs
 */

import assert from 'node:assert/strict';
import { copyFileSync, mkdirSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  checkBettingTerms,
  findBetTermsInText,
  scanJsonFileForBetTerms,
} from '../scripts/predeploy_gate.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));
const FIXTURES = join(__dirname, 'fixtures', 'wp_curves');
const CLEAN = join(FIXTURES, 'clean_nfl_2026_w13_KC_LV.json');
const DIRTY = join(FIXTURES, 'dirty_nfl_2026_w13_KC_LV.json');

const tests = [];
const test = (name, fn) => tests.push({ name, fn });

test('clean WP curve fixture has no betting terms', () => {
  assert.deepEqual(scanJsonFileForBetTerms(CLEAN), []);
});

test('dirty WP curve fixture is flagged (key and value hits)', () => {
  const hits = scanJsonFileForBetTerms(DIRTY);
  const terms = new Set(hits.flatMap((h) => h.terms));
  for (const t of ['bet', 'over_under', 'spread', 'moneyline']) {
    assert.ok(terms.has(t), `expected term ${t}; got ${[...terms].join(',')}`);
  }
  assert.ok(hits.some((h) => h.where === 'key' && h.jsonPath === '$.provider.overUnder'));
  assert.ok(hits.some((h) => h.where === 'value' && h.text === 'ESPN BET'));
});

function withSportTree(placements, fn) {
  const root = mkdtempSync(join(tmpdir(), 'fo-bet-gate-'));
  try {
    for (const [rel, src] of placements) {
      const dest = join(root, rel);
      mkdirSync(dirname(dest), { recursive: true });
      copyFileSync(src, dest);
    }
    fn(root);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

test('gate passes a tree whose wp_curves/ holds only the clean curve', () => {
  withSportTree(
    [
      ['nfl/web/public/data/wp_curves/2026/clean.json', CLEAN],
      ['nba/web/public/data/wp_curves/clean.json', CLEAN],
    ],
    (root) => {
      const res = checkBettingTerms(root);
      assert.equal(res.filesScanned, 2);
      assert.deepEqual(res.hits, []);
    }
  );
});

test('gate fails a tree with the dirty curve under any sport wp_curves/', () => {
  for (const sport of ['mlb', 'nba', 'nfl', 'wnba']) {
    withSportTree(
      [
        [`${sport}/web/public/data/wp_curves/2026/dirty.json`, DIRTY],
        ['nfl/web/public/data/wp_curves/clean.json', CLEAN],
      ],
      (root) => {
        const res = checkBettingTerms(root);
        assert.equal(res.filesScanned, 2);
        assert.ok(res.hits.length > 0, `${sport}: expected hits`);
        assert.ok(res.hits.every((h) => h.file.includes('dirty.json')));
      }
    );
  }
});

test('banned forms are matched as whole words across case styles', () => {
  const cases = {
    'betting odds': ['betting'],
    'odds-on favorite': ['odds_on'],
    american_odds: ['american_odds'],
    decimalOdds: ['decimal_odds'],
    fractional_odds: ['fractional_odds'],
    marketOdds: ['market_odds'],
    implied_probability: ['implied_probability'],
    'the implied probability': ['implied_probability'],
    wagers: ['wagers'],
    stake: ['stake'],
    homeMoneyline: ['moneyline'],
    parlay_legs: ['parlay'],
    sportsbook: ['sportsbook'],
    bookmaker: ['bookmaker'],
    vig: ['vig'],
    vigorish: ['vigorish'],
    point_spread: ['spread'],
    spreads: ['spreads'],
    over_under: ['over_under'],
    overUnder: ['over_under'],
    'over/under': ['over_under'],
    bets: ['bets'],
    gambling: ['gambling'],
  };
  for (const [text, expected] of Object.entries(cases)) {
    const got = findBetTermsInText(text);
    for (const e of expected) assert.ok(got.includes(e), `${text}: expected ${e}, got ${got}`);
  }
});

test('allow-listed words are not flagged', () => {
  for (const text of [
    'odds', 'log_odds', 'logOdds', 'log-odds', 'playoff odds', 'postseason odds',
    'playoffOdds', 'favorite', 'favorites', 'upset', 'upsets', 'juice',
    'Juice Scruggs', 'Mookie Betts', 'alphabet', 'overall', 'undergo',
    'playoff odds on Monday', 'went over the under-card', 'misstake',
  ]) {
    assert.deepEqual(findBetTermsInText(text), [], `unexpected hit for "${text}"`);
  }
});

let failed = 0;
for (const { name, fn } of tests) {
  try {
    fn();
    console.log(`PASS ${name}`);
  } catch (err) {
    failed++;
    console.log(`FAIL ${name}\n  ${err.message}`);
  }
}
console.log(`\n${tests.length - failed}/${tests.length} passed`);
process.exitCode = failed ? 1 : 0;
