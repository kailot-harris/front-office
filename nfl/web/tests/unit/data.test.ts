/**
 * Unit tests for `lib/data.ts` — the single I/O boundary of the whole app.
 *
 * Every page is a server component that calls one of these getters at build
 * time, so a throw here is a failed `next build`, not a runtime error page.
 */
import { afterEach, describe, expect, it, vi } from 'vitest';
import fs from 'fs';
import * as data from '../../lib/data';
import { DATASET_FILES } from '../helpers/datasets';
import synthetic from '../fixtures/live/wp_model_synthetic.json';

afterEach(() => vi.restoreAllMocks());

describe('every getter reads its file and returns parsed data', () => {
  const getters = Object.keys(DATASET_FILES) as Array<keyof typeof DATASET_FILES>;
  const parameterizedGetters = ['getGameDetail'];
  // Live companion: read sidecar files (live_params.json, nfl_team_crosswalk.json,
  // optional live_wp_model.json, live_qb_rosters.json, live_accountability.json,
  // live_season_lines.json), checked below.
  const liveGetters = [
    'getLiveEventIds', 'getLiveParams', 'getLiveWpModel', 'getLiveQbRosters',
    'getLiveAccountability', 'getLiveSeasonLines',
  ];
  // Subfolder datasets, not top-level manifest members: defence/defence_deterrence.json
  // (front-office#339; its contract is defence_deterrence.contract.test.ts) and
  // rushing/rushing_index.json (front-office#340; rusher_lanes.contract.test.ts) and
  // coverage/coverage_index.json (front-office#341; coverage_defenders.contract.test.ts).
  const subfolderGetters = ['getDefenceDeterrence', 'getRushingIndex', 'getCoverageIndex'];
  // The Defense page (front-office#292) composes four of the files above.
  const composedGetters = ['getDefensePageData'];
  // Percentile and z-score blocks (front-office#386): sidecars read by the Players page and
  // the methodology page; shape in schemas.ts, rules in the deploy's gate 7.
  const standardScoresGetters = ['getQbProfileScores', 'getStandardScoresBlock'];

  it.each(getters)('%s() does not throw', (name) => {
    const fn = data[name] as () => unknown;
    expect(typeof fn, `lib/data.ts does not export ${name}`).toBe('function');
    expect(() => fn()).not.toThrow();
    expect(fn()).toBeTruthy();
  });

  it('exports exactly the getters the pages import, and no more', () => {
    const exported = Object.keys(data).filter((k) => typeof (data as Record<string, unknown>)[k] === 'function').sort();
    expect(exported).toEqual([...getters, ...parameterizedGetters, ...liveGetters, ...subfolderGetters, ...composedGetters, ...standardScoresGetters].sort());
  });

  it('getGameDetail returns envelope or null', () => {
    expect(typeof data.getGameDetail).toBe('function');
    const existing = data.getGameDetail('2026_01_ARI_LAC');
    expect(existing).toBeTruthy();
    expect(existing?.game_id).toBe('2026_01_ARI_LAC');
    const missing = data.getGameDetail('nonexistent_game_id');
    expect(missing).toBeNull();
  });

  it('getDefenceDeterrence reads defence/defence_deterrence.json', () => {
    expect(data.getDefenceDeterrence()?.teams.length).toBe(32);
  });

  it('getDefensePageData composes the four defensive files', () => {
    const d = data.getDefensePageData();
    expect(d?.leaders?.cards.length).toBeGreaterThan(0);
    expect(d?.coverage?.players.length).toBeGreaterThan(0);
    expect(d?.teams.length).toBe(32);
    expect(d?.deterrence?.teams.length).toBe(32);
    expect(d?.generated_at).toBeTruthy();
  });

  it('getCoverageIndex reads coverage/coverage_index.json', () => {
    expect(data.getCoverageIndex()?.players.length).toBeGreaterThan(0);
  });

  it('getRushingIndex reads rushing/rushing_index.json', () => {
    expect(data.getRushingIndex()?.rushers.length).toBeGreaterThan(0);
  });

  it('getStandingsData returns the dataset wrapper, not a bare array', () => {
    const d = data.getStandingsData();
    expect(Array.isArray(d)).toBe(false);
    expect(d.teams.length).toBeGreaterThan(0);
  });

  it('getTeamEpaProfiles returns a bare array, not a wrapper', () => {
    expect(Array.isArray(data.getTeamEpaProfiles())).toBe(true);
  });

  it('repeated calls return equal data (no mutation between reads)', () => {
    expect(data.getStandingsData()).toEqual(data.getStandingsData());
  });
});

describe('error handling when a dataset is absent', () => {
  it('throws a message naming the file and the fix', () => {
    vi.spyOn(fs, 'existsSync').mockReturnValue(false);
    expect(() => data.getStandingsData()).toThrow(/standings_projections\.json/);
    expect(() => data.getStandingsData()).toThrow(/export_web_datasets\.R/);
  });

  it('surfaces malformed JSON rather than returning a partial object', () => {
    vi.spyOn(fs, 'existsSync').mockReturnValue(true);
    vi.spyOn(fs, 'readFileSync').mockReturnValue('{ "teams": [' as never);
    expect(() => data.getStandingsData()).toThrow();
  });
});

describe('live companion getters', () => {
  it('reads the live win-probability spread and the ESPN event ids', () => {
    const p = data.getLiveParams();
    expect(p.sigma).toBeGreaterThan(0);
    expect(typeof p.modelVersion).toBe('string');
    const ids = data.getLiveEventIds();
    const entries = Object.entries(ids);
    expect(entries.length).toBeGreaterThan(0);
    for (const [gameId, ev] of entries) {
      expect(gameId).toMatch(/^\d{4}_\d{2}_[A-Z]+_[A-Z]+$/);
      expect(ev).toMatch(/^\d+$/);
    }
  });
});

describe('getLiveWpModel (situation-aware live WP, optional file)', () => {
  it('never throws, and returns null or a validated model for the real public/data', () => {
    expect(() => data.getLiveWpModel()).not.toThrow();
    const m = data.getLiveWpModel();
    if (m !== null) expect(['shipped', 'not_shipped']).toContain(m.status);
  });
  it('returns null when the file is absent', () => {
    vi.spyOn(fs, 'existsSync').mockReturnValue(false);
    expect(data.getLiveWpModel()).toBeNull();
  });
  it('returns the validated model when the file passes the contract', () => {
    vi.spyOn(console, 'error').mockImplementation(() => {});
    vi.spyOn(fs, 'existsSync').mockReturnValue(true);
    vi.spyOn(fs, 'readFileSync').mockReturnValue(JSON.stringify(synthetic.model) as never);
    expect(data.getLiveWpModel()?.selected_family).toBe('logistic');
  });
  it('returns null for malformed JSON or a payload that fails the contract', () => {
    vi.spyOn(console, 'error').mockImplementation(() => {});
    vi.spyOn(fs, 'existsSync').mockReturnValue(true);
    const read = vi.spyOn(fs, 'readFileSync').mockReturnValue('{ "schema_version": ' as never);
    expect(data.getLiveWpModel()).toBeNull();
    read.mockReturnValue(JSON.stringify({ ...synthetic.model, status: 'shipped', gate: { passed: false } }) as never);
    expect(data.getLiveWpModel()).toBeNull();
  });
});

describe('getLiveSeasonLines', () => {
  it('reads the season lines, keyed by ESPN athlete id', () => {
    const lines = data.getLiveSeasonLines();
    expect(lines).not.toBeNull();
    expect(Object.keys(lines!).length).toBeGreaterThan(100);
    for (const id of Object.keys(lines!).slice(0, 20)) expect(id).toMatch(/^\d+$/);
  });

  it('returns null when the file is absent', () => {
    vi.spyOn(fs, 'existsSync').mockReturnValue(false);
    expect(data.getLiveSeasonLines()).toBeNull();
  });

  it('returns null on a malformed or wrong-shaped file, so the tab says so', () => {
    vi.spyOn(fs, 'existsSync').mockReturnValue(true);
    const read = vi.spyOn(fs, 'readFileSync').mockReturnValue('{ "players": [' as never);
    expect(data.getLiveSeasonLines()).toBeNull();
    // Valid JSON, but not the columnar block the exporter writes.
    read.mockReturnValue('{ "schema_version": 1, "players": { "espn_athlete_id": ["1"] } }' as never);
    expect(data.getLiveSeasonLines()).toBeNull();
  });
});

describe('getLiveQbRosters', () => {
  it('reads the live QB rosters when the file is valid', () => {
    const r = data.getLiveQbRosters();
    expect(r).not.toBeNull();
    expect(Object.keys(r!.teams).length).toBe(32);
  });

  it('returns null when the file is absent', () => {
    vi.spyOn(fs, 'existsSync').mockReturnValue(false);
    expect(data.getLiveQbRosters()).toBeNull();
  });

  it('returns null when the file is malformed or breaks the contract', () => {
    vi.spyOn(fs, 'existsSync').mockReturnValue(true);
    const read = vi.spyOn(fs, 'readFileSync').mockReturnValue('{ "teams": [' as never);
    expect(data.getLiveQbRosters()).toBeNull();
    read.mockReturnValue('{ "schema_version": 1, "status": "shipped" }' as never);
    expect(data.getLiveQbRosters()).toBeNull();
  });
});
