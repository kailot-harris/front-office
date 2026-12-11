import { describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import * as nbaLiveWp from '@/components/fo-shared/live/wp/nbaLiveWp';
import * as nflLiveWp from '@/components/fo-shared/live/wp/nflLiveWp';
import * as nflSituationWp from '@/components/fo-shared/live/wp/nflSituationWp';
import * as wnbaLiveWp from '@/components/fo-shared/live/wp/wnbaLiveWp';

/**
 * Live win-probability parity (front-office#352; WNBA cases front-office#401). SYNCED FILE: source
 * front-office/shared-ui/_test/, copied by front-office/tools/sync-fo-shared-ui.mjs.
 * Never edit a sport repo copy.
 *
 * Runs this app's synced copy of the shared models on the golden fixture
 * (components/fo-shared/live/wp/_fixtures/parity.json): every value must match the sport
 * TypeScript's output exactly. The aggregator runs the same fixture against its source
 * (node --test tools/test_live_wp_parity.mjs) and the landing page loads the same files,
 * so every copy shows the same number for the same game state.
 */
interface Case {
  module: 'nbaLiveWp' | 'nflLiveWp' | 'nflSituationWp' | 'wnbaLiveWp';
  id: string;
  fn: string;
  args: unknown[];
  expected: unknown;
  missing?: string;
  why?: string;
}
interface Fixture {
  nba: { cases: Case[] };
  wnba: { cases: Case[] };
  nfl: { models: Record<string, unknown>; cases: Case[]; validation: { id: string; model?: string; raw?: unknown; ok: boolean; parsed_equals_raw?: boolean; parsed?: unknown }[] };
}

const FIXTURE = path.resolve(__dirname, '../../components/fo-shared/live/wp/_fixtures/parity.json');
const fixture = JSON.parse(readFileSync(FIXTURE, 'utf8')) as Fixture;
const MODULES = { nbaLiveWp, nflLiveWp, nflSituationWp, wnbaLiveWp } as unknown as Record<Case['module'], Record<string, (...a: unknown[]) => unknown>>;

/** Exact equality: numbers with ===, objects and arrays key by key. */
function same(a: unknown, b: unknown): boolean {
  if (typeof a === 'number' || typeof b === 'number') return a === b;
  if (a === null || b === null || typeof a !== 'object' || typeof b !== 'object') return a === b;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const ra = a as Record<string, unknown>;
  const rb = b as Record<string, unknown>;
  const ka = Object.keys(ra).filter((k) => ra[k] !== undefined).sort();
  const kb = Object.keys(rb).filter((k) => rb[k] !== undefined).sort();
  return ka.length === kb.length && ka.every((k, i) => k === kb[i] && same(ra[k], rb[k]));
}

const models: Record<string, nflSituationWp.LiveWpModel> = {};
for (const [k, raw] of Object.entries(fixture.nfl.models)) {
  const r = nflSituationWp.parseLiveWpModel(raw);
  if (!r.ok) throw new Error(`model ${k}: ${r.error}`);
  models[k] = r.model;
}
const resolveArg = (a: unknown): unknown => {
  if (a && typeof a === 'object' && '$model' in a) return models[(a as { $model: string }).$model];
  if (a && typeof a === 'object' && '$epTable' in a) return models[(a as { $epTable: string }).$epTable].ep_table;
  return a;
};
const cases = [...fixture.nba.cases, ...fixture.nfl.cases, ...fixture.wnba.cases];

describe('shared live win probability matches the sport TypeScript (parity.json)', () => {
  it('has at least 30 game states per sport', () => {
    expect(fixture.nba.cases.filter((c) => c.fn === 'liveHomeWp' && !c.missing).length).toBeGreaterThanOrEqual(30);
    expect(fixture.nfl.cases.filter((c) => (c.fn === 'liveHomeWp' || c.fn === 'situationHomeWp') && !c.missing).length).toBeGreaterThanOrEqual(30);
    expect(fixture.wnba.cases.filter((c) => c.fn === 'liveHomeWp' && !c.missing).length).toBeGreaterThanOrEqual(30);
  });

  it.each(cases.map((c) => [c.id, c] as const))('%s', (_id, c) => {
    const fn = MODULES[c.module][c.fn];
    expect(typeof fn).toBe('function');
    const args = c.args.map(resolveArg);
    const exp = c.expected as { $throws?: string } | null;
    if (exp && typeof exp === 'object' && '$throws' in exp) {
      expect(() => fn(...args)).toThrow();
      return;
    }
    const got = fn(...args);
    if (c.missing) expect(got).toBeNull();
    expect(same(got, c.expected), `got ${JSON.stringify(got)}, expected ${JSON.stringify(c.expected)}`).toBe(true);
  });

  it('parseLiveWpModel accepts exactly what the sport zod schema accepted', () => {
    for (const v of fixture.nfl.validation) {
      const raw = v.model ? fixture.nfl.models[v.model] : v.raw;
      const r = nflSituationWp.parseLiveWpModel(raw);
      expect(r.ok, v.id).toBe(v.ok);
      if (r.ok) expect(r.model, v.id).toEqual(v.parsed_equals_raw ? raw : v.parsed);
    }
  });
});
