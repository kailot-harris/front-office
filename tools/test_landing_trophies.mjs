#!/usr/bin/env node
// Static checks for the league-card trophies and the landing page order (front-office#311).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, statSync } from 'node:fs';
import { extractCard } from './check_sport_nav_sync.mjs';

const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const SPORTS = ['nfl', 'nba', 'wnba', 'mlb'];
const cardBlock = (s) => {
  const start = html.indexOf(`<div class="card" data-sport="${s}">`);
  return html.slice(start, html.indexOf('</ul>', start));
};

test('the trophy showcase is gone from the top of the page', () => {
  assert.doesNotMatch(html, /trophy-showcase|trophy-tabs|id="trophy-video"/);
});

test('each sport card carries its trophy as a decorative, lazy still', () => {
  for (const s of SPORTS) {
    const block = cardBlock(s);
    const m = block.match(/<span class="card-trophy" aria-hidden="true">([\s\S]*?)<\/span>/);
    assert.ok(m, `${s}: card-trophy`);
    const img = m[1].match(/<img [^>]*>/)[0];
    assert.match(img, new RegExp(`src="assets/trophies/${s}-still-144\.webp"`));
    assert.match(img, /alt=""/);
    assert.match(img, /loading="lazy"/);
    assert.doesNotMatch(m[1], /<a\s|tabindex="0"|controls/, `${s}: not a link, not focusable`);
    // The trophy sits outside the header link.
    const a = block.indexOf('<a class="card-header"');
    assert.ok(block.indexOf('card-trophy') < a, `${s}: trophy before, not inside, the header link`);
    // The loop is never requested up front.
    assert.match(m[1], /<video [^>]*preload="none"[^>]*data-src="assets\/trophies\/[a-z]+-turntable\.mp4"/);
    assert.doesNotMatch(m[1], /<video [^>]*\ssrc=/);
  }
});

test('each card still holds only the sport home link and its five hubs', () => {
  for (const s of SPORTS) {
    const c = extractCard(html, s);
    assert.deepEqual(c.homeHrefs, ['/'], s);
    assert.equal(c.hubs.length, 5, s);
  }
});

test('the four stills add little weight', () => {
  const total = SPORTS.reduce((n, s) => n + statSync(new URL(`../assets/trophies/${s}-still-144.webp`, import.meta.url)).size, 0);
  assert.ok(total < 20000, `stills total ${total} bytes`);
});

test('the loop is hidden for reduced motion and the footer motion toggle', () => {
  assert.match(html, /html\[data-motion="off"\] \.card-trophy video \{ display: none; \}/);
  assert.match(html, /@media \(prefers-reduced-motion: reduce\) \{\s*\.card-trophy video \{ display: none; \}/);
});

test('page order: welcome, board, search, daily digest, sport cards, visuals, footer', () => {
  const at = (needle) => { const i = html.indexOf(needle); assert.ok(i !== -1, needle); return i; };
  const order = ['id="lp-welcome"', 'id="fo-search"', 'id="digest"', '<nav aria-label="Leagues">', 'id="gifs"', '<footer'];
  if (html.includes('id="lp-board"')) order.splice(1, 0, 'id="lp-board"');
  const pos = order.map(at);
  assert.deepEqual([...pos].sort((a, b) => a - b), pos, order.join(' < '));
});
