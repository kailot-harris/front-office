/**
 * Build-time rotation loaders (NBA_analytics#298): missing files are null, only
 * the requested team's file is read, and live-team slugs come from index.json.
 * Uses a temp directory; the fixtures are copied there for the test only.
 */
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  getRotationPilotSlugs,
  readRotationCards,
  readRotationIndex,
  readRotationLeagueEstimates,
  readRotationMap,
} from '@/lib/rotationsData';
import { ROTATION_PILOT_TEAM_SLUGS_FALLBACK } from '@/lib/rotationsConfig';

const FIXTURES = path.join(process.cwd(), 'tests', 'fixtures', 'rotations');
let dir: string;
let empty: string;

beforeAll(() => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'rotations-'));
  empty = fs.mkdtempSync(path.join(os.tmpdir(), 'rotations-empty-'));
  fs.copyFileSync(path.join(FIXTURES, 'index.json'), path.join(dir, 'index.json'));
  fs.copyFileSync(path.join(FIXTURES, 'nyk_cards.json'), path.join(dir, 'nyk_cards.json'));
  fs.copyFileSync(path.join(FIXTURES, 'nyk_map.json'), path.join(dir, 'nyk_map.json'));
});

afterAll(() => {
  fs.rmSync(dir, { recursive: true, force: true });
  fs.rmSync(empty, { recursive: true, force: true });
});

describe('rotation loaders', () => {
  it('return null when files are missing and fall back to all 30 team slugs', async () => {
    expect(await readRotationIndex(empty)).toBeNull();
    expect(await readRotationCards('nyk', empty)).toBeNull();
    const fallback = await getRotationPilotSlugs(empty);
    expect(fallback).toEqual([...ROTATION_PILOT_TEAM_SLUGS_FALLBACK]);
    expect(fallback).toHaveLength(30);
  });

  it('read live-team slugs from index.json when present (the fixture lists two)', async () => {
    expect((await getRotationPilotSlugs(dir)).sort()).toEqual(['lal', 'nyk']);
  });

  it('read only the requested team cards file', async () => {
    expect((await readRotationCards('nyk', dir))?.team).toBe('NYK');
    expect(await readRotationCards('lal', dir)).toBeNull();
    expect(await readRotationCards('../index', dir)).toBeNull();
  });

  it('read only the requested team map file and return null when it is missing', async () => {
    expect(await readRotationMap('nyk', empty)).toBeNull();
    const map = await readRotationMap('nyk', dir);
    expect(map?.team).toBe('NYK');
    expect(map?.players).toHaveLength(7);
    expect(await readRotationMap('lal', dir)).toBeNull();
    expect(await readRotationMap('../index', dir)).toBeNull();
  });

  it('read league_estimates.json when present and return null when missing or invalid', async () => {
    expect(await readRotationLeagueEstimates(empty)).toBeNull();

    const est = JSON.parse(fs.readFileSync(path.join(FIXTURES, 'nyk_estimates.json'), 'utf8'));
    const leaguePayload = {
      generated_at: est.generated_at,
      season: est.season,
      top_n: 8,
      minutes_options: est.minutes_options,
      minutes_default: est.minutes_default,
      missing_teams: ['ATL'],
      options: est.options.map((o: { min_minutes: number; estimates: Array<{ stat: string; clear_of_zero: boolean }> }) => ({
        min_minutes: o.min_minutes,
        stats: Object.fromEntries(
          [
            'net_rating', 'off_rating', 'def_rating', 'ast_rate', 'ts_pct',
            'shot_mix', 'tov_rate', 'oreb_rate', 'dreb_rate', 'usage', 'opp_efg_pct',
          ].map((stat) => {
            const rows = o.estimates
              .filter((r) => r.stat === stat && r.clear_of_zero)
              .map((r) => ({ team: 'NYK', ...r }));
            return [stat, { total_clear: rows.length, rows: rows.slice(0, 8) }];
          }),
        ),
      })),
    };
    fs.writeFileSync(path.join(dir, 'league_estimates.json'), JSON.stringify(leaguePayload));
    const loaded = await readRotationLeagueEstimates(dir);
    expect(loaded).not.toBeNull();
    expect(loaded?.season).toBe(est.season);
    expect(loaded?.missing_teams).toEqual(['ATL']);
    expect(loaded?.options[0].stats.net_rating.rows[0].team).toBe('NYK');

    const badDir = fs.mkdtempSync(path.join(os.tmpdir(), 'rotations-bad-'));
    try {
      fs.writeFileSync(path.join(badDir, 'league_estimates.json'), '{bad json');
      expect(await readRotationLeagueEstimates(badDir)).toBeNull();
    } finally {
      fs.rmSync(badDir, { recursive: true, force: true });
    }
  });

  it('no published rotation file carries the test-only fixture players', () => {
    const published = path.join(process.cwd(), 'public', 'data', 'rotations');
    const files = fs.existsSync(published) ? fs.readdirSync(published) : [];
    for (const f of files) {
      expect(fs.readFileSync(path.join(published, f), 'utf8')).not.toMatch(/Test Guard/);
    }
  });
});
