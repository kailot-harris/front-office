// Tests for the sport apps' site search (front-office#318, SS-2).
// Run: node --test tools/test_site_search.mjs   (Node 22.18+ strips the TypeScript types)
//
// shared-ui/siteSearchIndex.ts must match the landing search (assets/landing/search.js)
// result for result when no current sport is given, on the index the deploy builds from
// this repo's sport mirrors; with a current sport, the only change is that sport's
// results moving up inside each group (after followed teams).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import vm from 'node:vm';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const ts = await import(pathToFileURL(join(ROOT, 'shared-ui', 'siteSearchIndex.ts')).href);

const win = {};
vm.runInThisContext(`(function (window) {\n${readFileSync(join(ROOT, 'assets', 'landing', 'search.js'), 'utf8')}\n})`)(win);
const landing = win.FoSearch;

const index = JSON.parse(
  execFileSync(process.execPath, [join(ROOT, 'tools', 'build_search_index.mjs'), '--repo', '--print'], {
    cwd: ROOT,
    stdio: ['ignore', 'pipe', 'ignore'],
    maxBuffer: 64 * 1024 * 1024,
  }).toString('utf8'),
);

const QUERIES = ['a', 'at', 'atl', 'atlanta', 'boston', 'bos', 'nba', 'wnba atl', 'payroll', 'cap', 'standings',
  'luka', 'doncic', 'wilson', 'jr', 'qb', 'kc', 'new york', 'los', 'model', 'playoff', 'zzzz', '  ', 'é'];
const FOLLOWED = [{ sport: 'wnba', team: 'NY' }, { sport: 'nfl', team: 'KC' }];
const flat = (groups) => groups.map((g) => [g.kind, g.label, g.items.map((i) => [i.e.s, i.e.k, i.e.u, i.followed])]);

test('the index has entries in all four sports', () => {
  const sports = new Set(index.e.map((e) => e.s));
  assert.deepEqual([...sports].sort(), ['mlb', 'nba', 'nfl', 'wnba']);
});

test('with no current sport, results equal the landing search', () => {
  const a = landing.prepare(index);
  const b = ts.prepareSearchIndex(index);
  assert.equal(b.length, a.length);
  for (const q of QUERIES) {
    for (const fol of [[], FOLLOWED]) {
      assert.deepEqual(flat(ts.searchSite(b, q, fol)), flat(landing.search(a, q, fol)), `query ${JSON.stringify(q)}`);
    }
  }
});

test('with a current sport, the same groups, that sport first within each (after followed teams)', () => {
  const b = ts.prepareSearchIndex(index);
  for (const sport of ['nba', 'nfl', 'wnba', 'mlb']) {
    for (const q of QUERIES) {
      const groups = ts.searchSite(b, q, FOLLOWED, sport);
      for (const g of groups) {
        const rank = g.items.map((i) => (i.followed ? 0 : i.e.s === sport ? 1 : 2));
        assert.deepEqual(rank, [...rank].sort((x, y) => x - y), `${sport} ${JSON.stringify(q)} ${g.label}`);
      }
      // The set of groups (kinds) is the landing one.
      assert.deepEqual(groups.map((g) => g.kind), ts.searchSite(b, q, FOLLOWED).map((g) => g.kind));
    }
  }
});

test('links and the index URL are from the site root', () => {
  assert.equal(ts.searchIndexUrl('/front-office'), '/front-office/search-index.json');
  assert.equal(ts.searchIndexUrl('/front-office/'), '/front-office/search-index.json');
  assert.equal(ts.searchResultHref({ u: 'nfl/teams/KC/' }, '/front-office'), '/front-office/nfl/teams/KC/');
});
