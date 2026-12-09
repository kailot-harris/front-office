// Tests for tools/check_sport_nav_sync.mjs (front-office#281).
//   node --test tools/test_check_sport_nav_sync.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { checkSport, extractCard, extractConfigHubs, extractHubOrder, stripComments } from './check_sport_nav_sync.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const html = readFileSync(join(root, 'index.html'), 'utf8');

// A synced, hub-based mirror (shape of NBA_analytics#419).
const NAV_ORDER = `export const HUB_ORDER: readonly { readonly id: HubId; readonly label: string }[] = [
  { id: 'today', label: 'Today' },
  { id: 'standings-playoffs', label: 'Standings & Playoffs' },
  { id: 'players', label: 'Players' },
  { id: 'roster-payroll', label: 'Roster & Payroll' },
  { id: 'model', label: 'Model' },
];
`;
const CONFIG = `  hubs: [
    hub('today', 'matchups', [
      { label: 'Matchups', href: '/matchups' },
      { label: 'Live wall', href: '/live-wall' },
    ]),
    hub('standings-playoffs', 'standings', [
      { label: 'Standings', href: '/', matches: ['/methodology'] },
    ]),
    hub('players', 'players', [{ label: 'Ratings', href: '/players' }]),
    hub('roster-payroll', 'cap', [{ label: 'Payroll & Cap', href: '/cap-sheet' }]),
    hub('model', 'diagnostics', [{ label: 'Diagnostics', href: '/diagnostics' }]),
  ],`;
const hubMirror = (over = {}) => (rel) => {
  const files = { 'web/lib/navOrder.ts': NAV_ORDER, 'web/lib/foSportConfig.ts': CONFIG, ...over };
  return files[rel.replace(/\\/g, '/').replace(/^\w+\//, '')] ?? null;
};

test('every card is the sport home plus five hubs, at most 7 links', () => {
  for (const sport of ['nfl', 'nba', 'wnba', 'mlb']) {
    const card = extractCard(html, sport);
    assert.ok(card, sport);
    assert.deepEqual(card.homeHrefs, ['/']);
    assert.deepEqual(card.hubs.map((h) => h.hub), ['today', 'standings-playoffs', 'players', 'roster-payroll', 'model']);
    assert.ok(card.links <= 7);
  }
});

test('parses HUB_ORDER and foSportConfig hubs', () => {
  assert.equal(extractHubOrder(NAV_ORDER).length, 5);
  assert.equal(extractHubOrder('export const NAV_GROUPS = [];'), null);
  assert.deepEqual(extractConfigHubs(CONFIG).map((h) => h.firstHref), ['/matchups', '/', '/players', '/cap-sheet', '/diagnostics']);
  assert.deepEqual(extractConfigHubs('hubs: [],'), []);
});

test('a comment inside a hub tab list does not hide that hub (NBA_analytics#429)', () => {
  const commented = CONFIG.replace(
    "hub('standings-playoffs', 'standings', [\n",
    "hub('standings-playoffs', 'standings', [\n      // NBA has no separate team list: /teams redirects to the standings table\n      /* block comment */\n",
  ).replace("{ label: 'Ratings', href: '/players' }", "/* first */ { label: 'Ratings', href: '/players' } // trailing");
  assert.notEqual(commented, CONFIG);
  assert.deepEqual(extractConfigHubs(commented).map((h) => h.id), ['today', 'standings-playoffs', 'players', 'roster-payroll', 'model']);
  assert.deepEqual(extractConfigHubs(commented).map((h) => h.firstHref), ['/matchups', '/', '/players', '/cap-sheet', '/diagnostics']);
  for (const sport of ['nfl', 'nba', 'wnba', 'mlb']) {
    assert.deepEqual(checkSport(sport, html, hubMirror({ 'web/lib/foSportConfig.ts': commented })).failures, [], sport);
  }
});

test('stripping comments keeps hrefs that contain //', () => {
  assert.equal(stripComments("{ href: '//x' } // c\n/* b */ \"https://y\""), "{ href: '//x' } \n \"https://y\"");
});

test('passes against a synced hub mirror', () => {
  for (const sport of ['nfl', 'nba', 'wnba', 'mlb']) {
    assert.deepEqual(checkSport(sport, html, hubMirror()).failures, [], sport);
  }
});

test('fails when a hub first tab moves', () => {
  const moved = CONFIG.replace("{ label: 'Ratings', href: '/players' }", "{ label: 'DNA', href: '/player-dna' }");
  const { failures } = checkSport('nba', html, hubMirror({ 'web/lib/foSportConfig.ts': moved }));
  assert.match(failures.join('\n'), /hub players links to '\/players' but its first tab .* is '\/player-dna'/);
});

test('fails when the card order, labels or extra links drift', () => {
  const swapped = html.replace(/(<ul[^>]*id="hubs-nfl"[^>]*>\s*)(<li>[\s\S]*?<\/li>)(\s*)(<li>[\s\S]*?<\/li>)/, '$1$4$3$2');
  assert.match(checkSport('nfl', swapped, hubMirror()).failures.join('\n'), /in that order/);
  const renamed = html.replace('data-hub="model">', 'data-hub="model">The ');
  assert.match(checkSport('nfl', renamed, hubMirror()).failures.join('\n'), /hub model is labelled 'The Model'/);
  const noHome = html.replace('<a class="card-header" href="mlb/">', '<a class="card-header" href="mlb/matchups/">');
  assert.match(checkSport('mlb', noHome, hubMirror()).failures.join('\n'), /sport home/);
});

test('fails when a mirror HUB_ORDER differs from the shared list', () => {
  const other = NAV_ORDER.replace("label: 'Model'", "label: 'Models'");
  assert.match(checkSport('wnba', html, hubMirror({ 'web/lib/navOrder.ts': other })).failures.join('\n'), /HUB_ORDER differs/);
});

test('a pre-hub mirror is checked against its sidebar pages', () => {
  const sidebar = `const NAV = [\n  { href: '/matchups',\n    label: 'Matchups' },\n  { href: '/',\n    label: 'Season Standings' },\n  { href: '/players',\n    label: 'Players' },\n  { href: '/cap-sheet',\n    label: 'Payroll & Cap' },\n];\n`;
  const read = (rel) => (rel.replace(/\\/g, '/').endsWith('Sidebar.tsx') ? sidebar : rel.endsWith('navOrder.ts') ? 'NAV_GROUPS' : null);
  const { failures, notes } = checkSport('nfl', html, read);
  assert.deepEqual(failures, ["[nfl] hub model links to '/diagnostics', which is not a page in nfl/web/components/Sidebar.tsx"]);
  assert.match(notes[0], /predates hubs/);
});
