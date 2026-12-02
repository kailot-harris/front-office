/**
 * Rotation analysis JSON contract (NBA_analytics#295, epic #294).
 *
 * No rotation files are published yet, so this suite runs the schemas and the
 * invariants against TEST-ONLY fixtures in tests/fixtures/rotations/. The
 * fixtures use made-up players ("Test Guard One", ids 9000001..) and made-up
 * games (ids 9000000xx); they are hand-checked toy numbers and must never be
 * copied into public/data. Each invariant has at least one negative case that
 * must fail. The contract itself is docs/rotations_contract.md.
 *
 * The invariant checkers return a list of violations (empty = pass), so the
 * later publish gate and the real-data tests can reuse the same rules.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import type { z } from 'zod';
import {
  ROTATION_STAT_KEYS,
  RotationCardsFileSchema,
  RotationIndexSchema,
  RotationMapFileSchema,
  RotationStintsFileSchema,
} from './schemas';
import type {
  RotationCardsFile,
  RotationIndex,
  RotationMapFile,
  RotationStatKey,
  RotationStintsFile,
} from '@/lib/types';

// Mirrors the ROTATION_* block in config.R.
const ROTATION_PILOT_TEAMS = ['NYK', 'LAL'];
const ROTATION_FLOOR_MINUTES_MIN = 100;
const ROTATION_FDR_Q = 0.1;
const ROTATION_BOOTSTRAP_N = 1000;
const ROTATION_MAX_CARDS = 9;
const ROTATION_MAX_CARDS_PER_PAIR = 3;
const REGULATION_MINUTES = 48;
const OT_MINUTES = 5;
const MINUTE_TOL = 0.01;
const SHARE_TOL = 0.01;

const FIXTURE_DIR = path.resolve(__dirname, '../fixtures/rotations');
const load = (name: string): unknown => JSON.parse(fs.readFileSync(path.join(FIXTURE_DIR, name), 'utf-8'));
const clone = <T>(x: T): T => JSON.parse(JSON.stringify(x)) as T;

// Compile-time parity with lib/types.ts: whatever a schema accepts fits the
// interface (team fields are enums in zod but plain strings in the types, as
// elsewhere in lib/types.ts), and the top-level keys match exactly.
type Fits<S, T> = [S] extends [T] ? ([keyof S] extends [keyof T] ? ([keyof T] extends [keyof S] ? true : false) : false) : false;
type C = RotationCardsFile['cards'][number];
const typeParity: [
  Fits<z.infer<typeof RotationStintsFileSchema>, RotationStintsFile>,
  Fits<z.infer<typeof RotationCardsFileSchema>, RotationCardsFile>,
  Fits<z.infer<typeof RotationCardsFileSchema>['cards'][number], C>,
  Fits<z.infer<typeof RotationStintsFileSchema>['stints'][number], RotationStintsFile['stints'][number]>,
  Fits<z.infer<typeof RotationMapFileSchema>, RotationMapFile>,
  Fits<z.infer<typeof RotationIndexSchema>, RotationIndex>,
] = [true, true, true, true, true, true];

const stintsFixture = RotationStintsFileSchema.parse(load('nyk_stints_2026-27.json')) as RotationStintsFile;
const cardsFixture = RotationCardsFileSchema.parse(load('nyk_cards.json')) as RotationCardsFile;
const emptyCardsFixture = RotationCardsFileSchema.parse(load('lal_cards_empty.json')) as RotationCardsFile;
const mapFixture = RotationMapFileSchema.parse(load('nyk_map.json')) as RotationMapFile;
const indexFixture = RotationIndexSchema.parse(load('index.json')) as RotationIndex;

const gameMinutes = (periods: number) => REGULATION_MINUTES + OT_MINUTES * (periods - 4);
const pairKey = (a: string, b: string) => [a, b].sort().join('|');

// ----------------------------------------------------------------------------
// Invariant checkers
// ----------------------------------------------------------------------------
export function stintViolations(f: RotationStintsFile): string[] {
  const v: string[] = [];
  const roster = new Set(f.players.map((p) => p.player_id));
  const games = new Map(f.games.map((g) => [g.game_id, g]));
  const minutesByGame = new Map<string, number>();
  const pointsByGame = new Map<string, [number, number]>();
  const ids = new Set<string>();
  for (const s of f.stints) {
    const g = games.get(s.game_id);
    if (!g) { v.push(`${s.stint_id}: game ${s.game_id} not in games[]`); continue; }
    if (ids.has(s.stint_id)) v.push(`${s.stint_id}: duplicate stint_id`);
    ids.add(s.stint_id);
    if (s.game_date !== g.game_date || s.opponent !== g.opponent) v.push(`${s.stint_id}: date/opponent differ from games[]`);
    if (s.period > g.periods) v.push(`${s.stint_id}: period ${s.period} > game periods ${g.periods}`);
    // Clock: inside its period, and minutes = (end - start) / 60.
    const pStart = s.period <= 4 ? (s.period - 1) * 720 : 2880 + (s.period - 5) * 300;
    const pEnd = s.period <= 4 ? pStart + 720 : pStart + 300;
    if (!(s.start_clock >= pStart && s.end_clock <= pEnd && s.end_clock > s.start_clock))
      v.push(`${s.stint_id}: clock ${s.start_clock}-${s.end_clock} outside period ${s.period}`);
    if (Math.abs(s.minutes - (s.end_clock - s.start_clock) / 60) > 0.001) v.push(`${s.stint_id}: minutes != clock span`);
    // Five distinct rostered players, counts in lineup order.
    if (new Set(s.lineup).size !== 5) v.push(`${s.stint_id}: lineup not 5 distinct players`);
    s.lineup.forEach((id, i) => {
      if (!roster.has(id)) v.push(`${s.stint_id}: ${id} not in players[]`);
      if (s.player_counts[i]?.player_id !== id) v.push(`${s.stint_id}: player_counts[${i}] is not lineup[${i}]`);
    });
    // Makes <= attempts; points and margin add up from this team's side.
    let pts = 0, fgm = 0, misses = 0, ast = 0, oreb = 0, dreb = 0;
    for (const c of s.player_counts) {
      if (c.fgm_rim > c.fga_rim || c.fgm_mid > c.fga_mid || c.fgm_three > c.fga_three || c.ftm > c.fta)
        v.push(`${s.stint_id}: ${c.player_id} makes exceed attempts`);
      pts += 2 * (c.fgm_rim + c.fgm_mid) + 3 * c.fgm_three + c.ftm;
      fgm += c.fgm_rim + c.fgm_mid + c.fgm_three;
      misses += c.fga_rim - c.fgm_rim + c.fga_mid - c.fgm_mid + c.fga_three - c.fgm_three;
      ast += c.ast; oreb += c.oreb; dreb += c.dreb;
    }
    const o = s.opponent_shooting;
    if (o.fgm > o.fga || o.fg3m > o.fg3a || o.fg3a > o.fga || o.fg3m > o.fgm || o.ftm > o.fta)
      v.push(`${s.stint_id}: opponent makes exceed attempts`);
    const oppPts = 2 * (o.fgm - o.fg3m) + 3 * o.fg3m + o.ftm;
    if (pts !== s.team_points) v.push(`${s.stint_id}: team_points ${s.team_points} != counted ${pts}`);
    if (oppPts !== s.opponent_points) v.push(`${s.stint_id}: opponent_points ${s.opponent_points} != counted ${oppPts}`);
    if (s.team_margin !== s.team_points - s.opponent_points) v.push(`${s.stint_id}: team_margin is not this team's side`);
    if (ast > fgm) v.push(`${s.stint_id}: assists exceed made shots`);
    if (oreb > s.oreb_chances || s.oreb_chances > misses) v.push(`${s.stint_id}: oreb/oreb_chances inconsistent`);
    if (dreb > s.dreb_chances || s.dreb_chances > o.fga - o.fgm) v.push(`${s.stint_id}: dreb/dreb_chances inconsistent`);
    minutesByGame.set(s.game_id, (minutesByGame.get(s.game_id) ?? 0) + s.minutes);
    const pg = pointsByGame.get(s.game_id) ?? [0, 0];
    pointsByGame.set(s.game_id, [pg[0] + s.team_points, pg[1] + s.opponent_points]);
  }
  // A team's stint minutes per game = 48 + 5 x OT; stint points = final score.
  for (const g of f.games) {
    const want = gameMinutes(g.periods);
    const got = minutesByGame.get(g.game_id) ?? 0;
    if (Math.abs(got - want) > MINUTE_TOL) v.push(`game ${g.game_id}: stint minutes ${got.toFixed(3)} != ${want}`);
    const [tp, op] = pointsByGame.get(g.game_id) ?? [0, 0];
    if (tp !== g.team_points || op !== g.opponent_points) v.push(`game ${g.game_id}: stint points ${tp}-${op} != final ${g.team_points}-${g.opponent_points}`);
  }
  return v;
}

export function cardViolations(f: RotationCardsFile): string[] {
  const v: string[] = [];
  const floorOf = (stat: RotationStatKey) => f.floors[stat];
  for (const k of ROTATION_STAT_KEYS)
    if (f.floors[k] < ROTATION_FLOOR_MINUTES_MIN) v.push(`floor ${k}=${f.floors[k]} below ${ROTATION_FLOOR_MINUTES_MIN}`);
  if (f.cards.length > ROTATION_MAX_CARDS) v.push(`${f.cards.length} cards > ${ROTATION_MAX_CARDS}`);
  const perPair = new Map<string, number>();
  for (const c of f.cards) perPair.set(pairKey(c.player_a_id, c.player_b_id), (perPair.get(pairKey(c.player_a_id, c.player_b_id)) ?? 0) + 1);
  for (const [k, n] of perPair) if (n > ROTATION_MAX_CARDS_PER_PAIR) v.push(`pair ${k} has ${n} cards > ${ROTATION_MAX_CARDS_PER_PAIR}`);
  f.cards.forEach((c, i) => { if (c.rank !== i + 1) v.push(`cards[${i}] rank ${c.rank} != ${i + 1}`); });
  f.also_passed.forEach((c, i) => {
    if (c.rank !== f.cards.length + i + 1) v.push(`also_passed[${i}] rank ${c.rank} does not continue after cards`);
    const full = f.cards.length >= ROTATION_MAX_CARDS;
    const pairFull = (perPair.get(pairKey(c.player_a_id, c.player_b_id)) ?? 0) >= ROTATION_MAX_CARDS_PER_PAIR;
    if (!full && !pairFull) v.push(`also_passed[${i}] was not cut by either cap`);
  });
  const seen = new Set<string>();
  for (const [where, list] of [['cards', f.cards], ['also_passed', f.also_passed]] as const) {
    list.forEach((c, i) => {
      const tag = `${where}[${i}]`;
      // Both adjusted and raw must be present numbers (the schema also requires them).
      if (typeof c.adjusted !== 'number' || typeof c.raw !== 'number') v.push(`${tag}: adjusted and raw must both be present`);
      if (c.minutes < floorOf(c.stat)) v.push(`${tag}: minutes ${c.minutes} < ${c.stat} floor ${floorOf(c.stat)}`);
      if (!c.passed_fdr) v.push(`${tag}: passed_fdr is false`);
      if (!(c.interval_low <= c.adjusted && c.adjusted <= c.interval_high)) v.push(`${tag}: adjusted outside its interval`);
      if (c.interval_low <= 0 && c.interval_high >= 0) v.push(`${tag}: interval includes zero`);
      if (c.player_a_id === c.player_b_id) v.push(`${tag}: pair is one player`);
      const on = [...c.explorer.on].sort().join('|');
      if (on !== pairKey(c.player_a_id, c.player_b_id) || c.explorer.off.length !== 0 || c.explorer.season !== f.season)
        v.push(`${tag}: explorer link does not open this pair's split`);
      const key = `${pairKey(c.player_a_id, c.player_b_id)}#${c.stat}`;
      if (seen.has(key)) v.push(`${tag}: duplicate pair x stat`);
      seen.add(key);
    });
  }
  f.near_qualifying.forEach((n, i) => {
    const floor = floorOf(n.stat);
    if (n.minutes >= floor) v.push(`near_qualifying[${i}]: minutes ${n.minutes} already meet the floor`);
    if (Math.abs(n.minutes + n.minutes_needed - floor) > MINUTE_TOL) v.push(`near_qualifying[${i}]: minutes_needed != floor - minutes`);
  });
  if (f.cards.length === 0 && !f.unavailable_reason) v.push('no cards but no unavailable_reason');
  if (f.cards.length > 0 && f.unavailable_reason !== null) v.push('unavailable_reason set while cards exist');
  return v;
}

export function mapViolations(f: RotationMapFile): string[] {
  const v: string[] = [];
  const ids = new Set(f.players.map((p) => p.player_id));
  for (const g of f.games) {
    const n = gameMinutes(g.periods);
    if (g.margin.length !== n) v.push(`game ${g.game_id}: margin has ${g.margin.length} minutes, want ${n}`);
    for (const p of g.players) {
      if (!ids.has(p.player_id)) v.push(`game ${g.game_id}: ${p.player_id} missing from season players[]`);
      if (p.on_court.length !== n) v.push(`game ${g.game_id}: ${p.player_id} on_court has ${p.on_court.length} minutes, want ${n}`);
    }
    for (let m = 0; m < n; m++) {
      const on = g.players.reduce((x, p) => x + (p.on_court[m] ?? 0), 0);
      if (Math.abs(on - 5) > SHARE_TOL) v.push(`game ${g.game_id} minute ${m + 1}: ${on.toFixed(3)} players on court`);
    }
  }
  // Season share = mean of per-game on_court for minutes 1..48; five on court per minute.
  for (let m = 0; m < REGULATION_MINUTES; m++) {
    const total = f.players.reduce((x, p) => x + p.share[m], 0);
    if (f.games.length && Math.abs(total - 5) > SHARE_TOL) v.push(`minute ${m + 1}: season shares sum to ${total.toFixed(3)}`);
  }
  const otGames = f.games.filter((g) => g.periods > 4);
  for (const p of f.players) {
    for (let m = 0; m < REGULATION_MINUTES; m++) {
      const per = f.games.map((g) => g.players.find((q) => q.player_id === p.player_id)?.on_court[m] ?? 0);
      const mean = per.reduce((a, b) => a + b, 0) / (per.length || 1);
      if (Math.abs(mean - p.share[m]) > SHARE_TOL) { v.push(`${p.player_id} minute ${m + 1}: share != mean of games`); break; }
    }
    if ((otGames.length === 0) !== (p.ot_share === null)) v.push(`${p.player_id}: ot_share null-ness does not match overtime games`);
  }
  return v;
}

export function indexViolations(f: RotationIndex): string[] {
  const v: string[] = [];
  if (new Set(f.teams.map((t) => t.team)).size !== f.teams.length) v.push('duplicate teams');
  const active = f.teams.filter((t) => t.pilot_active).map((t) => t.team).sort();
  if (active.join(',') !== [...ROTATION_PILOT_TEAMS].sort().join(',')) v.push(`pilot_active teams ${active} != ${ROTATION_PILOT_TEAMS}`);
  if (f.seasons[0] !== f.current_season) v.push('seasons[0] is not current_season');
  return v;
}

// ----------------------------------------------------------------------------
// Tests
// ----------------------------------------------------------------------------
describe('rotation contract: schemas and types', () => {
  it('lib/types.ts interfaces match the zod schemas', () => {
    expect(typeParity).toEqual([true, true, true, true, true, true]);
  });

  it('every fixture validates against its schema', () => {
    expect(RotationStintsFileSchema.safeParse(load('nyk_stints_2026-27.json')).success).toBe(true);
    expect(RotationCardsFileSchema.safeParse(load('nyk_cards.json')).success).toBe(true);
    expect(RotationCardsFileSchema.safeParse(load('lal_cards_empty.json')).success).toBe(true);
    expect(RotationMapFileSchema.safeParse(load('nyk_map.json')).success).toBe(true);
    expect(RotationIndexSchema.safeParse(load('index.json')).success).toBe(true);
  });

  it('schemas are strict: an unexpected key fails', () => {
    const bad = clone(cardsFixture) as unknown as Record<string, unknown>;
    bad.extra = 1;
    expect(RotationCardsFileSchema.safeParse(bad).success).toBe(false);
  });

  it('a card missing raw or adjusted fails the schema', () => {
    for (const k of ['raw', 'adjusted'] as const) {
      const bad = clone(cardsFixture);
      delete (bad.cards[0] as Partial<typeof bad.cards[0]>)[k];
      expect(RotationCardsFileSchema.safeParse(bad).success).toBe(false);
      const nul = clone(cardsFixture) as unknown as { cards: Record<string, unknown>[] };
      nul.cards[0][k] = null;
      expect(RotationCardsFileSchema.safeParse(nul).success).toBe(false);
    }
  });

  it('floors must name all 11 stats', () => {
    const bad = clone(cardsFixture);
    delete (bad.floors as Partial<typeof bad.floors>).usage;
    expect(RotationCardsFileSchema.safeParse(bad).success).toBe(false);
  });

  it('a stint lineup must have exactly five players', () => {
    const bad = clone(stintsFixture);
    bad.stints[0].lineup = bad.stints[0].lineup.slice(0, 4);
    expect(RotationStintsFileSchema.safeParse(bad).success).toBe(false);
  });
});

describe('rotation contract: stint file invariants', () => {
  it('the fixture passes every stint invariant', () => {
    expect(stintViolations(stintsFixture)).toEqual([]);
  });

  it('covers a regulation game and an overtime game', () => {
    expect(stintsFixture.games.map((g) => gameMinutes(g.periods)).sort()).toEqual([48, 53]);
  });

  it('negative: a missing stint breaks game length (48 + 5 x OT)', () => {
    const bad = clone(stintsFixture);
    bad.stints = bad.stints.filter((s) => s.stint_id !== '900000002-5-1');
    expect(stintViolations(bad).some((m) => m.includes('stint minutes'))).toBe(true);
  });

  it('negative: an overtime game counted as regulation breaks game length', () => {
    const bad = clone(stintsFixture);
    bad.games.find((g) => g.game_id === '900000002')!.periods = 4;
    expect(stintViolations(bad).some((m) => m.includes('stint minutes'))).toBe(true);
  });

  it('negative: an away stint left as the home margin is caught', () => {
    const bad = clone(stintsFixture);
    const s = bad.stints.find((x) => x.stint_id === '900000002-2-1')!; // away game, team_margin -1
    s.team_margin = -s.team_margin;
    expect(stintViolations(bad).some((m) => m.includes("this team's side"))).toBe(true);
  });

  it('negative: minutes that disagree with the clock are caught', () => {
    const bad = clone(stintsFixture);
    bad.stints[0].minutes += 1;
    expect(stintViolations(bad).some((m) => m.includes('minutes != clock span'))).toBe(true);
  });
});

describe('rotation contract: cards file invariants', () => {
  it('the cards fixture and the empty fixture pass every card invariant', () => {
    expect(cardViolations(cardsFixture)).toEqual([]);
    expect(cardViolations(emptyCardsFixture)).toEqual([]);
  });

  it('fixture constants match config.R', () => {
    for (const f of [cardsFixture, emptyCardsFixture]) {
      expect(f.fdr_q).toBe(ROTATION_FDR_Q);
      expect(f.bootstrap_n).toBe(ROTATION_BOOTSTRAP_N);
    }
  });

  it('the empty fixture explains itself and lists near-qualifying pairs', () => {
    expect(emptyCardsFixture.cards).toEqual([]);
    expect(emptyCardsFixture.unavailable_reason).toMatch(/\w{5,}/);
    expect(emptyCardsFixture.near_qualifying.length).toBeGreaterThan(0);
  });

  const distinctCard = (n: number) => {
    const c = clone(cardsFixture.cards[2]);
    c.player_a_id = String(9100100 + 2 * n);
    c.player_b_id = String(9100101 + 2 * n);
    c.explorer.on = [c.player_a_id, c.player_b_id];
    return c;
  };

  it('negative: more than 9 cards fails', () => {
    const bad = clone(cardsFixture);
    bad.also_passed = [];
    while (bad.cards.length < ROTATION_MAX_CARDS + 1) bad.cards.push(distinctCard(bad.cards.length));
    bad.cards.forEach((c, i) => { c.rank = i + 1; });
    expect(cardViolations(bad).some((m) => m.includes(`> ${ROTATION_MAX_CARDS}`))).toBe(true);
  });

  it('negative: more than 3 cards for one pair fails', () => {
    const bad = clone(cardsFixture);
    const promoted = bad.also_passed.shift()!; // a 4th card for the 9000001|9000002 pair
    promoted.rank = bad.cards.length + 1;
    bad.cards.push(promoted);
    expect(cardViolations(bad).some((m) => m.includes(`> ${ROTATION_MAX_CARDS_PER_PAIR}`))).toBe(true);
  });

  it("negative: a card under its stat's floor fails (per-stat floor, not the default)", () => {
    const bad = clone(cardsFixture);
    const ts = bad.cards.find((c) => c.stat === 'ts_pct')!;
    ts.minutes = bad.floors.ts_pct - 1; // 199 < 200
    expect(cardViolations(bad).some((m) => m.includes('ts_pct floor'))).toBe(true);
    const ok = clone(cardsFixture);
    ok.cards.find((c) => c.stat === 'ts_pct')!.minutes = 250; // under the 300 default, over its own 200 floor
    expect(cardViolations(ok)).toEqual([]);
  });

  it('negative: a floor below the 100-minute minimum fails', () => {
    const bad = clone(cardsFixture);
    bad.floors.usage = ROTATION_FLOOR_MINUTES_MIN - 1;
    expect(cardViolations(bad).some((m) => m.includes('floor usage'))).toBe(true);
  });

  it('negative: adjusted or raw missing fails the invariant check too', () => {
    const bad = clone(cardsFixture) as unknown as { cards: Record<string, unknown>[] };
    delete bad.cards[0].raw;
    expect(cardViolations(bad as unknown as RotationCardsFile).some((m) => m.includes('adjusted and raw'))).toBe(true);
  });

  it('negative: an interval that includes zero, or passed_fdr false, fails', () => {
    const a = clone(cardsFixture);
    a.cards[0].interval_low = -0.5;
    expect(cardViolations(a).some((m) => m.includes('includes zero'))).toBe(true);
    const b = clone(cardsFixture);
    b.cards[0].passed_fdr = false;
    expect(cardViolations(b).some((m) => m.includes('passed_fdr'))).toBe(true);
  });

  it('negative: no cards without an unavailable_reason fails', () => {
    const bad = clone(emptyCardsFixture);
    bad.unavailable_reason = null;
    expect(cardViolations(bad)).toContain('no cards but no unavailable_reason');
  });

  it('negative: an also_passed entry not cut by either cap fails', () => {
    const bad = clone(cardsFixture);
    bad.cards = bad.cards.filter((c) => c.stat !== 'tov_rate'); // pair now has 2 cards, room left
    bad.also_passed[0].rank = bad.cards.length + 1;
    expect(cardViolations(bad).some((m) => m.includes('not cut by either cap'))).toBe(true);
  });

  it('negative: an explorer link for a different split fails', () => {
    const bad = clone(cardsFixture);
    bad.cards[0].explorer.on = [bad.cards[0].player_a_id];
    expect(cardViolations(bad).some((m) => m.includes('explorer link'))).toBe(true);
  });

  it('negative: near-qualifying minutes_needed must be floor - minutes', () => {
    const bad = clone(cardsFixture);
    bad.near_qualifying[0].minutes_needed += 10;
    expect(cardViolations(bad).some((m) => m.includes('minutes_needed'))).toBe(true);
  });
});

describe('rotation contract: map file invariants', () => {
  it('the map fixture passes every map invariant', () => {
    expect(mapViolations(mapFixture)).toEqual([]);
  });

  it("the map's games agree with the stint fixture's final margins", () => {
    for (const g of mapFixture.games) {
      const s = stintsFixture.games.find((x) => x.game_id === g.game_id)!;
      expect(g.margin.at(-1)).toBe(s.team_points - s.opponent_points);
    }
  });

  it('negative: an overtime game missing its overtime minutes fails', () => {
    const bad = clone(mapFixture);
    const g = bad.games.find((x) => x.periods === 5)!;
    g.margin = g.margin.slice(0, 48);
    expect(mapViolations(bad).some((m) => m.includes('margin has 48 minutes'))).toBe(true);
  });

  it('negative: six players on court in a minute fails', () => {
    const bad = clone(mapFixture);
    const g = bad.games[0];
    const benched = g.players.find((p) => p.on_court[0] === 0)!;
    benched.on_court[0] = 1;
    expect(mapViolations(bad).some((m) => m.includes('players on court'))).toBe(true);
  });
});

describe('rotation contract: index file invariants', () => {
  it('the index fixture passes, with NYK and LAL the only active pilots', () => {
    expect(indexViolations(indexFixture)).toEqual([]);
  });

  it('negative: a third active team fails', () => {
    const bad = clone(indexFixture);
    bad.teams.find((t) => t.team === 'BOS')!.pilot_active = true;
    expect(indexViolations(bad).some((m) => m.includes('pilot_active'))).toBe(true);
  });

  it('negative: a 29-team index fails the schema', () => {
    const bad = clone(indexFixture);
    bad.teams.pop();
    expect(RotationIndexSchema.safeParse(bad).success).toBe(false);
  });
});
