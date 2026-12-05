import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  BASE_URL, buildLlmsTxt, normalizeManifest, findBetTermsInLlmsTxt,
} from './build_llms_txt.mjs';

const SWITCHER = {
  sports: {
    nba: { label: 'NBA', pages: { '/': 'Season Standings', '/cap-sheet': 'Payroll & Cap' } },
    mlb: { label: 'MLB', pages: { '/': 'Season Standings' } },
  },
};

const ARRAY_MANIFEST = {
  generated_at: '2026-12-04T21:25:56Z',
  schedule_through_date: '2026-10-24',
  datasets: [
    { file: 'player_leaders.json', generated_at: '2026-11-07T14:55:15Z', through_date: '2026-10-24', lifecycle: 'season_final' },
    { file: 'mystery.json', generated_at: 'not a date', coverage_note: 'A note from the manifest' },
  ],
};

const OBJECT_MANIFEST = {
  generated_at: '2026-12-05T05:26:19Z',
  datasets: {
    'cba_cap_sheet.json': { generated_at: '2026-12-05T05:21:57Z', through_date: null, lifecycle: 'live' },
    'unknown.json': {},
  },
};

test('normalizeManifest handles both manifest shapes', () => {
  assert.deepEqual(normalizeManifest(ARRAY_MANIFEST).map((d) => d.file), ['player_leaders.json', 'mystery.json']);
  assert.deepEqual(normalizeManifest(OBJECT_MANIFEST).map((d) => d.file), ['cba_cap_sheet.json', 'unknown.json']);
  assert.deepEqual(normalizeManifest(null), []);
  assert.deepEqual(normalizeManifest({ datasets: [{ nofile: 1 }] }), []);
});

test('buildLlmsTxt lists pages and data in sport order with absolute URLs', () => {
  const txt = buildLlmsTxt(SWITCHER, { nba: OBJECT_MANIFEST, mlb: ARRAY_MANIFEST });
  assert.match(txt, /^# Front Office\n\n> .*3 interactive pages/);
  assert.ok(txt.indexOf('## NBA') < txt.indexOf('## MLB'), 'nba before mlb');
  assert.ok(txt.includes(`- [Season Standings](${BASE_URL}/nba/)`));
  assert.ok(txt.includes(`- [Payroll & Cap](${BASE_URL}/nba/cap-sheet/)`));
  assert.ok(txt.includes(`- [player_leaders.json](${BASE_URL}/mlb/data/player_leaders.json): Player leaderboards. (updated 2026-11-07; data through 2026-10-24; season final)`));
  assert.ok(txt.includes(`- [mystery.json](${BASE_URL}/mlb/data/mystery.json): A note from the manifest.`));
  assert.ok(txt.includes(`- [unknown.json](${BASE_URL}/nba/data/unknown.json)\n`), 'no description, no dates');
  assert.ok(txt.includes('(manifest updated 2026-12-04; games through 2026-10-24)'));
  assert.ok(!txt.includes('## WNBA'), 'sports missing from switcher are skipped');
});

test('a sport with no manifest says so instead of listing nothing', () => {
  const txt = buildLlmsTxt(SWITCHER, { nba: null, mlb: ARRAY_MANIFEST });
  assert.ok(txt.includes('### NBA data\n\n- No data manifest was published'));
});

test('betting-term check flags prose but ignores URLs', () => {
  assert.deepEqual(findBetTermsInLlmsTxt('- [x](https://e.com/betting/x.json): fine text'), []);
  const hits = findBetTermsInLlmsTxt('ok\n- a parlay line');
  assert.equal(hits.length, 1);
  assert.equal(hits[0].line, 2);
  assert.deepEqual(hits[0].terms, ['parlay']);
});

test('output for the real switcher and manifests has no betting terms', () => {
  const root = path.resolve(fileURLToPath(import.meta.url), '..', '..');
  const switcher = JSON.parse(fs.readFileSync(path.join(root, 'nav', 'switcher.json'), 'utf8'));
  const manifests = {};
  for (const s of ['nfl', 'nba', 'wnba', 'mlb']) {
    const p = path.join(root, s, 'web', 'public', 'data', 'data_manifest.json');
    manifests[s] = fs.existsSync(p) ? JSON.parse(fs.readFileSync(p, 'utf8')) : null;
  }
  const txt = buildLlmsTxt(switcher, manifests);
  assert.deepEqual(findBetTermsInLlmsTxt(txt), []);
});
