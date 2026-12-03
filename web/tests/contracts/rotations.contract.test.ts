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
 * The invariant checkers live in rotationInvariants.ts and return a list of
 * violations (empty = pass), so the real-file runner (rotation-files.test.ts)
 * and the publish gate reuse the same rules.
 */
import fs from 'fs';
import path from 'path';
import { describe, it, expect } from 'vitest';
import type { z } from 'zod';
import {
  RotationCardsFileSchema,
  RotationEstimatesFileSchema,
  RotationIndexSchema,
  RotationLeagueEstimateRowSchema,
  RotationLeagueEstimatesFileSchema,
  RotationMapFileSchema,
  RotationStintsFileSchema,
  ROTATION_STAT_KEYS,
} from './schemas';
import type {
  RotationCardsFile,
  RotationEstimatesFile,
  RotationIndex,
  RotationLeagueEstimateRow,
  RotationLeagueEstimatesFile,
  RotationMapFile,
  RotationStintsFile,
} from '@/lib/types';
import {
  ROTATION_BOOTSTRAP_N,
  ROTATION_FDR_Q,
  ROTATION_FLOOR_MINUTES_MIN,
  ROTATION_LEAGUE_TOP_N,
  ROTATION_MAX_CARDS,
  ROTATION_MAX_CARDS_PER_PAIR,
  ROTATION_STAT_CATEGORY,
  cardViolations,
  estimateViolations,
  estimatesVsCardsViolations,
  gameMinutes,
  indexViolations,
  leagueEstimatesViolations,
  mapViolations,
  stintViolations,
} from './rotationInvariants';
import {
  ROTATION_ESTIMATE_MINUTES_DEFAULT as CONFIG_EST_DEFAULT,
  ROTATION_ESTIMATE_MINUTES_OPTIONS as CONFIG_EST_OPTIONS,
  ROTATION_MAX_CARDS as CONFIG_MAX_CARDS,
  ROTATION_STAT_META,
} from '@/lib/rotationsConfig';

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

  it('categories mirror config.R and lib/rotationsConfig.ts: Style exactly where better is null', () => {
    for (const k of Object.keys(ROTATION_STAT_META) as (keyof typeof ROTATION_STAT_META)[]) {
      expect(ROTATION_STAT_META[k].category).toBe(ROTATION_STAT_CATEGORY[k]);
      expect(ROTATION_STAT_META[k].category === 'style').toBe(ROTATION_STAT_META[k].better === null);
    }
    expect(Object.entries(ROTATION_STAT_CATEGORY).filter(([, c]) => c === 'style').map(([k]) => k).sort()).toEqual(
      ['ast_rate', 'shot_mix', 'usage'],
    );
    expect([CONFIG_MAX_CARDS, ROTATION_MAX_CARDS, ROTATION_MAX_CARDS_PER_PAIR]).toEqual([9, 9, 3]);
  });

  it('the fixtures hold Impact stats only: no Style card, also-passed or near-qualifying entry', () => {
    for (const f of [cardsFixture, emptyCardsFixture]) {
      for (const c of [...f.cards, ...f.also_passed, ...f.near_qualifying]) expect(ROTATION_STAT_CATEGORY[c.stat]).toBe('impact');
    }
  });

  it('negative: a Style card, also-passed or near-qualifying entry fails', () => {
    const a = clone(cardsFixture);
    a.cards[2].stat = 'usage';
    expect(cardViolations(a).some((m) => m.includes('cards[2]: usage is a Style stat'))).toBe(true);
    const b = clone(cardsFixture);
    b.also_passed[0].stat = 'ast_rate';
    expect(cardViolations(b).some((m) => m.includes('also_passed[0]: ast_rate is a Style stat'))).toBe(true);
    const c = clone(cardsFixture);
    c.near_qualifying[0].stat = 'shot_mix';
    expect(cardViolations(c).some((m) => m.includes('near_qualifying[0]: shot_mix is a Style stat'))).toBe(true);
  });

  it('negative: a category field on a card or also-passed entry fails the schema', () => {
    const a = clone(cardsFixture) as unknown as { cards: Record<string, unknown>[] };
    a.cards[0].category = 'impact';
    expect(RotationCardsFileSchema.safeParse(a).success).toBe(false);
    const b = clone(cardsFixture) as unknown as { also_passed: Record<string, unknown>[] };
    b.also_passed[0].category = 'impact';
    expect(RotationCardsFileSchema.safeParse(b).success).toBe(false);
  });

  it('ranks run 1..n over the cards and continue over also_passed', () => {
    expect(cardsFixture.cards.map((c) => c.rank)).toEqual([1, 2, 3, 4]);
    expect(cardsFixture.also_passed.map((c) => c.rank)).toEqual([5]);
    const bad = clone(cardsFixture);
    bad.also_passed[0].rank = 1; // a restart, as in the withdrawn per-category ranks
    expect(cardViolations(bad).some((m) => m.includes('does not continue after cards'))).toBe(true);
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
  it('the index fixture passes, with two of the 30 live teams active', () => {
    expect(indexViolations(indexFixture)).toEqual([]);
    expect(indexFixture.teams.filter((t) => t.pilot_active)).toHaveLength(2);
  });

  it('the index fixture lists the current season only (stints are published for it alone)', () => {
    expect(indexFixture.seasons).toEqual([indexFixture.current_season]);
  });

  it('an index with all 30 teams active passes', () => {
    const all = clone(indexFixture);
    for (const t of all.teams) t.pilot_active = true;
    expect(indexViolations(all)).toEqual([]);
  });

  it('negative: an active team outside ROTATION_PILOT_TEAMS fails', () => {
    const bad = clone(indexFixture);
    bad.teams[0] = { ...bad.teams[0], team: 'XYZ' as RotationIndex['teams'][number]['team'], pilot_active: true };
    expect(indexViolations(bad).some((m) => m.includes('pilot_active'))).toBe(true);
  });

  it('negative: a 29-team index fails the schema', () => {
    const bad = clone(indexFixture);
    bad.teams.pop();
    expect(RotationIndexSchema.safeParse(bad).success).toBe(false);
  });
});

// ----------------------------------------------------------------------------
// Estimates file (ranked-estimates spec, #294): rotations/<team>_estimates.json
// ----------------------------------------------------------------------------
describe('rotation contract: estimates file', () => {
  const est = (): RotationEstimatesFile =>
    RotationEstimatesFileSchema.parse(load('nyk_estimates.json')) as RotationEstimatesFile;
  type EP = [Fits<z.infer<typeof RotationEstimatesFileSchema>, RotationEstimatesFile>,
    Fits<z.infer<typeof RotationEstimatesFileSchema>['options'][number]['estimates'][number], RotationEstimatesFile['options'][number]['estimates'][number]>];
  const estParity: EP = [true, true];

  it('lib/types.ts matches the schema and the fixture passes every invariant', () => {
    expect(estParity).toEqual([true, true]);
    expect(estimateViolations(est())).toEqual([]);
    expect(estimatesVsCardsViolations(est(), cardsFixture)).toEqual([]);
    expect(est().minutes_options).toEqual([...CONFIG_EST_OPTIONS]);
    expect(est().minutes_default).toBe(CONFIG_EST_DEFAULT);
  });

  it('negative: an unknown key or a non-boolean flag fails the schema', () => {
    const a = clone(est()) as unknown as { options: { estimates: Record<string, unknown>[] }[] };
    a.options[0].estimates[0].rank = 1;
    expect(RotationEstimatesFileSchema.safeParse(a).success).toBe(false);
    const b = clone(est()) as unknown as { options: { estimates: Record<string, unknown>[] }[] };
    b.options[0].estimates[0].strong = 'yes';
    expect(RotationEstimatesFileSchema.safeParse(b).success).toBe(false);
  });

  it('negative: estimate outside its interval, wrong clear_of_zero, strong without clear_of_zero', () => {
    const a = est(); a.options[0].estimates[0].adjusted = 99;
    expect(estimateViolations(a).some((m) => m.includes('outside its interval'))).toBe(true);
    const b = est(); b.options[0].estimates[0].clear_of_zero = false;
    expect(estimateViolations(b).some((m) => m.includes('clear_of_zero disagrees'))).toBe(true);
    const c = est();
    const row = c.options[0].estimates.find((e) => !e.clear_of_zero && e.stat_category === 'impact')!;
    row.strong = true;
    expect(estimateViolations(c).some((m) => m.includes('strong without clear_of_zero'))).toBe(true);
  });

  it('negative: a Style row with p_adjusted or strong, counts that disagree, wrong options', () => {
    const a = est();
    a.options[0].estimates.find((e) => e.stat_category === 'style')!.p_adjusted = 0.5;
    expect(estimateViolations(a).some((m) => m.includes('null for a Style row'))).toBe(true);
    const b = est(); b.options[1].strong += 1;
    expect(estimateViolations(b).some((m) => m.includes('strong count'))).toBe(true);
    const c = est(); c.minutes_options = [100, 300, 450];
    expect(estimateViolations(c).some((m) => m.includes('minutes_options'))).toBe(true);
    const d = est(); d.options[2].estimates[0].minutes = 400;
    expect(estimateViolations(d).some((m) => m.includes('under 450'))).toBe(true);
  });

  it('negative: a card missing from an option it clears, or minutes that disagree', () => {
    const a = est();
    a.options[1].estimates = a.options[1].estimates.filter((e) => e.stat !== 'def_rating');
    expect(estimatesVsCardsViolations(a, cardsFixture).some((m) => m.includes('missing from the 250-minute option'))).toBe(true);
    const b = est();
    for (const o of b.options) for (const e of o.estimates) if (e.player_b_id === '9000004') e.minutes = 470;
    expect(estimatesVsCardsViolations(b, cardsFixture).some((m) => m.includes('cards file 455'))).toBe(true);
  });
});

// ----------------------------------------------------------------------------
// League estimates file (League summary grid, #294): rotations/league_estimates.json
// ----------------------------------------------------------------------------
describe('rotation contract: league_estimates.json', () => {
  type LEP = [
    Fits<z.infer<typeof RotationLeagueEstimatesFileSchema>, RotationLeagueEstimatesFile>,
    Fits<z.infer<typeof RotationLeagueEstimateRowSchema>, RotationLeagueEstimateRow>,
  ];
  const leParity: LEP = [true, true];

  const makeLeague = (): RotationLeagueEstimatesFile => {
    const est = RotationEstimatesFileSchema.parse(load('nyk_estimates.json')) as RotationEstimatesFile;
    return {
      generated_at: est.generated_at,
      season: est.season,
      top_n: ROTATION_LEAGUE_TOP_N,
      minutes_options: [...est.minutes_options],
      minutes_default: est.minutes_default,
      missing_teams: ['ATL', 'BOS'],
      options: est.options.map((o) => {
        const stats = {} as RotationLeagueEstimatesFile['options'][number]['stats'];
        for (const st of ROTATION_STAT_KEYS) {
          const rows = o.estimates
            .filter((r) => r.stat === st && r.clear_of_zero)
            .map((r) => ({ team: 'NYK', ...r }))
            .sort((a, b) => Math.abs(b.adjusted) - Math.abs(a.adjusted));
          stats[st] = { total_clear: rows.length, rows: rows.slice(0, ROTATION_LEAGUE_TOP_N) };
        }
        return { min_minutes: o.min_minutes, stats };
      }),
    };
  };

  it('lib/types.ts matches the schema and valid league_estimates passes every invariant', () => {
    expect(leParity).toEqual([true, true]);
    const le = makeLeague();
    expect(RotationLeagueEstimatesFileSchema.safeParse(le).success).toBe(true);
    expect(leagueEstimatesViolations(le)).toEqual([]);
  });

  it('negative: unexpected key or non-clear_of_zero row or wrong ordering fails', () => {
    const a = clone(makeLeague()) as unknown as Record<string, unknown>;
    a.extra = 1;
    expect(RotationLeagueEstimatesFileSchema.safeParse(a).success).toBe(false);

    const b = makeLeague();
    b.options[0].stats.net_rating.rows[0].clear_of_zero = false;
    expect(leagueEstimatesViolations(b).some((m) => m.includes('clear_of_zero must be true'))).toBe(true);

    const c = makeLeague();
    c.options[0].stats.net_rating.total_clear = 0;
    expect(leagueEstimatesViolations(c).some((m) => m.includes('total_clear'))).toBe(true);

    const d = makeLeague();
    d.options[0].stats.net_rating.rows.push({
      ...d.options[0].stats.net_rating.rows[0],
      team: 'LAL',
      adjusted: 99,
      interval_low: 90,
      interval_high: 105,
    });
    d.options[0].stats.net_rating.total_clear += 1;
    expect(leagueEstimatesViolations(d).some((m) => m.includes('abs(adjusted) descending'))).toBe(true);
  });
});
