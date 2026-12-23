/** Scheduling gate (lib/flow/gate.ts): expected end, back-off, cap, overtime, bootstrap, medians. */
import { describe, expect, it } from 'vitest';
import regFixture from '../../fixtures/flow/espn_summary_car_tb_final.json';
import regCoreFixture from '../../fixtures/flow/espn_core_plays_car_tb_final.json';
import otFixture from '../../fixtures/flow/espn_summary_ot_final.json';
import type { FlowMedians, FlowStateGame } from '@/lib/flow/archiveSchema';
import {
  BACKOFF_CAP_MINUTES,
  BACKOFF_MINUTES,
  PLAYERS_RETRY_MAX,
  PLAYERS_RETRY_MINUTES,
  afterArchived,
  afterNotFinal,
  afterPlayersFilled,
  afterPlayersMissing,
  backoffMinutes,
  computeMedians,
  decide,
  expectedEnd,
  gameSpans,
  hasNoPlayers,
  playersRetry,
  withPlayersFrom,
} from '@/lib/flow/gate';
import { parseCorePlays, summaryToArchive } from '@/lib/flow/nflArchive';
import { REGULATION_PERIODS } from '@/lib/live/liveClock';

const archiveOf = (raw: unknown) => {
  const r = summaryToArchive(raw, new Date('2026-12-05T00:00:00Z'));
  if (!r.ok) throw new Error(r.error);
  return r.archive;
};
const REG = archiveOf(regFixture);
const OT = archiveOf(otFixture);
// Medians measured from the two fixtures (see the medians test below).
const M: FlowMedians = computeMedians([REG, OT], REGULATION_PERIODS);
const NULL_M: FlowMedians = { regulationSec: null, regulationN: 0, perOtSec: null, perOtN: 0 };

const START = '2026-11-29T18:00:00.000Z';
const at = (iso: string, plusMin = 0) => new Date(Date.parse(iso) + plusMin * 60_000);
const game = (over: Partial<{ state: 'pre' | 'in' | 'post'; period: number; hasFile: boolean }> = {}) => ({
  start: START,
  state: 'in' as const,
  period: 4,
  hasFile: false,
  ...over,
});
const P = REGULATION_PERIODS;

describe('medians from archived files', () => {
  it('regulation and per-OT spans come from play wall-clock times', () => {
    // CAR at TB: first play 01:16:01Z, last (4th-quarter) play 04:15:51Z.
    expect(gameSpans(REG, P)).toEqual({ regulationSec: 10790, perOtSec: null });
    // BAL at HOU: 18:02:56Z to the last regulation play 21:02:56Z; one OT period to 21:19:47Z.
    expect(gameSpans(OT, P)).toEqual({ regulationSec: 10800, perOtSec: 1011 });
  });

  it('medians carry their sample sizes', () => {
    expect(M).toEqual({ regulationSec: 10795, regulationN: 2, perOtSec: 1011, perOtN: 1 });
    expect(computeMedians([REG], P)).toEqual({ regulationSec: 10790, regulationN: 1, perOtSec: null, perOtN: 0 });
    expect(computeMedians([], P)).toEqual(NULL_M);
  });
});

describe('expected end', () => {
  it('start + regulation median', () => {
    expect(expectedEnd(START, 0, M)).toBe(new Date(Date.parse(START) + 10795_000).toISOString());
  });
  it('each OT period adds the per-OT median', () => {
    expect(expectedEnd(START, 1, M)).toBe(new Date(Date.parse(START) + (10795 + 1011) * 1000).toISOString());
    expect(expectedEnd(START, 2, M)).toBe(new Date(Date.parse(START) + (10795 + 2 * 1011) * 1000).toISOString());
  });
  it('null when a needed median has no sample', () => {
    expect(expectedEnd(START, 0, NULL_M)).toBeNull();
    expect(expectedEnd(START, 1, { ...M, perOtSec: null, perOtN: 0 })).toBeNull();
  });
});

describe('decide', () => {
  const END = expectedEnd(START, 0, M)!;

  it('not due before kickoff, or once archived', () => {
    expect(decide(game({ state: 'pre' }), undefined, M, at(START), P)).toMatchObject({ due: false, reason: 'not-started' });
    expect(decide(game({ hasFile: true }), undefined, M, at(END, 60), P)).toMatchObject({ due: false, reason: 'archived', entry: { status: 'archived' } });
  });

  it('not due before the expected end', () => {
    const d = decide(game(), undefined, M, at(END, -1), P);
    expect(d).toMatchObject({ due: false, reason: 'before-expected-end', entry: { expectedEnd: END, nextCheck: END, step: 0, status: 'pending' } });
  });

  it('due at the expected end, then backs off 5, 10, 20, 40 minutes, then every 60', () => {
    expect([...BACKOFF_MINUTES]).toEqual([5, 10, 20, 40]);
    expect(BACKOFF_CAP_MINUTES).toBe(60);
    let now = at(END);
    let entry: FlowStateGame | undefined;
    const waits: number[] = [];
    for (let k = 0; k < 7; k++) {
      const d = decide(game(), entry, M, now, P);
      expect(d.due).toBe(true);
      const next = afterNotFinal(d.entry!, now);
      const wait = (Date.parse(next.nextCheck) - now.getTime()) / 60_000;
      waits.push(wait);
      // One minute before the next check: not due (waiting).
      expect(decide(game(), next, M, new Date(Date.parse(next.nextCheck) - 60_000), P)).toMatchObject({ due: false, reason: 'waiting' });
      entry = next;
      now = new Date(next.nextCheck);
    }
    expect(waits).toEqual([5, 10, 20, 40, 60, 60, 60]);
    expect(backoffMinutes(100)).toBe(60);
  });

  it('overtime moves the expected end later and restarts the back-off from it', () => {
    // Checked twice in regulation's back-off, then the scoreboard shows period 5.
    let entry = afterNotFinal(decide(game(), undefined, M, at(END), P).entry!, at(END));
    entry = afterNotFinal(decide(game(), entry, M, at(END, 5), P).entry!, at(END, 5));
    expect(entry.step).toBe(2);
    const otEnd = expectedEnd(START, 1, M)!;
    const d = decide(game({ period: 5 }), entry, M, at(END, 15), P);
    expect(d).toMatchObject({ due: false, reason: 'before-expected-end', entry: { expectedEnd: otEnd, nextCheck: otEnd, step: 0 } });
    expect(decide(game({ period: 5 }), d.entry!, M, new Date(otEnd), P)).toMatchObject({ due: true, reason: 'check' });
  });

  it('a final game on the scoreboard is due at once', () => {
    expect(decide(game({ state: 'post' }), undefined, M, at(START, 60), P)).toMatchObject({ due: true, reason: 'final' });
  });

  it('bootstrap: with no median, every started non-final game is due on every run and the state is not churned', () => {
    const d1 = decide(game(), undefined, NULL_M, at(START, 1), P);
    expect(d1).toMatchObject({ due: true, reason: 'bootstrap', entry: { expectedEnd: null, step: 0 } });
    const e1 = afterNotFinal(d1.entry!, at(START, 1));
    expect(e1).toEqual(d1.entry);
    const d2 = decide(game(), e1, NULL_M, at(START, 2), P);
    expect(d2).toMatchObject({ due: true, reason: 'bootstrap' });
    expect(d2.entry).toEqual(e1);
    // In OT with a regulation median but no OT sample yet: bootstrap again.
    const noOt: FlowMedians = { ...M, perOtSec: null, perOtN: 0 };
    expect(decide(game({ period: 5 }), undefined, noOt, at(START, 400), P)).toMatchObject({ due: true, reason: 'bootstrap' });
  });

  it('afterArchived marks the entry archived', () => {
    const d = decide(game({ state: 'post' }), undefined, M, at(START, 300), P);
    expect(afterArchived(d.entry!, at(START, 300))).toMatchObject({ status: 'archived' });
  });
});

describe('archived files with no players (core plays feed failed when written)', () => {
  const core = parseCorePlays(regCoreFixture);
  if (!core.ok) throw new Error(core.error);
  const withPlayers = (() => {
    const r = summaryToArchive(regFixture, new Date('2026-12-07T00:00:00Z'), null, core.byPlay);
    if (!r.ok) throw new Error(r.error);
    return r.archive;
  })();
  const NOW = at(START, 24 * 60);
  const entry = (over: Partial<FlowStateGame> = {}): FlowStateGame => ({
    start: START,
    expectedEnd: null,
    nextCheck: START,
    step: 0,
    status: 'archived',
    ...over,
  });

  it('hasNoPlayers is true only when no play lists a player', () => {
    expect(hasNoPlayers(REG)).toBe(true);
    expect(hasNoPlayers(withPlayers)).toBe(false);
    expect(hasNoPlayers({ plays: [] })).toBe(false);
  });

  it('playersRetry: due without a count, waits for nextCheck, gives up at the cap', () => {
    expect(playersRetry(undefined, NOW)).toEqual({ due: true, reason: 'due' });
    expect(playersRetry(entry(), NOW)).toEqual({ due: true, reason: 'due' });
    expect(playersRetry(entry({ playersRetries: 1, nextCheck: at(NOW.toISOString(), 10).toISOString() }), NOW).reason).toBe('waiting');
    expect(playersRetry(entry({ playersRetries: 1, nextCheck: at(NOW.toISOString(), -1).toISOString() }), NOW).due).toBe(true);
    expect(playersRetry(entry({ playersRetries: PLAYERS_RETRY_MAX, nextCheck: START }), NOW)).toEqual({ due: false, reason: 'gave-up' });
  });

  it('afterPlayersMissing counts the try and waits an hour; the first write does not count', () => {
    const once = afterPlayersMissing(entry(), NOW);
    expect(once.playersRetries).toBe(1);
    expect(once.nextCheck).toBe(at(NOW.toISOString(), PLAYERS_RETRY_MINUTES).toISOString());
    expect(once.status).toBe('archived');
    expect(afterPlayersMissing(once, NOW).playersRetries).toBe(2);
    expect(afterPlayersMissing(entry(), NOW, false).playersRetries).toBe(0);
  });

  it('afterPlayersFilled drops the counter', () => {
    const filled = afterPlayersFilled(entry({ playersRetries: 3 }), NOW);
    expect('playersRetries' in filled).toBe(false);
    expect(filled.status).toBe('archived');
  });

  it('withPlayersFrom copies players and keeps everything else', () => {
    const r = withPlayersFrom(REG, withPlayers);
    if (!r.ok) throw new Error(r.error);
    expect(hasNoPlayers(r.archive)).toBe(false);
    expect(r.archive.generatedAt).toBe(REG.generatedAt);
    expect(r.archive.wpInputs).toEqual(REG.wpInputs);
    r.archive.plays.forEach((p, i) => {
      expect(p.athleteIds).toEqual(withPlayers.plays[i].athleteIds);
      expect(p.nfl?.participants).toEqual(withPlayers.plays[i].nfl?.participants);
      expect(p.text).toBe(REG.plays[i].text);
      expect(p.homeWp).toBe(REG.plays[i].homeWp);
    });
  });

  it('withPlayersFrom refuses when the plays changed', () => {
    expect(withPlayersFrom(REG, { ...withPlayers, plays: withPlayers.plays.slice(1) }).ok).toBe(false);
    const edited = withPlayers.plays.map((p, i) => (i === 5 ? { ...p, text: `${p.text} (edited)` } : p));
    const r = withPlayersFrom(REG, { ...withPlayers, plays: edited });
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toMatch(/play 5/);
  });

  // NFL_analytics#464: after site text (NBA_analytics#590) the fresh build's sentences differ from an old file's.
  const siteText = (a: typeof withPlayers) =>
    ({ ...a, textVersion: 1, plays: a.plays.map((p) => ({ ...p, text: `site text ${p.order}` })) }) as typeof withPlayers;

  it('withPlayersFrom fills players when every sentence differs but the stable fields match (site text)', () => {
    const fresh = siteText(withPlayers);
    expect(fresh.plays.every((p, i) => p.text !== REG.plays[i].text)).toBe(true);
    const r = withPlayersFrom(REG, fresh);
    if (!r.ok) throw new Error(r.error);
    expect(hasNoPlayers(r.archive)).toBe(false);
    r.archive.plays.forEach((p, i) => {
      expect(p.text).toBe(REG.plays[i].text);
      expect(p.nfl?.participants).toEqual(withPlayers.plays[i].nfl?.participants);
    });
    expect('textVersion' in r.archive).toBe(false);
  });

  it.each([
    ['clock', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, clockSec: p.clockSec + 1 })],
    ['period', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, period: p.period + 1 })],
    ['type', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, type: `${p.type} X` })],
    ['score', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, homeScore: p.homeScore + 1 })],
    ['score', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, awayScore: p.awayScore + 1 })],
    ['side', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, side: p.side === 'home' ? ('away' as const) : ('home' as const) })],
    ['scoring', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, scoring: !p.scoring })],
    ['seq', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, nfl: { ...p.nfl!, seq: p.nfl!.seq + 1 } })],
    ['penalty', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, nfl: { ...p.nfl!, penalty: !p.nfl!.penalty } })],
    ['yards', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, nfl: { ...p.nfl!, yards: (p.nfl!.yards ?? 0) + 1 } })],
    ['order', (p: (typeof withPlayers)['plays'][number]) => ({ ...p, order: p.order + 1000 })],
  ])('withPlayersFrom still refuses site text when a stable field (%s) really differs', (field, edit) => {
    const fresh = siteText(withPlayers);
    const r = withPlayersFrom(REG, { ...fresh, plays: fresh.plays.map((p, i) => (i === 7 ? edit(p) : p)) });
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toBe(`play 7 ${field} changed since it was archived`);
  });

  // Listed here on purpose (not imported): dropping a key from the list in gate.ts fails its case.
  const NFL_STABLE_KEYS = ['seq', 'driveId', 'teamId', 'penalty', 'turnover', 'yards', 'down', 'distance', 'yardLine'] as const;
  it.each(NFL_STABLE_KEYS.map((k) => [k]))('withPlayersFrom refuses site text when the NFL block field %s differs', (k) => {
    const fresh = siteText(withPlayers);
    const bump = (v: unknown) => (typeof v === 'number' ? v + 1 : typeof v === 'boolean' ? !v : v == null ? 7 : `${String(v)}x`);
    const plays = fresh.plays.map((p, i) => (i === 9 ? { ...p, nfl: { ...p.nfl!, [k]: bump(p.nfl![k]) } } : p));
    const r = withPlayersFrom(REG, { ...fresh, plays } as typeof withPlayers);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toBe(`play 9 ${k} changed since it was archived`);
  });

  it('withPlayersFrom refuses a swapped pair of plays that share period, clock, type and both scores', () => {
    // Two adjacent plays alike in every field the first version compared; only the provider's play id
    // (and other stable fields) tell them apart once the sentences are not compared.
    const twin = (q: (typeof withPlayers)['plays'][number], seq: number) => ({ ...q, period: 2, clockSec: 120, type: 'Timeout', homeScore: 7, awayScore: 3, nfl: { ...q.nfl!, seq } });
    const base = withPlayers.plays.map((q, i) => (i === 10 ? twin(q, 9001) : i === 11 ? twin(q, 9002) : q));
    const arch = { ...REG, plays: REG.plays.map((q, i) => (i === 10 || i === 11 ? { ...base[i], athleteIds: [], nfl: { ...base[i].nfl!, participants: [] } } : q)) };
    const fresh = siteText({ ...withPlayers, plays: base });
    expect(withPlayersFrom(arch, fresh).ok).toBe(true);
    const swapped = fresh.plays.map((q, i) => (i === 10 ? { ...fresh.plays[11], order: 10 } : i === 11 ? { ...fresh.plays[10], order: 11 } : q));
    const r = withPlayersFrom(arch, { ...fresh, plays: swapped });
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toBe('play 10 seq changed since it was archived');
  });

  it.each([
    ['a string', '1'],
    ['a fraction', 1.5],
    ['null', null],
    ['negative', -1],
  ])('withPlayersFrom refuses when a text version is %s (fail closed)', (_label, v) => {
    const fresh = { ...siteText(withPlayers), textVersion: v } as unknown as typeof withPlayers;
    const r = withPlayersFrom(REG, fresh);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toBe('text version is not a whole number');
    const r2 = withPlayersFrom({ ...REG, textVersion: v } as unknown as typeof REG, siteText(withPlayers));
    expect(r2.ok).toBe(false);
  });

  it('withPlayersFrom compares sentences when both files hold the same kind of text', () => {
    const a = siteText(REG as typeof withPlayers);
    const b = siteText(withPlayers);
    expect(withPlayersFrom(a, b).ok).toBe(true);
    const r = withPlayersFrom(a, { ...b, plays: b.plays.map((p, i) => (i === 3 ? { ...p, text: 'other' } : p)) });
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toBe('play 3 text changed since it was archived');
  });
});
