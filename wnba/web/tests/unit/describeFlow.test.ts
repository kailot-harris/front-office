/* eslint-disable @typescript-eslint/no-explicit-any -- the script under test is untyped ESM */
// Tests for scripts/describe-flow.mjs (WNBA_analytics#417). Every name, id and sentence below is
// invented for the test; no provider sentence is used.
import { describe, expect, it, vi } from 'vitest';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createHash } from 'node:crypto';
import * as dfModule from '../../scripts/describe-flow.mjs';
// plain ESM script without types: treat its exports loosely
const df: any = dfModule;

const play = (order: number, over: Record<string, unknown> = {}, block: Record<string, unknown> = {}) => ({
  order, period: 1, clockSec: 600 - order, wallclock: null, homeScore: 0, awayScore: 0, side: 'home',
  type: 'Jump Shot', text: 'PROVIDER', scoring: false, athleteIds: ['11'], homeWp: 0.5,
  wnba: { points: 0, shooting: true, pointsAttempted: 2, athleteNames: ['Alpha Tester'], athleteSides: ['home'], ...block },
  ...over,
});
const game = (plays: unknown[]) => ({
  schemaVersion: 1, sport: 'wnba', gameId: '900001', season: 2026, date: '2026-06-01', generatedAt: '2026-12-10T00:00:00.000Z',
  status: 'final', home: { id: '1', abbr: 'AAA', name: 'Alpha Team', score: 1 }, away: { id: '2', abbr: 'BBB', name: 'Beta Team', score: 0 },
  periods: 4, wpInputs: { margin: 0, sigma: 1 }, plays,
});
const withText = (a: any, texts: string[]) => ({ ...a, plays: a.plays.map((p: any, i: number) => ({ ...p, text: texts[i] })) });

describe('lifting', () => {
  it('lifts the distance from a shot sentence and nothing from other rows', () => {
    expect(df.liftFields(play(0), 'zz 25-foot zz')).toEqual({ distanceFt: 25 });
    expect(df.liftFields(play(0), 'no number here')).toEqual({});
    expect(df.liftFields(play(0, { type: 'Free Throw 1 of 2' }), 'zz 3-foot zz')).toEqual({});
    expect(df.liftFields(play(0, {}, { shooting: false }), 'zz 3-foot zz')).toEqual({});
  });
  it('fails a distance outside 0 to 94 and never stores it', () => {
    expect(() => df.liftFields(play(0), 'zz 95-foot zz')).toThrow(/outside 0 to 94/);
  });
  it('lifts review side from the row, else official or unknown; ignores bracket tags', () => {
    const rev = (type: string, side: string | null) => df.liftFields(play(0, { type, side }, { shooting: false }), '[AAA] zz');
    expect(rev('Coach\'s Challenge (Stands)', 'away')).toEqual({ reviewSide: 'away' });
    expect(rev('Ref-Initiated Review (Stands)', null)).toEqual({ reviewSide: 'official' });
    expect(rev('Coach\'s Challenge (replaycenter)', null)).toEqual({ reviewSide: 'unknown' });
    expect(rev('Challenge', null)).toEqual({ reviewSide: 'unknown' });
  });
  it('fails closed on a review row whose side is neither home nor away nor empty', () => {
    expect(() => df.liftFields(play(0, { type: 'Challenge', side: 'neutral' }, { shooting: false }), 'zz')).toThrow(/not home or away/);
  });
});

describe('convertArchive', () => {
  const a = game([play(0), play(1, { athleteIds: ['11', '22'], scoring: true }, { athleteNames: ['Alpha Tester', 'Bravo Tester'], athleteSides: ['home', 'home'] })]);
  const raw = withText(a, ['q1 9-foot q1', 'q2 q2']);
  const run = (arch: any, rw: any, exc = new Map<string, string>()) => df.convertArchive({ archive: arch, raw: rw, exceptions: exc });

  it('writes site text, new fields and textVersion, and keeps everything else', () => {
    const r = run(a, raw);
    expect(r.ok).toBe(true);
    expect(r.archive.textVersion).toBe(2);
    expect(Object.keys(r.archive).indexOf('textVersion')).toBe(Object.keys(r.archive).indexOf('generatedAt') + 1);
    expect(r.archive.plays[0].wnba.distanceFt).toBe(9);
    expect(r.archive.plays[0].text).not.toBe('PROVIDER');
    expect(r.archive.plays[0].text).toContain('Alpha Tester');
    expect(r.archive.plays[0].text).toContain('9-foot');
    expect(r.archive.plays[1].text).toContain('assisted by Bravo Tester');
    const { text: _t, wnba: _w, ...rest } = r.archive.plays[1]; // eslint-disable-line @typescript-eslint/no-unused-vars
    const { text: _t2, wnba: _w2, ...rest0 } = (a.plays as any[])[1]; // eslint-disable-line @typescript-eslint/no-unused-vars
    expect(rest).toEqual(rest0);
    expect(r.stats.present).toBe(2);
    expect(r.stats.compared + r.stats.noProvider + r.stats.unworded).toBe(2);
  });

  it('uses the stored (current) name as it is: ids and names stay untouched', () => {
    const r = run(a, raw);
    expect(r.archive.plays[1].athleteIds).toEqual(['11', '22']);
    expect(r.archive.plays[1].wnba.athleteNames).toEqual(['Alpha Tester', 'Bravo Tester']);
  });

  it('leaves the disputed player out of the sentence on an exception play, but keeps the stored fields', () => {
    const r = run(a, raw, new Map([['900001:1', '22']]));
    expect(r.ok).toBe(true);
    expect(r.archive.plays[1].text).not.toContain('Bravo Tester');
    expect(r.archive.plays[1].text).toContain('Alpha Tester');
    expect(r.archive.plays[1].wnba.athleteNames).toEqual(['Alpha Tester', 'Bravo Tester']);
    expect(r.stats.exceptionsApplied).toEqual([{ gameId: '900001', order: 1, athleteId: '22' }]);
    // a disputed shooter: the sentence falls back to the team, never the name
    const s = run(a, raw, new Map([['900001:0', '11']]));
    expect(s.archive.plays[0].text).not.toContain('Alpha Tester');
    expect(s.archive.plays[0].text).toContain('Alpha Team');
  });

  it('fails the game when an exception id is not on the play', () => {
    const r = run(a, raw, new Map([['900001:0', '99']]));
    expect(r.ok).toBe(false);
    expect(r.failures[0].reason).toBe('exception_id_absent');
  });

  it('fails closed on mismatched play counts, order and an already converted archive', () => {
    expect(run(a, { ...raw, plays: raw.plays.slice(1) }).failures[0].reason).toBe('play_count_mismatch');
    expect(run(a, { ...raw, plays: [raw.plays[1], raw.plays[0]] }).failures[0].reason).toBe('order_mismatch');
    expect(run({ ...a, textVersion: 1 }, raw).failures[0].reason).toBe('already_converted');
  });

  it('reports a sentence that copies the provider (own-words) instead of writing the game', () => {
    const own = run(a, raw).archive.plays[0].text;
    const same = run(a, withText(a, [own, 'x']));
    expect(same.ok).toBe(false);
    expect(same.failures.some((f: any) => f.reason.startsWith('own_words_'))).toBe(true);
    expect(JSON.stringify(same.failures)).not.toContain(own);
  });

  it('counts a blank or wordless provider sentence as no provider, not as compared', () => {
    const r = run(a, withText(a, ['   ', '12 34']));
    expect(r.stats.noProvider).toBe(2);
    expect(r.stats.compared).toBe(0);
  });
  it('counts the rows judged by the equality rule only (fewer than three words)', () => {
    const r = run(a, withText(a, ['hello', 'q2 q2 q2 q2 q2']));
    expect(r.stats.equalityOnly.providerUnder3).toBe(1);
    expect(r.stats.equalityOnly.siteUnder3).toBe(0);
  });
  it('accounts for every play: skipped plays are counted, and the check is strict equality', () => {
    const r = run(a, { ...raw, plays: [raw.plays[0], { ...raw.plays[1], order: 9 }] });
    expect(r.failures[0].reason).toBe('order_mismatch');
    expect(r.stats.skipped).toBe(1);
    expect(df.accountingOk({ present: 5, compared: 2, noProvider: 1, unworded: 1, skipped: 1 })).toBe(true);
    expect(df.accountingOk({ present: 5, compared: 2, noProvider: 1, unworded: 1, skipped: 0 })).toBe(false);
    expect(df.accountingOk({ present: 5, compared: 3, noProvider: 1, unworded: 1, skipped: 1 })).toBe(false);
  });
  it('counts a play with no provider sentence instead of comparing it', () => {
    const r = run(a, withText(a, [null as any, 'q2 q2']));
    expect(r.stats.noProvider).toBe(1);
    expect(r.stats.compared).toBe(1);
  });
});

describe('byte-exact output', () => {
  it('re-emits number text the archiver wrote and only that', () => {
    const text = '{"a":0.30000000000000004,"b":1e-05,"c":[1,2.5],"d":"x\\u00e9","e":null}';
    expect(df.stringifyExact(df.parseExact(text))).toBe(text.replace('\\u00e9', 'é'));
    const t2 = '{"h":0.123456789012345678,"i":3}';
    expect(df.stringifyExact(df.parseExact(t2))).toBe(t2);
  });
});

describe('Node 22 guard', () => {
  it('refuses to rewrite number text when JSON.parse gives no source text', () => {
    const real = JSON.parse;
    const spy = vi.spyOn(JSON, 'parse').mockImplementation((t: string) => real(t));
    try {
      expect(() => df.parseExact('{"a":1}')).toThrow(/needs Node 22/);
    } finally {
      spy.mockRestore();
    }
  });
});

describe('inputs', () => {
  it('reads the exceptions file by ids only', () => {
    const m = df.loadExceptions('game_id,play_order,athlete_id,reason\n1,2,3,"a, b"\n');
    expect([...m.entries()]).toEqual([['1:2', '3']]);
    expect(() => df.loadExceptions('game_id,play_order,athlete_id,reason\nx,2,3,r\n')).toThrow();
  });
});

describe('main exit code', () => {
  const stub = (over: Record<string, unknown>) => () => ({
    gamesFailed: 0, ok: true, failureRows: [], overlapRowsAtOrAbove: [], exceptionsApplied: [], ...over,
  });
  it('is 0 when ok, and 1 when not ok even though no game failed', () => {
    const log = vi.spyOn(console, 'log').mockImplementation(() => undefined);
    try {
      expect(df.main(['--raw', 'x'], { run: stub({}) })).toBe(0);
      expect(df.main(['--raw', 'x'], { run: stub({ ok: false }) })).toBe(1);
      expect(df.main(['--raw', 'x'], { run: stub({ ok: false, gamesFailed: 2 }) })).toBe(1);
    } finally {
      log.mockRestore();
    }
  });
});

describe('run', () => {
  const sha = (s: string) => createHash('sha256').update(s).digest('hex');
  const setup = () => {
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'describe-flow-'));
    const inDir = path.join(root, 'in'); const rawDir = path.join(root, 'raw'); const outDir = path.join(root, 'out');
    fs.mkdirSync(inDir); fs.mkdirSync(rawDir);
    const a = game([play(0)]);
    const text = `${JSON.stringify(withText(a, ['q1 9-foot q1']))}\n`;
    fs.writeFileSync(path.join(inDir, '900001.json'), text);
    fs.writeFileSync(path.join(rawDir, '900001.json'), text);
    fs.writeFileSync(path.join(rawDir, 'MANIFEST.json'), JSON.stringify({ files: [{ file: '900001.json', bytes: text.length, sha256: sha(text) }] }));
    fs.writeFileSync(path.join(root, 'exc.csv'), 'game_id,play_order,athlete_id,reason\n');
    return { root, inDir, rawDir, outDir, exceptionsPath: path.join(root, 'exc.csv') };
  };
  it('converts a folder, reports counts only, refuses unsafe paths', () => {
    const s = setup();
    const rep = df.run(s);
    expect(rep.gamesWritten).toBe(1);
    expect(rep.plays).toMatchObject({ present: 1, compared: 1 });
    expect(JSON.parse(fs.readFileSync(path.join(s.outDir, '900001.json'), 'utf8')).textVersion).toBe(2);
    expect(() => df.run({ ...s, outDir: s.inDir })).toThrow(/--allow-in-place/);
    expect(() => df.run({ ...s, outDir: path.join(s.rawDir, 'sub') })).toThrow(/separate folders/);
    expect(() => df.run({ ...s, rawDir: undefined })).toThrow(/--raw/);
  });
  it('does not convert an archive that changed since the snapshot', () => {
    const s = setup();
    fs.appendFileSync(path.join(s.inDir, '900001.json'), ' ');
    const rep = df.run(s);
    expect(rep.gamesWritten).toBe(0);
    expect(rep.failuresByReason).toEqual({ archive_changed_since_snapshot: 1 });
  });
  it('does not convert when the private copy no longer matches its manifest', () => {
    const s = setup();
    fs.appendFileSync(path.join(s.rawDir, '900001.json'), ' ');
    const rep = df.run(s);
    expect(rep.gamesWritten).toBe(0);
    expect(rep.failuresByReason).toEqual({ raw_copy_changed_since_snapshot: 1 });
    expect(rep.ok).toBe(false);
  });
  it('refuses an exception that names a game not in the folder, before writing anything', () => {
    const s = setup();
    fs.writeFileSync(s.exceptionsPath, 'game_id,play_order,athlete_id,reason\n999999,0,11,r\n');
    expect(() => df.run(s)).toThrow(/not in the input folder/);
    expect(fs.existsSync(s.outDir)).toBe(false);
  });
  it('refuses, before writing anything, an exception whose athlete or play order is not in the archive', () => {
    for (const row of ['900001,0,99,r', '900001,99,11,r']) {
      const s = setup();
      fs.writeFileSync(s.exceptionsPath, `game_id,play_order,athlete_id,reason\n${row}\n`);
      expect(() => df.run(s)).toThrow(/not in the archive/);
      expect(fs.existsSync(s.outDir)).toBe(false);
    }
    const ok = df.run(setup());
    expect(ok.exceptionsOk).toBe(true);
    expect(ok.ok).toBe(true);
  });
  it('is not ok when fewer exceptions were applied than listed, even with no failed game (injected converter)', () => {
    const s = setup();
    fs.writeFileSync(s.exceptionsPath, 'game_id,play_order,athlete_id,reason\n900001,0,11,r\n');
    const rep = df.run({ ...s, convert: (o: any) => { const r = df.convertArchive(o); r.stats.exceptionsApplied = []; return r; } });
    expect(rep.gamesFailed).toBe(0);
    expect(rep.exceptionsOk).toBe(false);
    expect(rep.ok).toBe(false);
  });
  it('is not ok when the run-level play accounting is inconsistent (injected converter)', () => {
    const s = setup();
    const rep = df.run({ ...s, convert: (o: any) => { const r = df.convertArchive(o); r.stats.present += 1; return r; } });
    expect(rep.gamesFailed).toBe(0);
    expect(rep.accountingOk).toBe(false);
    expect(rep.ok).toBe(false);
  });
  it('fails the game when the game-level accounting check says no (injected check)', () => {
    const a1 = game([play(0)]);
    const r = df.convertArchive({ archive: a1, raw: withText(a1, ['q1 9-foot q1']), exceptions: new Map(), accounting: () => false });
    expect(r.ok).toBe(false);
    expect(r.failures.map((f: any) => f.reason)).toContain('accounting_mismatch');
  });
  it('fails a game whose input does not survive parse-then-write byte for byte', () => {
    const s = setup();
    const a = game([play(0)]);
    const text = `${JSON.stringify(withText(a, ['q1 9-foot q1'])).replace('Alpha Team', 'Alpha T\\u0065am')}\n`;
    fs.writeFileSync(path.join(s.inDir, '900001.json'), text);
    fs.writeFileSync(path.join(s.rawDir, '900001.json'), text);
    fs.writeFileSync(path.join(s.rawDir, 'MANIFEST.json'), JSON.stringify({ files: [{ file: '900001.json', bytes: text.length, sha256: sha(text) }] }));
    const rep = df.run(s);
    expect(rep.gamesWritten).toBe(0);
    expect(rep.failuresByReason).toEqual({ input_not_byte_stable: 1 });
  });
  it('refuses to write the private pairs file inside a git checkout', () => {
    const s = setup();
    expect(() => df.run({ ...s, pairsPath: path.join(process.cwd(), 'pairs.json') })).toThrow(/git checkout/);
  });
});
