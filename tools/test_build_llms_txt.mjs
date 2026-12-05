import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  BASE_URL, buildLlmsTxt, normalizeManifest, findBetTermsInLlmsTxt, parsePageMeta,
  decodeEntities, readSportPages, findDynamicRoutes,
} from './build_llms_txt.mjs';

const page = (title, description, extra = '') =>
  `<html><head><title>${title}</title><meta name="description" content="${description}"/>${extra}</head><body></body></html>`;

const HOME_DESC = 'Season simulations for all 30 teams.';

// A fake assembled site plus a fake Next app dir, in a temp folder.
function fixture() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'llms-'));
  const site = path.join(root, 'site');
  const app = path.join(root, 'app');
  const put = (rel, html) => {
    const dir = path.join(site, 'nba', ...rel.split('/').filter(Boolean));
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, 'index.html'), html);
  };
  put('', page('Season Projections &amp; Standings', HOME_DESC));
  put('cap-sheet', page('Payroll | NBA Front Office', 'Cap sheet and tax lines.'));
  put('clutch', page('Clutch | NBA Front Office', 'Late-game performance.'));
  put('clutch/methodology', page('Clutch Methodology | NBA Analytics | NBA Front Office', 'How the clutch window is defined.'));
  put('rotations', page('Rotations | NBA Front Office', 'Team rotations.'));
  put('rotations/methodology', page('Rotation Methodology | NBA Front Office', 'How rotations are built.'));
  put('rotations/atl', page('Atlanta Hawks Rotations | NBA Front Office', 'Rotation analysis for the Atlanta Hawks.'));
  put('rotations/bos', page('Boston Celtics Rotations | NBA Front Office', 'Rotation analysis for the Boston Celtics.'));
  put('teams', page('Team Standings | NBA Front Office', HOME_DESC)); // inherits the layout description
  put('coaching', page('Coaching has moved | NBA Front Office', HOME_DESC, '<meta name="robots" content="noindex, follow"/>'));
  fs.mkdirSync(path.join(site, 'nba', '_next', 'x'), { recursive: true });
  fs.writeFileSync(path.join(site, 'nba', '_next', 'x', 'index.html'), page('bundle', 'no'));
  for (const d of ['rotations/[team]', 'rotations/methodology', 'clutch/methodology']) {
    fs.mkdirSync(path.join(app, ...d.split('/')), { recursive: true });
    fs.writeFileSync(path.join(app, ...d.split('/'), 'page.tsx'), '');
  }
  return { site, app };
}

const SWITCHER = {
  sports: {
    nba: { label: 'NBA', pages: { '/': 'Season Standings', '/cap-sheet': 'Payroll & Cap', '/clutch': 'True Clutch Index', '/rotations': 'Rotations', '/shots': 'Shot Charts' } },
  },
};

const MANIFEST = {
  generated_at: '2026-12-05T05:26:19Z',
  schedule_through_date: '2026-12-01',
  datasets: {
    'cba_cap_sheet.json': { description: 'Team payroll and cap sheet', coverage_note: 'Content carries no game date.', generated_at: '2026-12-05T05:21:57Z', lifecycle: 'live' },
    'player_leaders.json': { generated_at: '2026-12-04T00:00:00Z', through_date: '2026-12-01', lifecycle: 'live' },
    'rotations/index.json': { generated_at: '2026-12-03T00:00:00Z', lifecycle: 'live' },
    'rotations/atl_cards.json': { description: 'Per-team rotation files', generated_at: '2026-12-05T00:00:00Z', through_date: '2026-12-01', lifecycle: 'live' },
    'rotations/bos_cards.json': { generated_at: '2026-12-04T00:00:00Z', lifecycle: 'live' },
  },
};

test('decodeEntities and parsePageMeta read titles, descriptions and noindex', () => {
  assert.equal(decodeEntities('A &amp; B &#x27;c&#39; &middot;'), "A & B 'c' ·");
  const m = parsePageMeta(page('Clutch Methodology | NBA Analytics | NBA Front Office', 'Q&amp;A', '<meta name="robots" content="noindex, follow"/>'));
  assert.deepEqual(m, { title: 'Clutch Methodology', description: 'Q&A', noindex: true });
  assert.equal(parsePageMeta('<title>x</title>').description, '');
});

test('findDynamicRoutes finds [param] folders that have a page', () => {
  const { app } = fixture();
  assert.deepEqual(findDynamicRoutes(app), [{ prefix: 'rotations', param: 'team' }]);
});

test('normalizeManifest handles both manifest shapes', () => {
  assert.deepEqual(normalizeManifest({ datasets: [{ file: 'a.json' }, { nofile: 1 }] }).map((d) => d.file), ['a.json']);
  assert.deepEqual(normalizeManifest(MANIFEST).length, 5);
  assert.deepEqual(normalizeManifest(null), []);
});

test('pages come from the built site, with sub-pages nested and dynamic routes counted', () => {
  const { site, app } = fixture();
  const { text, warnings } = buildLlmsTxt(SWITCHER, { nba: { manifest: MANIFEST, ...readSportPages(site, 'nba', app) } });
  assert.ok(text.includes(`- [Season Standings](${BASE_URL}/nba/): ${HOME_DESC}`));
  assert.ok(text.includes(`- [Payroll & Cap](${BASE_URL}/nba/cap-sheet/): Cap sheet and tax lines.`));
  assert.ok(text.includes(`  - [Clutch Methodology](${BASE_URL}/nba/clutch/methodology/): How the clutch window is defined.`));
  assert.ok(text.includes(`  - [Rotation Methodology](${BASE_URL}/nba/rotations/methodology/): How rotations are built.`), 'static sibling of [team] listed on its own');
  assert.ok(text.includes(`  - 2 pages at ${BASE_URL}/nba/rotations/<team>/, one per team; for example [Atlanta Hawks Rotations](${BASE_URL}/nba/rotations/atl/)`));
  assert.ok(!text.includes('rotations/bos/'), 'dynamic pages are not listed one by one');
  assert.ok(text.includes(`Other NBA pages:\n\n- [Team Standings](${BASE_URL}/nba/teams/)\n`), 'inherited layout description is dropped');
  assert.ok(!text.includes('coaching'), 'redirect stubs (noindex) are skipped');
  assert.ok(!text.includes('_next'));
  assert.ok(warnings.includes('nba: sidebar page /shots is not in the built site'));
  assert.ok(warnings.includes('nba: /teams has no page description of its own'));
});

test('data descriptions come from the manifest; subfolders collapse to one line', () => {
  const { site, app } = fixture();
  const { text, warnings } = buildLlmsTxt(SWITCHER, { nba: { manifest: MANIFEST, ...readSportPages(site, 'nba', app) } });
  assert.ok(text.includes(`- [cba_cap_sheet.json](${BASE_URL}/nba/data/cba_cap_sheet.json): Team payroll and cap sheet. (updated 2026-12-05; live)`));
  assert.ok(text.includes(`- [player_leaders.json](${BASE_URL}/nba/data/player_leaders.json): (updated 2026-12-04; data through 2026-12-01; live)`));
  assert.ok(text.includes(`- [rotations/](${BASE_URL}/nba/data/rotations/index.json): 3 files; start from rotations/index.json. Per-team rotation files. (updated 2026-12-05; data through 2026-12-01; live)`));
  assert.ok(!text.includes('atl_cards'), 'subfolder files are not listed one by one');
  assert.ok(text.includes('(manifest updated 2026-12-05; games through 2026-12-01)'));
  assert.ok(warnings.includes('nba: data file player_leaders.json has no description in data_manifest.json'));
  assert.ok(!warnings.some((w) => w.includes('rotations/')), 'folder has a description');
});

test('a sport with no manifest says so instead of listing nothing', () => {
  const { text } = buildLlmsTxt(SWITCHER, { nba: { manifest: null, pages: [], dynamic: [] } });
  assert.ok(text.includes('### NBA data\n\n- No data manifest was published'));
});

test('betting-term check flags prose but ignores URLs', () => {
  assert.deepEqual(findBetTermsInLlmsTxt('- [x](https://e.com/betting/x.json): fine text'), []);
  const hits = findBetTermsInLlmsTxt('ok\n- a parlay line');
  assert.equal(hits.length, 1);
  assert.equal(hits[0].line, 2);
  assert.deepEqual(hits[0].terms, ['parlay']);
});
