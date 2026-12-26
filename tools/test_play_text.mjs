// Tests for the play-wording library (shared-ui/live/flow/playText*.js) and the own-words check
// (tools/check_own_words.mjs), and the shared producer's site-text switch (producer.js).
// kailot-harris/NBA_analytics#589 and #590, front-office#505.
// Run: node --test tools/test_play_text.mjs
// Every row, name and sentence here is invented. No provider sentence appears in this file.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as pt from '../shared-ui/live/flow/playText.js';
import { findBetTermsInText } from '../scripts/predeploy_gate.mjs';
import { checkSport, coverage, main } from './check_own_words.mjs';
import { G, NBA, NFL, MLB } from './fixtures/play-text/cases.mjs';
import * as PC from './fixtures/play-text/producer-cases.mjs';
import * as producer from '../shared-ui/live/flow/producer.js';
import { archiveProblems } from '../shared-ui/live/flow/archive.js';
import { adapterProblems } from '../shared-ui/live/flow/contracts.js';
import { createHash } from 'node:crypto';

const HERE = dirname(fileURLToPath(import.meta.url));
const FLOW = join(HERE, '..', 'shared-ui/live/flow');
const EXPECTED = JSON.parse(readFileSync(join(HERE, 'fixtures/play-text/expected.json'), 'utf8'));
const CASES = [...NBA.map((p) => ['nba', p]), ...NFL.map((p) => ['nfl', p]), ...MLB.map((p) => ['mlb', p])];
const SENTINEL = 'Zebulon Quixote vaulted marmalade beyond Xanadu';

// ---------------------------------------------------------------- every template

test('every template case gives its reviewed sentence and tier', () => {
  assert.equal(CASES.length, EXPECTED.length, 'one expected line per case');
  CASES.forEach(([sport, play], i) => {
    const r = pt.describePlayResult(sport, play, G);
    assert.deepEqual([sport, r.tier, r.text], EXPECTED[i], `case ${i} (${sport} ${JSON.stringify(play.type)})`);
  });
});

test('WNBA uses the basketball table: same sentence as NBA for the same fields', () => {
  for (const p of NBA) {
    const { nba, ...rest } = p;
    assert.equal(pt.describePlay('wnba', { ...rest, wnba: nba }, G), pt.describePlay('nba', p, G));
  }
});

test('every sentence is past tense in form: capitalised, ends in a full stop or a closing bracket, no doubled spaces', () => {
  for (const [sport, play] of CASES) {
    const s = pt.describePlay(sport, play, G);
    assert.match(s, /^[A-Z]/, s);
    assert.match(s, /[.)]$/, s);
    assert.doesNotMatch(s, /\s{2}|\s[.,;]|\.\./, s);
  }
});

// ---------------------------------------------------------------- absent fields

test('absent fields: no sport block, no names, no side, no game still give a defined sentence', () => {
  const bare = (type) => ({ order: 0, period: 1, side: null, type, scoring: false, athleteIds: [] });
  assert.equal(pt.describePlay('nba', bare('Jump Shot')), 'A player missed a jumper.');
  assert.equal(pt.describePlay('nba', bare('Defensive Rebound')), 'The team took a team rebound.');
  assert.equal(pt.describePlay('nba', bare('Full Timeout')), 'A timeout was called.');
  assert.equal(pt.describePlay('nba', { ...bare('End Period'), period: undefined }), 'The period ended.');
  assert.equal(pt.describePlay('nfl', bare('Rush')), 'The ball carrier ran.');
  assert.equal(pt.describePlay('nfl', bare('Pass Reception')), 'The passer completed a pass to a receiver.');
  assert.equal(pt.describePlay('nfl', bare('Field Goal Good')), 'The kicker made a field goal.');
  assert.equal(pt.describePlay('nfl', bare('Penalty')), 'A penalty was called.');
  assert.equal(pt.describePlay('nfl', bare('Kickoff')), 'The kicker kicked off.');
  assert.equal(pt.describePlay('mlb', bare('single')), 'A batter singled.');
  assert.equal(pt.describePlay('mlb', bare('pickoff_1b')), 'A runner was picked off at first.');
  assert.equal(pt.describePlay('mlb', bare('field_out')), 'A batter was retired on a ball in play.');
  assert.equal(pt.describePlay('mlb', bare('')), 'Play logged.');
  assert.equal(pt.describePlay('nba', bare(undefined)), 'Play logged.');
});

test('null approved fields read as absent (the shorter sentence), never as a guess', () => {
  const shot = { order: 0, period: 1, side: 'home', type: 'Jump Shot', scoring: true, athleteIds: [], nba: { shooting: true, pointsAttempted: 3, athleteNames: ['Ada Quill'], distanceFt: null, reviewSide: null } };
  assert.equal(pt.describePlay('nba', shot, G), 'Ada Quill made a three.');
  const pass = { order: 0, period: 1, side: 'home', type: 'Pass Incompletion', scoring: false, athleteIds: [], nfl: { passDepth: null, passSide: null, kickResult: null, penalties: null, noPlay: null, reviewed: null, participants: [{ role: 'passer', name: 'Quinn Arc' }] } };
  assert.equal(pt.describePlay('nfl', pass, G), 'Quinn Arc threw incomplete.');
  const out = { order: 0, period: 1, side: 'away', type: 'strikeout', scoring: false, athleteIds: [], mlb: { strikeoutKind: null, battedBall: null, fielderPos: [], runsScored: null, reviewed: null, athleteNames: [null, null] } };
  assert.equal(pt.describePlay('mlb', out, G), 'A batter struck out.');
});

// ---------------------------------------------------------------- fail closed on values outside the tables

test('a value outside the approved tables throws PlayTextError (the caller fails that game)', () => {
  const bad = [
    ['nba', { type: 'Jump Shot', nba: { shooting: true, distanceFt: 95 } }, /distanceFt: 95/],
    ['nba', { type: 'Jump Shot', nba: { shooting: true, distanceFt: 20.5 } }, /distanceFt/],
    ['nba', { type: 'Challenge', nba: { reviewSide: 'bench' } }, /reviewSide/],
    ['nfl', { type: 'Pass Reception', nfl: { passDepth: 'medium' } }, /passDepth/],
    ['nfl', { type: 'Pass Reception', nfl: { passSide: 'up' } }, /passSide/],
    ['nfl', { type: 'Rush', nfl: { runGap: 'left_center' } }, /runGap/],
    ['nfl', { type: 'Punt', nfl: { kickYards: 100 } }, /kickYards/],
    ['nfl', { type: 'Punt', nfl: { kickResult: 'caught' } }, /kickResult/],
    ['nfl', { type: 'Rush', nfl: { kneel: 'yes' } }, /kneel/],
    ['nfl', { type: 'Penalty', nfl: { penalties: [{ foul: 'roughing_the_mascot', enforcement: 'spot', declined: false, offsetting: false }] } }, /foul/],
    ['nfl', { type: 'Penalty', nfl: { penalties: [{ foul: 'false_start', enforcement: 'spot', yards: 50, declined: false, offsetting: false }] } }, /yards: 50/],
    ['nfl', { type: 'Penalty', nfl: { penalties: [{ foul: 'false_start', enforcement: 'somewhere', declined: false, offsetting: false }] } }, /enforcement/],
    ['nfl', { type: 'Penalty', nfl: { penalties: [{ foul: 'false_start', enforcement: 'spot', offsetting: false }] } }, /declined/],
    ['nfl', { type: 'Penalty', nfl: { penalties: [{ foul: 'false_start', enforcement: 'spot', declined: false, offsetting: false, teamSide: 'both' }] } }, /teamSide/],
    ['nfl', { type: 'Penalty', nfl: { penalties: 'false_start' } }, /not an array/],
    ['mlb', { type: 'field_out', mlb: { battedBall: 'liner' } }, /battedBall/],
    ['mlb', { type: 'field_out', mlb: { fielderPos: ['rover'] } }, /fielderPos\.0/],
    ['mlb', { type: 'strikeout', mlb: { strikeoutKind: 'called' } }, /strikeoutKind/],
    ['mlb', { type: 'home_run', mlb: { runsScored: 5 } }, /runsScored: 5/],
    ['mlb', { type: 'single', mlb: { bases: 8 } }, /bases/],
    ['mlb', { type: 'single', mlb: { reviewed: 1 } }, /reviewed/],
  ];
  for (const [sport, play, re] of bad) {
    assert.throws(() => pt.describePlay(sport, play, G), (e) => e instanceof pt.PlayTextError && re.test(e.message), `${sport} ${JSON.stringify(play)}`);
  }
  assert.throws(() => pt.describePlay('nhl', {}, G), pt.PlayTextError);
  assert.throws(() => pt.describePlay('nba', null, G), pt.PlayTextError);
  // 'other' is the one tail-allowed foul value.
  assert.match(pt.describePlay('nfl', { type: 'Penalty', nfl: { penalties: [{ foul: 'other', enforcement: 'spot', yards: 5, declined: false, offsetting: false }] } }, G), /flagged for a foul, 5 yards|penalty was called for a foul, 5 yards/);
});

// ---------------------------------------------------------------- the structural rule

test('no template echoes its input text: adding a text value never changes the sentence', () => {
  for (const [sport, play] of CASES) {
    const without = pt.describePlay(sport, play, G);
    const withText = pt.describePlay(sport, { ...play, text: SENTINEL }, G);
    assert.equal(withText, without, `${sport} ${JSON.stringify(play.type)}`);
    for (const word of SENTINEL.split(' ')) assert.ok(!withText.includes(word), `${sport} ${JSON.stringify(play.type)} echoed "${word}"`);
  }
});

test('the templates receive rows with no text property, and no table reads one', () => {
  for (const f of ['playText.basketball.js', 'playText.nfl.js', 'playText.mlb.js']) {
    const src = readFileSync(join(FLOW, f), 'utf8');
    assert.doesNotMatch(src, /\.text\b|\[\s*['"`]text['"`]\s*\]|\{[^}]*\btext\b[^}]*\}\s*=/, `${f} reads a text property`);
  }
  const src = readFileSync(join(FLOW, 'playText.js'), 'utf8');
  assert.match(src, /const \{ text, \.\.\.row \} = play;/, 'describePlayResult removes text before the table runs');
  assert.match(src, /table\.describe\(sport, Object\.freeze\(row\)/, 'the table gets the row without text');
});

// ---------------------------------------------------------------- banned words

test('no template phrase or test sentence holds a banned word (aggregator gate 4 list)', () => {
  for (const sport of pt.PLAY_TEXT_SPORTS) {
    for (const phrase of pt.templatePhrases(sport)) assert.deepEqual(findBetTermsInText(phrase), [], `${sport}: ${phrase}`);
  }
  for (const [sport, play] of CASES) {
    const s = pt.describePlay(sport, play, G);
    assert.deepEqual(findBetTermsInText(s), [], s);
  }
  // The test itself can see a banned word.
  assert.ok(findBetTermsInText('the point spread').length > 0);
});

test('textVersion is 2 (basketball overtime wording, front-office#523)', () => {
  assert.equal(pt.PLAY_TEXT_VERSION, 2);
});

// ---------------------------------------------------------------- basketball overtime (front-office#523)

const endPeriod = (period) => ({ order: 0, period, side: null, type: 'End Period', scoring: false, athleteIds: [] });
// `periods` in an archive is the number of periods played, so it grows with every overtime.
const played = (n) => ({ ...G, periods: n });

test('overtime: regulation game words every period as a quarter', () => {
  for (const sport of ['nba', 'wnba']) {
    const words = ['first', 'second', 'third', 'fourth'];
    words.forEach((w, i) => assert.equal(pt.describePlay(sport, endPeriod(i + 1), played(4)), `The ${w} quarter ended.`));
  }
});

test('overtime: one, two and four overtimes are worded as overtimes, whatever periods says', () => {
  for (const sport of ['nba', 'wnba']) {
    assert.equal(pt.describePlay(sport, endPeriod(4), played(5)), 'The fourth quarter ended.');
    assert.equal(pt.describePlay(sport, endPeriod(5), played(5)), 'The first overtime ended.');
    assert.equal(pt.describePlay(sport, endPeriod(5), played(6)), 'The first overtime ended.');
    assert.equal(pt.describePlay(sport, endPeriod(6), played(6)), 'The second overtime ended.');
    assert.equal(pt.describePlay(sport, endPeriod(8), played(8)), 'The fourth overtime ended.');
  }
});

test('overtime: the wording does not need the game header', () => {
  assert.equal(pt.describePlay('wnba', endPeriod(5)), 'The first overtime ended.');
  assert.equal(pt.describePlay('nba', endPeriod(6), { ...G, periods: undefined }), 'The second overtime ended.');
  assert.equal(pt.describePlay('nba', endPeriod(5), { ...G, periods: '4' }), 'The first overtime ended.');
});

test('overtime: a missing or non-integer period gives the generic sentence', () => {
  for (const bad of [undefined, null, '5', 5.5, NaN, 0, -1]) {
    assert.equal(pt.describePlay('wnba', endPeriod(bad), played(5)), 'The period ended.', String(bad));
  }
});

// ---------------------------------------------------------------- own-words check

test('own-words: normalising strips names as whole words, numbers and punctuation', () => {
  assert.deepEqual(pt.normaliseWords('Two-minute warning.', ['MIN', 'Mina Lee']), ['two', 'minute', 'warning']);
  assert.deepEqual(pt.normaliseWords('Mina Lee made a 26-foot three.', ['Mina Lee']), ['made', 'a', 'foot', 'three']);
  assert.deepEqual(pt.normaliseWords('Zoë Ná scored', ['Zoe Na']), ['scored']);
});

test('own-words: equality fails, except a sentence that is one term of art', () => {
  const r = pt.ownWordsCheck('Ada Quill fell over the rope.', 'ADA QUILL fell over the rope!', ['Ada Quill']);
  assert.equal(r.pass, false);
  assert.equal(r.rule, 'equal');
  assert.equal(pt.ownWordsCheck('Two-minute warning.', 'Two minute warning', []).pass, true);
});

test('own-words: half or more of the site three-grams shared fails; under half passes', () => {
  // site words after stripping the name: dragged the heavy crate into the old barn (8 words, 6 three-grams)
  const site = 'Tom dragged the heavy crate into the old barn.';
  const three = pt.ownWordsCheck(site, 'dragged the heavy crate into a shed', ['Tom']);
  assert.equal(three.overlap, 3 / 6);
  assert.equal(three.pass, false);
  const two = pt.ownWordsCheck(site, 'dragged the heavy crate somewhere', ['Tom']);
  assert.equal(two.overlap, 2 / 6);
  assert.equal(two.pass, true);
});

test('own-words: a short site sentence is excused only for shared three-grams inside or holding a term of art', () => {
  // 4 words, 2 three-grams; "made free throw" holds the term "free throw".
  const termOnly = pt.ownWordsCheck('Ada Quill made free throw now.', 'Ada Quill made free throw later', ['Ada Quill']);
  assert.equal(termOnly.pass, true);
  const plain = pt.ownWordsCheck('Ada Quill ate the green apple.', 'Ada Quill ate the green pear', ['Ada Quill']);
  assert.equal(plain.pass, false);
});

test('own-words: no provider sentence means nothing to compare (counted apart by the tool)', () => {
  assert.equal(pt.ownWordsCheck('Ada Quill was ejected.', null, []).pass, true);
});

test('rowNames: athletes, participants, penalty names and both teams', () => {
  assert.deepEqual(pt.rowNames('nfl', { nfl: { participants: [{ name: 'Rio Dash' }, { name: null }], penalties: [{ name: 'Lee Line' }] } }, G),
    ['Rio Dash', 'Lee Line', 'Harbor Herons', 'HOM', 'Valley Vipers', 'AWY']);
});

// ---------------------------------------------------------------- the tool, on an invented store

const archive = (plays) => ({ schemaVersion: 1, sport: 'nba', gameId: '1', home: G.home, away: G.away, periods: 4, plays });
const shot = (text) => ({ order: 0, period: 1, side: 'home', type: 'Jump Shot', scoring: true, athleteIds: ['1'], text, nba: { shooting: true, pointsAttempted: 2, athleteNames: ['Ada Quill'] } });

function withStore(fn) {
  const dir = mkdtempSync(join(tmpdir(), 'play-text-'));
  try { return fn(dir); } finally { rmSync(dir, { recursive: true, force: true }); }
}
const put = (dir, rel, value) => {
  mkdirSync(dirname(join(dir, rel)), { recursive: true });
  writeFileSync(join(dir, rel), JSON.stringify(value));
};

test('tool: passes an invented store whose sentences differ, and counts every play', () => withStore((dir) => {
  put(dir, 'nba/flow-raw/1.json', archive([shot('Ada Quill sinks a long two from the elbow'), { ...shot(null), order: 1 }]));
  put(dir, 'nba/flow-raw/MANIFEST.json', { files: 1 });
  const r = checkSport(dir, 'nba');
  assert.equal(r.ok, true, JSON.stringify(r.failures));
  assert.equal(r.plays, 2);
  assert.equal(r.compared, 1);
  assert.equal(r.noReference, 1);
}));

test('tool: fails when a provider sentence matches the site sentence', () => withStore((dir) => {
  put(dir, 'nba/flow-raw/1.json', archive([shot('Ada Quill made a jumper.')]));
  const r = checkSport(dir, 'nba');
  assert.equal(r.ok, false);
  assert.equal(r.equal, 1);
}));

test('tool: fails closed with no store folder, no games, a missing or short site archive', () => withStore((dir) => {
  assert.equal(checkSport(dir, 'nba').ok, false, 'no folder');
  mkdirSync(join(dir, 'nba/flow-raw'), { recursive: true });
  assert.equal(checkSport(dir, 'nba').ok, false, 'no games');
  put(dir, 'nba/flow-raw/1.json', archive([shot('Ada Quill sinks a long two from the elbow')]));
  put(dir, 'site/nba/2.json', archive([]));
  const missing = checkSport(dir, 'nba', join(dir, 'site'));
  assert.equal(missing.ok, false);
  assert.deepEqual(missing.missingSite, ['1.json']);
  put(dir, 'site/nba/1.json', archive([]));
  const short = checkSport(dir, 'nba', join(dir, 'site'));
  assert.equal(short.ok, false);
  assert.deepEqual(short.playCountMismatch, ['1.json']);
  put(dir, 'site/nba/1.json', archive([{ ...shot(null), text: 'Ada Quill made a jumper.' }]));
  assert.equal(checkSport(dir, 'nba', join(dir, 'site')).ok, true);
}));

test('tool: a wording failure fails the sport and is counted, not skipped', () => withStore((dir) => {
  put(dir, 'nba/flow-raw/1.json', archive([{ ...shot('x'), nba: { shooting: true, distanceFt: 200, athleteNames: ['Ada Quill'] } }]));
  const r = checkSport(dir, 'nba');
  assert.equal(r.ok, false);
  assert.equal(r.wordingFailed, 1);
  assert.equal(r.compared + r.noReference + r.wordingFailed, r.plays);
}));

test('tool: coverage counts template, generic and failed plays', () => withStore((dir) => {
  put(dir, 'flow/1.json', archive([shot(null), { ...shot(null), type: 'Mystery', nba: {} }, { ...shot(null), nba: { shooting: true, distanceFt: -1 } }]));
  put(dir, 'flow/_state.json', {});
  const r = coverage(join(dir, 'flow'), 'nba');
  assert.equal(r.plays, 3);
  assert.equal(r.sentence, 1);
  assert.equal(r.generic, 1);
  assert.equal(r.failed, 1);
}));

test('own-words: 2 of 5 shared three-grams (0.4) passes; the threshold is 0.5, not lower', () => {
  // carried the heavy crate into the barn: 7 words, 5 three-grams, 2 shared.
  const r = pt.ownWordsCheck('Tom carried the heavy crate into the barn.', 'carried the heavy crate elsewhere', ['Tom']);
  assert.equal(r.overlap, 2 / 5);
  assert.equal(r.pass, true);
});

test('own-words: a site sentence of six or more words gets no term-of-art excuse', () => {
  // made a free throw late tonight: 6 words, 4 three-grams; 2 shared hold "free throw".
  const r = pt.ownWordsCheck('Ada Quill made a free throw late tonight.', 'Ada Quill made a free throw early', ['Ada Quill']);
  assert.equal(r.overlap, 2 / 4);
  assert.equal(r.pass, false);
});

test('own-words: a provider sentence of three or more words copied whole fails however it is padded', () => {
  const r = pt.ownWordsCheck('Ada Quill dashed past the guard and then scored easily inside today with great flair.', 'Ada Quill dashed past the guard', ['Ada Quill']);
  assert.ok(r.overlap < 0.5 || r.rule === 'contains');
  assert.equal(r.pass, false);
  assert.equal(r.rule, 'contains');
  // Two-word provider labels are type labels, not sentences: not caught by containment.
  assert.equal(pt.ownWordsCheck('Ada Quill was called for a loose ball foul in the paint.', 'Loose Ball', ['Ada Quill']).pass, true);
});

test('tool: a skipped game leaves the play sum open, and the guard names it', () => withStore((dir) => {
  put(dir, 'nba/flow-raw/1.json', archive([shot('Ada Quill sinks a long two from the elbow')]));
  mkdirSync(join(dir, 'site/nba'), { recursive: true });
  const r = checkSport(dir, 'nba', join(dir, 'site'));
  assert.equal(r.plays, 1);
  assert.ok(r.failures.some((f) => /!= plays \(1\)/.test(f.why)), JSON.stringify(r.failures));
}));

test('tool: no store folder still reports a mean; coverage of an empty folder exits 1', () => withStore((dir) => {
  assert.equal(checkSport(dir, 'nba').meanOverlap, 0);
  mkdirSync(join(dir, 'empty'));
  assert.equal(main(['--coverage', join(dir, 'empty'), '--sport', 'nba']), 1);
}));

test('nfl: reversed without reviewed throws', () => {
  const row = NFL.find((p) => p.nfl.reversed);
  assert.throws(() => pt.describePlay('nfl', { ...row, nfl: { ...row.nfl, reviewed: false } }, G), pt.PlayTextError);
});

test('banned words: no string literal in the wording sources uses a banned word', () => {
  const root = join(dirname(fileURLToPath(import.meta.url)), '../shared-ui/live/flow');
  for (const f of ['playText.js', 'playText.basketball.js', 'playText.nfl.js', 'playText.mlb.js']) {
    const src = readFileSync(join(root, f), 'utf8');
    const lits = src.match(/'(?:[^'\\\n]|\\.)*'|`(?:[^`\\]|\\.)*`|"(?:[^"\\\n]|\\.)*"/g) || [];
    for (const l of lits) assert.deepEqual(findBetTermsInText(l), [], `${f}: ${l}`);
  }
});

test('mlb: a null inside fielderPos throws', () => {
  const row = MLB.find((p) => Array.isArray(p.mlb && p.mlb.fielderPos) && p.mlb.fielderPos.length);
  assert.throws(() => pt.describePlay('mlb', { ...row, mlb: { ...row.mlb, fielderPos: [...row.mlb.fielderPos, null] } }, G), pt.PlayTextError);
});

const nflRow = (type, participants, extra = {}) => ({ order: 1, period: 1, side: 'home', type, scoring: false, athleteIds: [], ...extra,
  nfl: { down: 2, distance: 7, ballOn: 'HOM 31', yards: 8, penalty: false, participants: participants.map(([name, role, side = 'home'], i) => ({ athleteId: String(i + 1), role, name, side })) } });

test('nfl: the interceptor is the returner first, then the pass defender', () => {
  const s = pt.describePlay('nfl', nflRow('Pass Interception Return', [['Quinn Arc', 'passer'], ['Dee Fend', 'passDefender', 'away'], ['Ian Pick', 'returner', 'away']]), G);
  assert.match(s, /intercepted by Ian Pick/);
});

test('nfl: the extra point is credited only to a same-side PAT scorer who kicks elsewhere in the game', () => {
  const base = [['Quinn Arc', 'passer'], ['Rex Lane', 'receiver'], ['Rex Lane', 'scorer']];
  const GK = { ...G, plays: [nflRow('Kickoff', [['Pete Kick', 'kicker']])] };
  assert.match(pt.describePlay('nfl', nflRow('Passing Touchdown', [...base, ['Pete Kick', 'patScorer']]), GK), /Pete Kick kicked the extra point try/);
  // A failed two-point runner held in patScorer never kicks in the game: nothing is said about the try.
  assert.doesNotMatch(pt.describePlay('nfl', nflRow('Passing Touchdown', [...base, ['Rio Dash', 'patScorer']]), GK), /extra point/);
  // Without the game's plays the kick cannot be shown, so nothing is said.
  assert.doesNotMatch(pt.describePlay('nfl', nflRow('Passing Touchdown', [...base, ['Pete Kick', 'patScorer']]), G), /extra point/);
  // A defender in patScorer (blocked try) is on the other side.
  const GB = { ...G, plays: [nflRow('Kickoff', [['Bo Block', 'kicker', 'away']])] };
  assert.doesNotMatch(pt.describePlay('nfl', nflRow('Passing Touchdown', [...base, ['Bo Block', 'patScorer', 'away']]), GB), /extra point/);
  // A punt blocker on a blocked-punt touchdown does not drop a good extra point.
  const s = pt.describePlay('nfl', nflRow('Blocked Punt Touchdown', [['Pat Boot', 'punter'], ['Bo Block', 'blocker', 'away'], ['Sky Score', 'scorer', 'away'], ['Kim Foot', 'patScorer', 'away']]), { ...G, plays: [nflRow('Kickoff', [['Kim Foot', 'kicker', 'away']])] });
  assert.match(s, /Kim Foot kicked the extra point try/);
});

test('nfl: a return touchdown marked not scoring states no touchdown; a scoring kickoff with a scorer states one', () => {
  assert.doesNotMatch(pt.describePlay('nfl', nflRow('Kickoff Return Touchdown', [['Kip Toe', 'kicker'], ['Ray Run', 'returner', 'away']], { scoring: false }), G), /touchdown/);
  assert.match(pt.describePlay('nfl', nflRow('Kickoff', [['Kip Toe', 'kicker'], ['Sky Score', 'scorer']], { scoring: true }), G), /Sky Score scored a touchdown on the play/);
  assert.doesNotMatch(pt.describePlay('nfl', nflRow('Kickoff', [['Kip Toe', 'kicker']], { scoring: true }), G), /touchdown/);
});

test('own-words: caught stealing with the runner named passes against an invented provider label', () => {
  const site = pt.describePlay('mlb', { ...MLB.find((p) => /^caught_stealing_home$/.test(p.type)) }, G);
  assert.equal(pt.ownWordsCheck(site, 'Ada Quill caught stealing home', ['Ada Quill']).pass, true);
});

test('nfl: a scoring fumble recovery with a scorer states the touchdown', () => {
  const s = pt.describePlay('nfl', nflRow('Fumble Recovery (Own)', [['Rio Dash', 'fumbler'], ['Rex Lane', 'recoverer'], ['Rex Lane', 'scorer']], { scoring: true }), G);
  assert.match(s, /Rex Lane scored a touchdown on the play/);
  assert.doesNotMatch(pt.describePlay('nfl', nflRow('Fumble Recovery (Own)', [['Rio Dash', 'fumbler']], { scoring: true }), G), /touchdown/);
});

test('nfl: the defensive two-point try names the scorer before the returner', () => {
  const s = pt.describePlay('nfl', nflRow('Defensive 2pt Conversion', [['Ray Run', 'returner', 'away'], ['Sky Score', 'scorer', 'away']]), G);
  assert.match(pt.describePlay('nfl', nflRow('Defensive 2pt Conversion', [['Ray Run', 'returner', 'away']]), G), /^Ray Run/);
  assert.match(s, /^Sky Score/);
});

test('article: "an" before 8, 11, 18 and 80-89', () => {
  for (const w of ['8-yard', '11-yard', '18-yard', '80-yard', '86-yard', 'end']) assert.equal(pt.article(w), `an ${w}`);
  for (const w of ['1-yard', '7-yard', '10-yard', '12-yard', '110-yard', '19-yard', '28-yard', 'field']) assert.equal(pt.article(w), `a ${w}`);
});

test('types: PlayTextGame carries plays, documented as the whole archive', () => {
  const dts = readFileSync(join(dirname(fileURLToPath(import.meta.url)), '../shared-ui/live/flow/playText.d.ts'), 'utf8');
  const block = dts.slice(dts.indexOf('export interface PlayTextGame'), dts.indexOf('}\n', dts.indexOf('export interface PlayTextGame')));
  assert.match(block, /plays\?: object\[\]/);
  assert.match(dts, /Pass the whole archive/);
});

// ---------------------------------------------------------------- the producer (NBA_analytics#590)
// The switch-off hashes were taken from the producer on origin/main before #590 (commit 2fef52bd):
// the same inputs must still give byte-identical output.

const OFF_SHA256 = {
  'mlb fixture, with wpInputs': [true, 'bf215a4abb20222208a10b363f7d473b7b8dc5e0820c51ba17d888ed07a74781'],
  'mlb fixture, no wpInputs': [true, '61775f9ce493dad396f1b1703d173ebbc1419fcca0618016d84e14d812765f7f'],
  'invented nfl, text set, margin inputs': [true, 'ea1a3ddf33172da1b883dbf7dd02c3182fbbeaff5150cf01e508261342436ad9'],
  'invented nfl, no text, no wpInputs': [false, '32211afef64ea331f94b727024837b110e3902d327f5cbb2c5be98751c0e9d73'],
};
const sha = (v) => createHash('sha256').update(JSON.stringify(v)).digest('hex');
const sportOf = (label) => (label.startsWith('mlb') ? 'mlb' : 'nfl');
const nflOn = () => ({ ...PC.nflRows(), providerText: [...PC.NFL_PROVIDER] });
const memStore = () => {
  const files = new Map(), raw = new Map(), order = [];
  return {
    files, raw, order, state: null,
    readState() { return this.state; }, writeState(s) { this.state = s; }, listArchives: () => [...files.values()], hasArchive: (id) => files.has(id),
    writeArchive(id, a) { order.push(`archive ${id}`); files.set(id, a); },
    writeProviderRows(id, r) { order.push(`raw ${id}`); raw.set(id, r); },
  };
};
const listFeed = (rows) => ({ 'list/2026-10-04': [{ gameId: 'inv-1', startTime: '2026-10-04T17:00:00Z', final: true, calledOff: false, otPeriods: 0 }], rows });
const producerAdapter = (feed, extra = {}) => ({
  ...PC.toyAdapter('nfl', extra), regulationPeriods: 4, scheduleDate: (iso) => iso.slice(0, 10),
  listGames: async (d, f) => ({ ok: true, games: await f(`list/${d}`) }),
  buildArchive: async () => ({ ok: true, rows: structuredClone(feed.rows) }), wpInputsFor: () => null,
});
const runOnce = (adapter, store, extra = {}) => producer.runProducer({ adapter, model: PC.toyModel(), store, now: new Date('2026-10-05T04:00:00Z'), dates: ['2026-10-04'], fetchJson: async (u) => listFeed(null)[u], delayMs: 0, sleep: async () => {}, ...extra });

test('producer, switch off (default, false or any non-true value): output is byte-identical to before #590', () => {
  for (const siteText of [undefined, false, 'yes', 1]) {
    for (const [label, rows, wp, mv] of PC.offCases()) {
      const extra = siteText === undefined ? {} : { siteText };
      const r = producer.assembleArchive(structuredClone(rows), wp, PC.toyAdapter(sportOf(label), extra), PC.toyModel(mv));
      assert.deepEqual([r.ok, sha(r)], OFF_SHA256[label], `${label}, siteText ${JSON.stringify(siteText)}`);
      if (r.ok) assert.equal('textVersion' in r.archive, false);
    }
  }
  const r = producer.assembleArchive(nflOn(), null, PC.toyAdapter('nfl'), PC.toyModel());
  assert.deepEqual(r, { ok: false, error: 'rows carry providerText but the adapter has siteText off' });
});

test('producer, switch on: site text from the fields with the whole game, textVersion, contract and own-words pass', () => {
  const r = producer.assembleArchive(nflOn(), { margin: 3, sigma: 13 }, PC.toyAdapter('nfl', { siteText: true }), PC.toyModel());
  assert.equal(r.ok, true, r.error);
  const a = r.archive;
  assert.deepEqual(archiveProblems(a), []);
  assert.equal(a.textVersion, pt.PLAY_TEXT_VERSION);
  assert.deepEqual(Object.keys(a).slice(5, 8), ['generatedAt', 'textVersion', 'status']);
  a.plays.forEach((p, i) => assert.equal(p.text, pt.describePlay('nfl', p, a), `play ${i}`));
  assert.match(a.plays[3].text, /Pete Kick kicked the extra point try/, 'the wording saw the whole game (the kick on play 0)');
  const json = JSON.stringify(a);
  for (const s of PC.NFL_PROVIDER) assert.equal(json.includes(s), false, 'no provider sentence in the archive');
  assert.deepEqual(r.providerRows.plays.map((p) => p.text), PC.NFL_PROVIDER);
  assert.equal('textVersion' in r.providerRows, false);
  assert.deepEqual(r.providerRows.plays.map(({ text, ...p }) => p), a.plays.map(({ text, ...p }) => p));
  // Without provider sentences there is nothing for the private store.
  const bare = producer.assembleArchive(PC.nflRows(), null, PC.toyAdapter('nfl', { siteText: true }), PC.toyModel());
  assert.equal(bare.ok, true);
  assert.equal(bare.providerRows, null);
});

test('producer, switch on: the shared MLB fixture passes the contract and the own-words check (check_own_words layout)', () => {
  const m = PC.mlbFixture();
  const providerText = m.rows.plays.map((p) => p.text);
  const rows = { ...m.rows, providerText, plays: m.rows.plays.map(({ text, ...p }) => p) };
  const r = producer.assembleArchive(rows, m.wpInputs, PC.toyAdapter('mlb', { siteText: true }), PC.toyModel(m.modelVersion));
  assert.equal(r.ok, true, r.error);
  assert.deepEqual(archiveProblems(r.archive), []);
  assert.equal(r.archive.plays.length, 74);
  const dir = mkdtempSync(join(tmpdir(), 'pt590-'));
  try {
    mkdirSync(join(dir, 'store/mlb/flow-raw'), { recursive: true });
    mkdirSync(join(dir, 'site/mlb'), { recursive: true });
    writeFileSync(join(dir, 'store/mlb/flow-raw', `${m.rows.gameId}.json`), JSON.stringify(r.providerRows));
    writeFileSync(join(dir, 'site/mlb', `${m.rows.gameId}.json`), JSON.stringify(r.archive));
    const res = checkSport(join(dir, 'store'), 'mlb', join(dir, 'site'));
    assert.equal(res.ok, true, JSON.stringify(res.failures.map((f) => [f.at, f.why])));
    assert.equal(res.compared + res.noReference, 74);
    assert.ok(res.compared > 0);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('producer, switch on: fails closed, and errors carry no sentence', () => {
  const on = PC.toyAdapter('nfl', { siteText: true });
  const err = (rows) => producer.assembleArchive(rows, null, on, PC.toyModel());
  const withText = nflOn();
  withText.plays[1] = { ...withText.plays[1], text: SENTINEL };
  assert.match(err(withText).error, /^play 1: the adapter put a provider sentence in the row/);
  assert.match(err({ ...nflOn(), providerText: PC.NFL_PROVIDER.slice(1) }).error, /^providerText: not a list of 4 entries/);
  assert.match(err({ ...nflOn(), providerText: [null, 7, null, null] }).error, /^providerText\.1: not a string or null/);
  const site2 = producer.assembleArchive(PC.nflRows(), null, on, PC.toyModel()).archive.plays[2].text;
  const copied = err({ ...PC.nflRows(), providerText: [null, null, site2, null] });
  assert.deepEqual(copied, { ok: false, error: 'play 2: failed the own-words check (rule equal)' });
  const badField = PC.nflRows();
  badField.plays[2].nfl.passDepth = SENTINEL;
  const e = err(badField).error;
  assert.equal(e, 'play 2: wording failed at nfl.passDepth');
  for (const r of [err(withText), err(badField), copied]) assert.equal(JSON.stringify(r).includes(SENTINEL), false);
  assert.equal(JSON.stringify(copied).includes(site2), false);
});

test('producer run, switch on: provider rows reach the private store before the archive; no writer or a failing writer archives nothing', async () => {
  const feed = listFeed(nflOn());
  const store = memStore();
  const s = await runOnce(producerAdapter(feed, { siteText: true }), store, { fetchJson: async (u) => feed[u] });
  assert.deepEqual(s.errors, []);
  assert.deepEqual(store.order, ['raw inv-1', 'archive inv-1']);
  assert.deepEqual(store.raw.get('inv-1').plays.map((p) => p.text), PC.NFL_PROVIDER);
  assert.equal(store.files.get('inv-1').textVersion, pt.PLAY_TEXT_VERSION);

  const noWriter = memStore();
  delete noWriter.writeProviderRows;
  const s2 = await runOnce(producerAdapter(feed, { siteText: true }), noWriter, { fetchJson: async (u) => feed[u] });
  assert.deepEqual(s2.errors, ['game inv-1: siteText is on but the store has no private store writer']);
  assert.equal(noWriter.files.size, 0);
  assert.equal(noWriter.state.games['inv-1'].status, 'pending');

  const failing = memStore();
  failing.writeProviderRows = () => { throw new Error(`ENOENT: no such file or directory, open '${SENTINEL}'`); };
  const s3 = await runOnce(producerAdapter(feed, { siteText: true }), failing, { fetchJson: async (u) => feed[u] });
  assert.deepEqual(s3.errors, ['game inv-1: could not write the private store']);
  assert.equal(failing.files.size, 0);

  const dry = memStore();
  const s4 = await runOnce(producerAdapter(feed, { siteText: true }), dry, { fetchJson: async (u) => feed[u], dryRun: true });
  assert.deepEqual([s4.errors, s4.written, dry.raw.size, dry.files.size], [[], ['inv-1'], 0, 0]);

  // Switch off: the store's writer is never called, as before #590.
  const offFeed = listFeed({ ...PC.nflRows(), plays: PC.nflRows().plays.map((p, i) => ({ ...p, text: PC.NFL_PROVIDER[i] })) });
  const off = memStore();
  const s5 = await runOnce(producerAdapter(offFeed), off, { fetchJson: async (u) => offFeed[u] });
  assert.deepEqual([s5.errors, off.order], [[], ['archive inv-1']]);
});

test('contract: textVersion and the adapter switch are checked', () => {
  const a = producer.assembleArchive(PC.nflRows(), null, PC.toyAdapter('nfl', { siteText: true }), PC.toyModel()).archive;
  for (const bad of [0, 1.5, '1', null]) assert.match(archiveProblems({ ...a, textVersion: bad }).join(), /textVersion: not a whole number >= 1/);
  const { textVersion, ...noVersion } = a;
  assert.deepEqual(archiveProblems(noVersion), []);
  assert.match(adapterProblems({ sport: 'nfl', regulationPeriods: 4, siteText: 'yes' }, []).join(), /adapter\.siteText: not true or false/);
  assert.deepEqual(adapterProblems({ sport: 'nfl', regulationPeriods: 4, siteText: true }, []), []);
});

test('types: the stale PlayTextGame comment is gone and the extra-point rule names the kicker role', () => {
  const dts = readFileSync(join(FLOW, 'playText.d.ts'), 'utf8');
  assert.doesNotMatch(dts, /The archive header fields the wording reads/);
  assert.doesNotMatch(dts, /kicks elsewhere in the game/);
  assert.match(dts, /`kicker` role on some row of the same game/);
});
