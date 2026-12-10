#!/usr/bin/env node
// Tests for the site search index (front-office#317, SS-1):
// tools/build_search_index.mjs, tools/check_search_index_urls.mjs and the pure
// search helpers in assets/landing/search.js.
//
// Usage: node --test tools/test_build_search_index.mjs

import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

import {
  buildSearchIndex,
  findBetTermsInIndex,
  parseHubConfig,
  readProfiles,
  readTeams,
  INDEX_FILE,
} from './build_search_index.mjs';
import { checkSearchIndexUrls, urlToFile } from './check_search_index_urls.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.join(here, '..');
const BUILD = path.join(here, 'build_search_index.mjs');
const CHECK = path.join(here, 'check_search_index_urls.mjs');

const SWITCHER = {
  sports: {
    nfl: { label: 'NFL', pages: { '/': 'Season Standings', '/players': 'Player Ratings & Projections' } },
    wnba: { label: 'WNBA', pages: { '/': 'Season Standings', '/playoffs': 'Playoff Simulator' } },
  },
};
const HUBS = { '': 'Standings & Playoffs', players: 'Players', playoffs: 'Standings & Playoffs' };

function fixtureSports() {
  return {
    nfl: {
      hubs: HUBS,
      teams: readTeams({ generated_at: 'x', teams: [{ team: 'KC', name: 'Kansas City Chiefs', short_name: 'Chiefs', espn_abbr: 'KC' }] }),
      profiles: readProfiles({ profiles: [{ playerId: '00-0023459', playerName: 'A.Rodgers', team: 'PIT', position: 'QB', overallRating: 49.9 }] }),
    },
    wnba: {
      hubs: HUBS,
      teams: null, // no teams_index.json yet
      // WNBA: a bare list. Same id as an NFL player on purpose: never joined.
      profiles: readProfiles([{ playerId: '00-0023459', playerName: "A'ja Wilson", team: 'LV', position: 'C' }]),
    },
  };
}

test('parseHubConfig reads each page route\'s hub from a real foSportConfig.ts', () => {
  for (const s of ['nfl', 'nba', 'wnba', 'mlb']) {
    const hubs = parseHubConfig(fs.readFileSync(path.join(ROOT, s, 'web', 'lib', 'foSportConfig.ts'), 'utf8'));
    assert.equal(hubs[''], 'Standings & Playoffs', s);
    assert.equal(hubs.players, 'Players', s);
    assert.equal(hubs.diagnostics, 'Model', s);
    assert.equal(hubs.matchups, 'Today', s);
  }
});

test('readProfiles takes the WNBA bare list and the wrapped profiles[]; readTeams the teams_index shape', () => {
  assert.equal(readProfiles([{ playerId: '1' }]).length, 1);
  assert.equal(readProfiles({ profiles: [{ playerId: '1' }, { playerId: '2' }] }).length, 2);
  assert.equal(readProfiles({ players: [] }), null);
  assert.equal(readProfiles(null), null);
  assert.deepEqual(readTeams({ teams: [{ team: 'BOS', name: 'Boston Celtics' }, { team: 'BOS' }, { team: 'bad code!' }, { team: 'NYY' }] }),
    [{ team: 'BOS', name: 'Boston Celtics' }, { team: 'NYY', name: 'NYY' }]);
  assert.equal(readTeams(null), null);
  assert.equal(readTeams([{ team: 'BOS' }]), null);
});

test('builds pages, teams and players with short keys and the agreed URLs', () => {
  const { index, warnings, counts } = buildSearchIndex(SWITCHER, fixtureSports(), '2026-12-09T00:00:00Z');
  assert.deepEqual(Object.keys(index), ['v', 'at', 'e']);
  for (const e of index.e) {
    for (const k of Object.keys(e)) assert.ok(['s', 'k', 'l', 'x', 'u'].includes(k), `unexpected key ${k}`);
  }
  const by = (s, k, l) => index.e.find((e) => e.s === s && e.k === k && e.l === l);
  assert.deepEqual(by('nfl', 'pg', 'Season Standings'), { s: 'nfl', k: 'pg', l: 'Season Standings', x: 'Standings & Playoffs', u: 'nfl/' });
  assert.deepEqual(by('nfl', 'pg', 'Player Ratings & Projections').u, 'nfl/players/');
  assert.deepEqual(by('nfl', 'tm', 'Kansas City Chiefs'), { s: 'nfl', k: 'tm', l: 'Kansas City Chiefs', x: 'KC', u: 'nfl/teams/KC/' });
  assert.deepEqual(by('nfl', 'pl', 'A.Rodgers'), { s: 'nfl', k: 'pl', l: 'A.Rodgers', x: 'PIT · QB', u: 'nfl/players/?player=00-0023459' });
  assert.deepEqual(by('wnba', 'pl', "A'ja Wilson").u, 'wnba/players/?player=00-0023459');
  assert.deepEqual(counts, { nfl: { pg: 2, tm: 1, pl: 1 }, wnba: { pg: 2, tm: 0, pl: 1 } });
  assert.ok(warnings.includes('wnba: no teams_index.json; indexed without teams'), warnings.join('\n'));
  assert.equal(warnings.filter((w) => /duplicate/.test(w)).length, 0, 'same id in two sports is not a duplicate');
});

test('entries are keyed by sport plus id: duplicates inside one sport are dropped with a warning', () => {
  const sports = fixtureSports();
  sports.nfl.profiles.push({ playerId: '00-0023459', playerName: 'Someone Else', team: 'KC', position: 'QB' });
  sports.nfl.profiles.push({ playerName: 'No Id' });
  const { index, warnings } = buildSearchIndex(SWITCHER, sports);
  assert.equal(index.e.filter((e) => e.s === 'nfl' && e.k === 'pl').length, 1);
  assert.ok(warnings.some((w) => /nfl: duplicate pl id 00-0023459/.test(w)));
  assert.ok(warnings.some((w) => /nfl: 1 player profile\(s\) without playerId/.test(w)));
});

test('a banned betting word in a label is found by the gate-4 matcher', () => {
  const sports = fixtureSports();
  sports.nfl.profiles.push({ playerId: '9', playerName: 'Parlay Pete', team: 'KC', position: 'QB' });
  const hits = findBetTermsInIndex(buildSearchIndex(SWITCHER, sports).index);
  assert.ok(hits.some((h) => h.terms.includes('parlay')), JSON.stringify(hits));
  assert.deepEqual(findBetTermsInIndex(buildSearchIndex(SWITCHER, fixtureSports()).index), []);
});

// --- CLI and URL check on a small assembled site ---------------------------

function write(p, body) {
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p, typeof body === 'string' ? body : JSON.stringify(body));
}

/** A tiny assembled site: every index URL exists, except what `omit` removes. */
function makeSite({ teamsFor = ['nfl'], omit = [] } = {}) {
  const site = fs.mkdtempSync(path.join(os.tmpdir(), 'fo-search-site-'));
  const switcher = JSON.parse(fs.readFileSync(path.join(ROOT, 'nav', 'switcher.json'), 'utf8'));
  for (const [s, cfg] of Object.entries(switcher.sports)) {
    for (const route of Object.keys(cfg.pages)) write(path.join(site, s, ...route.split('/').filter(Boolean), 'index.html'), '<html></html>');
    write(path.join(site, s, 'data', 'player_dna_profiles.json'),
      s === 'wnba' ? [{ playerId: 'w1', playerName: 'Caitlin Clark', team: 'IND', position: 'G' }]
        : { profiles: [{ playerId: `${s}1`, playerName: `${s} Player`, team: 'AAA', position: 'X' }] });
    write(path.join(site, s, 'players', 'index.html'), '<html></html>');
    if (teamsFor.includes(s)) {
      write(path.join(site, s, 'data', 'teams_index.json'), { generated_at: 'x', teams: [{ team: 'KC', name: 'Kansas City Chiefs', short_name: 'Chiefs' }] });
      write(path.join(site, s, 'teams', 'KC', 'index.html'), '<html></html>');
    }
  }
  for (const rel of omit) fs.rmSync(path.join(site, rel), { recursive: true, force: true });
  return site;
}

const run = (script, args) => spawnSync(process.execPath, [script, ...args], { encoding: 'utf8', env: { ...process.env, GITHUB_ACTIONS: '' } });

test('CLI writes the index, logs its size and counts, and warns for each sport without teams_index.json', () => {
  const site = makeSite({ teamsFor: ['nfl'] });
  try {
    const r = run(BUILD, ['--write', site]);
    assert.equal(r.status, 0, r.stderr);
    assert.match(r.stdout, /search-index\.json: \d+ entries \(pages \d+, teams 1, players 4\), \d+ bytes \([\d.]+ KB; [\d.]+ KB gzipped\)/);
    assert.match(r.stdout, /nfl: pages \d+, teams 1, players 1/);
    for (const s of ['nba', 'wnba', 'mlb']) assert.match(r.stderr, new RegExp(`WARN: ${s}: no teams_index.json; indexed without teams`));
    assert.doesNotMatch(r.stderr, /WARN: nfl: no teams_index/);
    const index = JSON.parse(fs.readFileSync(path.join(site, INDEX_FILE), 'utf8'));
    assert.ok(index.e.some((e) => e.u === 'wnba/players/?player=w1'));

    const ok = run(CHECK, [site]);
    assert.equal(ok.status, 0, ok.stderr);
    assert.match(ok.stdout, /OK: all \d+ search index URLs exist/);
  } finally {
    fs.rmSync(site, { recursive: true, force: true });
  }
});

test('CLI fails when a sport has no player_dna_profiles.json', () => {
  const site = makeSite({ omit: ['mlb/data/player_dna_profiles.json'] });
  try {
    const r = run(BUILD, ['--write', site]);
    assert.equal(r.status, 1);
    assert.match(r.stderr, /no player_dna_profiles\.json for: mlb/);
    assert.equal(fs.existsSync(path.join(site, INDEX_FILE)), false);
  } finally {
    fs.rmSync(site, { recursive: true, force: true });
  }
});

test('URL check fails the deploy when an index URL is missing from the built site', () => {
  const site = makeSite({ teamsFor: ['nfl'] });
  try {
    assert.equal(run(BUILD, ['--write', site]).status, 0);
    // The team page was not built, and one entry is edited to a bad URL.
    fs.rmSync(path.join(site, 'nfl', 'teams', 'KC'), { recursive: true });
    const p = path.join(site, INDEX_FILE);
    const index = JSON.parse(fs.readFileSync(p, 'utf8'));
    index.e.push({ s: 'nba', k: 'pg', l: 'Nowhere', u: 'nba/no-such-page/' });
    fs.writeFileSync(p, JSON.stringify(index));
    const { missing } = checkSearchIndexUrls(site, index);
    assert.deepEqual(missing.map((m) => m.url).sort(), ['nba/no-such-page/', 'nfl/teams/KC/']);
    const r = run(CHECK, [site]);
    assert.equal(r.status, 1);
    assert.match(r.stderr, /BLOCKED: 2 of \d+ search index URL\(s\) do not exist/);
    assert.match(r.stderr, /nfl "Kansas City Chiefs" -> nfl\/teams\/KC\//);
  } finally {
    fs.rmSync(site, { recursive: true, force: true });
  }
});

test('urlToFile resolves folders and refuses absolute, external and parent URLs', () => {
  assert.equal(urlToFile('/s', 'nba/players/?player=1'), path.join('/s', 'nba', 'players', 'index.html'));
  assert.equal(urlToFile('/s', 'nba/'), path.join('/s', 'nba', 'index.html'));
  assert.equal(urlToFile('/s', 'llms.txt'), path.join('/s', 'llms.txt'));
  for (const bad of ['/nba/', 'https://x.test/nba/', '//x.test/', 'nba/../../etc/', '', null]) assert.equal(urlToFile('/s', bad), null, String(bad));
});

// --- Landing search helpers (assets/landing/search.js) ---------------------

function loadSearch() {
  const ctx = { console };
  ctx.window = ctx;
  vm.createContext(ctx);
  vm.runInContext(fs.readFileSync(path.join(ROOT, 'assets', 'landing', 'search.js'), 'utf8'), ctx);
  const S = ctx.FoSearch;
  // Copy results out of the vm realm so deepStrictEqual compares plain values.
  return { prepare: S.prepare, search: (...a) => JSON.parse(JSON.stringify(S.search(...a))) };
}

const SAMPLE = {
  v: 1,
  e: [
    { s: 'nba', k: 'tm', l: 'Boston Celtics', x: 'BOS', u: 'nba/teams/BOS/' },
    { s: 'wnba', k: 'tm', l: 'Boston Lights', x: 'BLT', u: 'wnba/teams/BLT/' },
    { s: 'nba', k: 'pl', l: 'Luka Doncic', x: 'LAL · G', u: 'nba/players/?player=3945274' },
    { s: 'nfl', k: 'pl', l: 'A.Rodgers', x: 'PIT · QB', u: 'nfl/players/?player=00-0023459' },
    { s: 'wnba', k: 'pl', l: "A'ja Wilson", x: 'LV · C', u: 'wnba/players/?player=3149391' },
    { s: 'mlb', k: 'pg', l: 'Playoff Simulator', x: 'Standings & Playoffs', u: 'mlb/playoffs/' },
    { s: 'nba', k: 'pg', l: 'Playoff Simulator', x: 'Standings & Playoffs', u: 'nba/playoffs/' },
    { s: 'nba', k: 'pg', l: 'Player Ratings & Projections', x: 'Players', u: 'nba/players/' },
  ],
};

test('search groups by kind (teams, players, pages) and keeps each sport', () => {
  const S = loadSearch();
  const P = S.prepare(SAMPLE);
  const g = S.search(P, 'play', []);
  assert.deepEqual(g.map((x) => x.label), ['Pages']);
  assert.deepEqual(g[0].items.map((i) => i.e.u), ['mlb/playoffs/', 'nba/playoffs/', 'nba/players/']);
  assert.deepEqual(new Set(g[0].items.map((i) => i.e.s)), new Set(['nba', 'mlb']));
  const mixed = S.search(P, 'bos', []);
  assert.deepEqual(mixed.map((x) => x.kind), ['tm']);
  assert.equal(S.search(P, '', []).length, 0);
});

test('followed teams rank first', () => {
  const S = loadSearch();
  const P = S.prepare(SAMPLE);
  const plain = S.search(P, 'boston', [])[0].items.map((i) => i.e.x);
  assert.deepEqual(plain, ['BLT', 'BOS']); // equal match: shorter name first
  const mine = S.search(P, 'boston', [{ sport: 'nba', team: 'BOS' }])[0].items;
  assert.deepEqual(mine.map((i) => i.e.x), ['BOS', 'BLT']);
  assert.equal(mine[0].followed, true);
  assert.equal(mine[1].followed, false);
  // Following the same code in another sport does not count.
  assert.deepEqual(S.search(P, 'boston', [{ sport: 'nfl', team: 'BOS' }])[0].items.map((i) => i.e.x), ['BLT', 'BOS']);
});

test('matching ignores accents and punctuation, matches word starts, and takes the sport as a word', () => {
  const S = loadSearch();
  const P = S.prepare(SAMPLE);
  assert.equal(S.search(P, 'doncić', [])[0].items[0].e.l, 'Luka Doncic');
  assert.equal(S.search(P, 'rodgers', [])[0].items[0].e.s, 'nfl');
  assert.equal(S.search(P, "a'ja", [])[0].items[0].e.l, "A'ja Wilson");
  const mlb = S.search(P, 'mlb playoff', []);
  assert.deepEqual(mlb[0].items.map((i) => i.e.u), ['mlb/playoffs/']);
  assert.equal(S.search(P, 'zzzz', []).length, 0);
});
