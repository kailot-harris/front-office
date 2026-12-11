/**
 * Key moments with the situation model: swing kinds, the variety rule and the
 * defensive plays list. The real-game checks use the real KC @ LAR summary and
 * the shipped export (public/data/live_wp_model.json); the hand-built cases use
 * the synthetic model fixture.
 */
import { describe, expect, it } from 'vitest';
import fixture from '../../fixtures/live/espn_summary_kc_la_final.json';
import shipped from '../../../public/data/live_wp_model.json';
import synthetic from '../../fixtures/live/wp_model_synthetic.json';
import { adaptSummary, type LivePlay } from '@/lib/live/espnAdapter';
import { parseLiveWpModel, type LiveWpModel } from '@/components/fo-shared/live/wp/nflSituationWp';
import { playHomeWps } from '@/lib/live/playWp';
import {
  DEFENSIVE_COUNT,
  DEFENSIVE_KINDS,
  keyMoments,
  maxPerKind,
  pickSwings,
  playKind,
  SWING_COUNT,
  type PlayKind,
  type Swing,
} from '@/lib/live/keyMoments';

const parse = (raw: unknown): LiveWpModel => {
  const r = parseLiveWpModel(raw);
  if (!r.ok) throw new Error(r.error);
  return r.model;
};

const base = (o: Partial<LivePlay> = {}): LivePlay => ({
  seq: 1, order: o.order ?? o.seq ?? 1, period: 2, clockSec: 600, homeScore: 0, awayScore: 0, text: '', scoring: false, type: 'Rush', teamId: '1', driveId: 'd',
  downDistance: '1st & 10', ballOn: 'ATL 25', yards: 4, turnover: false, penalty: false, ...o,
});

describe('playKind', () => {
  const cases: [Partial<LivePlay>, number, PlayKind][] = [
    [{ type: 'Passing Touchdown', text: 'pass to X for 16 yards, TOUCHDOWN.' }, 7, 'td_pass'],
    [{ type: 'Rushing Touchdown' }, 6, 'td_run'],
    [{ type: 'Punt Return Touchdown' }, 7, 'return_td'],
    [{ type: 'Kickoff Return Touchdown' }, 7, 'return_td'],
    [{ type: 'Field Goal Good' }, 3, 'field_goal'],
    [{ type: 'Field Goal Missed' }, 0, 'missed_kick'],
    [{ type: 'Blocked Punt' }, 0, 'missed_kick'],
    [{ type: 'Safety' }, 2, 'safety'],
    [{ type: 'Pass Interception Return', text: 'INTERCEPTED by Y', turnover: true }, 0, 'interception'],
    [{ type: 'Interception Return Touchdown', turnover: true }, 6, 'interception'],
    [{ type: 'Fumble Recovery (Opponent)', text: 'FUMBLES', turnover: true }, 0, 'fumble_lost'],
    [{ type: 'Rush', text: 'X FUMBLES, recovered by X', turnover: false, yards: 2 }, 0, 'other'],
    [{ type: 'Sack', yards: -7 }, 0, 'sack'],
    [{ type: 'Rush', downDistance: '4th & 2', yards: 1 }, 0, 'fourth_down_stop'],
    [{ type: 'Pass Incompletion', downDistance: '4th & Goal', yards: 0 }, 0, 'fourth_down_stop'],
    [{ type: 'Rush', downDistance: '4th & 2', yards: 3 }, 0, 'other'],
    [{ type: 'Punt', downDistance: '4th & 9', yards: 45 }, 0, 'other'],
    [{ type: 'Pass Reception', yards: 31 }, 0, 'big_play'],
    [{ type: 'Rush', yards: 5 }, 0, 'other'],
  ];
  it.each(cases)('%o (points %i) is %s', (o, points, kind) => {
    expect(playKind(base(o), points)).toBe(kind);
  });
  it('without the gain, a 4th-down play is a stop when the ball changed hands', () => {
    const p = base({ downDistance: '4th & 1', yards: null, teamId: '1' });
    expect(playKind(p, 0, base({ teamId: '8' }))).toBe('fourth_down_stop');
    expect(playKind(p, 0, base({ teamId: '1' }))).toBe('other');
  });
});

describe('variety rule (pickSwings)', () => {
  const sw = (seq: number, kind: PlayKind, delta: number): Swing => ({ seq, kind, delta, period: 1, clockSec: 0, text: '', wpAfter: 0.5, homeScore: 0, awayScore: 0 });
  it('caps one kind at half the list (rounded down, at least one); all touchdowns count as one kind', () => {
    expect(maxPerKind(SWING_COUNT)).toBe(Math.floor(SWING_COUNT / 2));
    expect(maxPerKind(1)).toBe(1);
    const c = [sw(1, 'td_pass', 0.3), sw(2, 'td_run', -0.29), sw(3, 'return_td', 0.28), sw(4, 'td_pass', 0.27), sw(5, 'sack', 0.05), sw(6, 'field_goal', 0.04), sw(7, 'interception', -0.03)];
    const out = pickSwings(c, 5);
    expect(out.map((s) => s.seq)).toEqual([1, 2, 5, 6, 7]);
  });
  it('fills with capped swings only when there are not enough other kinds', () => {
    const c = [sw(1, 'td_pass', 0.3), sw(2, 'td_pass', 0.2), sw(3, 'td_run', 0.1), sw(4, 'sack', 0.05)];
    expect(pickSwings(c, 4).map((s) => s.seq)).toEqual([1, 2, 3, 4]);
  });
});

describe('key moments with the situation model', () => {
  const s = adaptSummary(fixture);
  if (!s.ok) throw new Error('fixture did not parse');
  const model = parse(shipped);
  // LAR (home, ESPN id 14) vs KC (away, 12); ESPN writes "LAR" in ball positions.
  const ctx = { homeId: '14', awayId: '12', homeAbbr: 'LAR', awayAbbr: 'KC', model };

  it('ships a usable model (precondition for the checks below)', () => {
    expect(model.status).toBe('shipped');
  });

  it('considers every play, labels each swing, and keeps the variety cap', () => {
    const k = keyMoments(s.plays, -4.2, 12.6, SWING_COUNT, ctx);
    expect(k.situational).toBe(true);
    expect(k.swings).toHaveLength(SWING_COUNT);
    // Non-scoring plays now appear among the swings.
    expect(k.swings.some((x) => x.kind !== 'td_pass' && x.kind !== 'td_run' && x.kind !== 'field_goal')).toBe(true);
    const counts = new Map<string, number>();
    for (const x of k.swings) {
      const g = ['td_pass', 'td_run', 'return_td'].includes(x.kind) ? 'touchdown' : x.kind;
      counts.set(g, (counts.get(g) ?? 0) + 1);
    }
    for (const n of counts.values()) expect(n).toBeLessThanOrEqual(maxPerKind(SWING_COUNT));
    // Deltas come from playHomeWps.
    const sorted = [...s.plays].sort((a, b) => a.order - b.order);
    const wps = playHomeWps(sorted, { ...ctx, margin: -4.2, sigma: 12.6 });
    for (const x of k.swings) expect(x.wpAfter).toBe(wps[sorted.findIndex((p) => p.seq === x.seq)]);
  });

  it('lists defensive plays (takeaways, sacks, fourth-down stops) with the probability moved toward the defense, biggest first', () => {
    const k = keyMoments(s.plays, -4.2, 12.6, SWING_COUNT, ctx);
    expect(k.defensive.length).toBeGreaterThan(0);
    expect(k.defensive.length).toBeLessThanOrEqual(DEFENSIVE_COUNT);
    for (const d of k.defensive) {
      expect(DEFENSIVE_KINDS.has(d.kind)).toBe(true);
      expect(d.gain).toBeGreaterThan(0);
    }
    for (let i = 1; i < k.defensive.length; i++) expect(k.defensive[i].gain).toBeLessThanOrEqual(k.defensive[i - 1].gain);
    // Mahomes (KC, away) intercepted: credited to LAR, the home side.
    const pick = k.defensive.find((d) => d.kind === 'interception');
    expect(pick?.side).toBe('home');
    // Stafford (LAR) sacked: credited to KC.
    for (const d of k.defensive.filter((x) => x.kind === 'sack')) expect(d.side).toBe('away');
  });

  it('credits a safety to the side that scored it', () => {
    const m = parse(synthetic.model);
    const plays = [
      base({ seq: 1, teamId: '1', downDistance: '3rd & 10', ballOn: 'ATL 2' }),
      base({ seq: 2, teamId: '1', type: 'Safety', text: 'sacked in end zone, SAFETY', downDistance: '3rd & 10', ballOn: 'ATL 2', awayScore: 2 }),
      base({ seq: 3, teamId: '1', type: 'Kickoff', downDistance: null, ballOn: 'ATL 20', awayScore: 2 }),
      base({ seq: 4, teamId: '8', downDistance: '1st & 10', ballOn: 'DET 40', awayScore: 2 }),
    ];
    const k = keyMoments(plays, 0, 12.6, SWING_COUNT, { homeId: '1', awayId: '8', homeAbbr: 'ATL', awayAbbr: 'DET', model: m });
    expect(k.swings.find((x) => x.seq === 2)?.kind).toBe('safety');
    expect(k.defensive.find((d) => d.seq === 2)?.side).toBe('away');
  });

  it('without the model (or a not-shipped one) keeps the scoring-only swings and no defensive plays', () => {
    const plain = keyMoments(s.plays, -4.2, 12.6);
    for (const k of [plain, keyMoments(s.plays, -4.2, 12.6, SWING_COUNT, { ...ctx, model: parse({ ...shipped, status: 'not_shipped' }) })]) {
      expect(k.situational).toBe(false);
      expect(k.defensive).toEqual([]);
      expect(k.swings).toEqual(plain.swings);
    }
    const scoringSeqs = new Set(s.plays.filter((p, i, a) => i === 0 ? p.homeScore + p.awayScore > 0 : p.homeScore !== a[i - 1].homeScore || p.awayScore !== a[i - 1].awayScore).map((p) => p.seq));
    for (const x of plain.swings) expect(scoringSeqs.has(x.seq)).toBe(true);
    expect(plain.swings.every((x) => typeof x.kind === 'string')).toBe(true);
  });
});
