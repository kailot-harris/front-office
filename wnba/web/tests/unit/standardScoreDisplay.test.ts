/**
 * lib/standardScoreDisplay.ts (front-office#384, WNBA port of NBA_analytics#475's test):
 * Players hub rows to the shared component props, read from the published files.
 */
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import {
  compareNullsLast,
  isProjectionPraOutlier,
  leaderCardStatus,
  leaderScore,
  positionHeaderLabel,
  positionPeerLabel,
  projectionScore,
  rawOutlierMarker,
  standardScoreMethodRows,
  type StandardScoreOwnerDecision,
  type LeaderRowWithScores,
  type PlayerLeadersWithScores,
} from '@/lib/standardScoreDisplay';
import { standardScoreLines, type StandardScoresBlock } from '@/components/fo-shared/standardScores';
import type { LeaderCard } from '@/lib/playerLeadersTypes';
import type { PlayerProjection } from '@/lib/types';
import { DATA_DIR } from '../helpers/datasets';

const readJson = <T,>(file: string): T => JSON.parse(fs.readFileSync(path.join(DATA_DIR, file), 'utf-8')) as T;

const projections = readJson<PlayerProjection[]>('projections_season_players.json');
const projBlock = readJson<{ standard_scores: StandardScoresBlock }>(
  'projections_season_players.standard_scores.json',
).standard_scores;
const leaders = readJson<PlayerLeadersWithScores>('player_leaders.json');
const leadersBlock = leaders.standard_scores!;

const BLOCK: StandardScoresBlock = {
  convention_version: 1,
  season: '2026',
  outlier_abs_z: 2,
  stats: {
    pts: {
      z_type: 'sqrt',
      lower_is_better: false,
      peer_groups: { league: 400, position: { G: 151, F: 150, C: 99 } },
      sample_unit: 'games',
      sample_minimum: 2,
      split_half_agreement: 0.79,
      status: 'ranked',
    },
    tov: {
      z_type: 'sqrt',
      lower_is_better: true,
      peer_groups: { league: 400, position: { G: 151, F: 150, C: 99 } },
      sample_unit: 'games',
      sample_minimum: 4,
      split_half_agreement: 0.72,
      status: 'ranked',
    },
    fg_pct: {
      z_type: 'logit',
      lower_is_better: false,
      peer_groups: { league: 100, position: { G: 50, F: 40, C: 10 } },
      sample_unit: 'fga',
      sample_minimum: 175,
      split_half_agreement: 0.71,
      status: 'ranked',
    },
    orapm: {
      z_type: 'plain',
      lower_is_better: false,
      peer_groups: { league: 0, position: { G: 0, F: 0, C: 0 } },
      sample_unit: 'possessions_per_side',
      sample_minimum: 2250,
      split_half_agreement: 0.52,
      status: 'early_read',
    },
    drapm: {
      z_type: 'plain',
      lower_is_better: false,
      peer_groups: { league: 0 },
      sample_unit: 'possessions_per_side',
      sample_minimum: null,
      split_half_agreement: null,
      status: 'hidden',
    },
  },
};

const card = (over: Partial<LeaderCard>): LeaderCard =>
  ({
    key: 'pts',
    label: 'Points per game',
    format: 'per_game',
    kind: 'per_game',
    lower_is_better: false,
    unit_label: 'games played',
    ...over,
  }) as LeaderCard;

const row = (over: Partial<LeaderRowWithScores>): LeaderRowWithScores => ({
  rank: 1,
  player_id: '1',
  player: 'Test Guard',
  team: 'NY',
  position: 'G',
  position_group: 'G',
  value: 27.44,
  sample: 21,
  required: 16.1,
  team_games_played: 23,
  percentile_league: 88.2,
  z_league: 1.21,
  percentile_position: 91.6,
  z_position: 2.304,
  ...over,
});

describe('positionPeerLabel / positionHeaderLabel', () => {
  it('names the G/F/C groups and falls back for a row with no position', () => {
    expect(positionPeerLabel('G')).toBe('guards');
    expect(positionPeerLabel('F')).toBe('forwards');
    expect(positionPeerLabel('C')).toBe('centers');
    expect(positionPeerLabel(null)).toBe('players at the same position');
  });
  it('labels a projection header as projected', () => {
    expect(positionHeaderLabel('2026', 'projection')).toBe(
      'Projected percentile among players at the same position (G, F or C), 2026',
    );
  });
});

describe('leaderScore: leader row + block entry to component props', () => {
  it('ranked row: position headline, league line second, sample in the card unit', () => {
    const d = leaderScore(row({}), card({}), BLOCK);
    expect(d).toMatchObject({
      value: 27.44,
      digits: 1,
      percentile: 91.6,
      z: 2.304,
      zType: 'sqrt',
      peerLabel: 'guards',
      peerCount: 151,
      season: '2026',
      sample: 21,
      sampleUnit: 'games played',
      sampleMinimum: 2,
      status: 'ranked',
      basis: 'observed',
      lowerIsBetter: false,
      outlierAbsZ: 2,
      leaguePercentile: 88.2,
      leagueZ: 1.21,
    });
    const lines = standardScoreLines(d);
    expect(lines[0]).toBe('27.4 points per game');
    expect(lines[1]).toBe('Higher than 92% of guards (151 qualified, 2026).');
    expect(lines).toContain('z = +2.30 (square-root scale)');
    expect(lines).toContain('League: 88th, z = +1.21');
    expect(lines.at(-1)).toBe('Outlier: 2.3 standard deviations above other guards (outlier means |z| ≥ 2).');
  });

  it('uses the block lower_is_better and says "fewest" for per-game counts', () => {
    const d = leaderScore(row({ value: 0.4, z_position: -1.4 }), card({ key: 'tov', label: 'Turnovers per game' }), BLOCK);
    expect(d.lowerIsBetter).toBe(true);
    const lines = standardScoreLines(d);
    expect(lines[0]).toBe('0.4 turnovers per game, fewest leads');
    expect(lines[1]).toMatch(/Lower is better for this stat/);
  });

  it('shows 0-1 fractions as percent in the tooltip', () => {
    const d = leaderScore(
      row({ value: 0.5234, position_group: 'C', percentile_position: 60, z_position: 0.3 }),
      card({ key: 'fg_pct', label: 'Field goal %', format: 'pct', kind: 'shooting', unit_label: 'field goal attempts' }),
      BLOCK,
    );
    expect(d.value).toBeCloseTo(52.34);
    expect(d.peerLabel).toBe('centers');
    expect(d.peerCount).toBe(10);
    expect(standardScoreLines(d)[0]).toBe('52.3 percent (field goal %)');
  });

  it('early read: no percentile, reason with the sample against the minimum', () => {
    const d = leaderScore(
      row({ value: 2.44, sample: 1200, percentile_position: null, z_position: null, percentile_league: null, z_league: null }),
      card({ key: 'orapm', label: 'Offensive RAPM', format: 'rapm', kind: 'rapm', unit_label: 'possessions on each side' }),
      BLOCK,
    );
    expect(d.status).toBe('early_read');
    const lines = standardScoreLines(d);
    expect(lines[0]).toBe('2.44 points per 100 possessions (Offensive RAPM)');
    expect(lines[1]).toBe(
      'Early read. Not ranked yet: this stat needs more possessions on each side to be stable (1,200 of the 2,250 minimum).',
    );
    expect(lines.join(' ')).not.toMatch(/Higher than|z =/);
  });

  it('hidden and missing entries carry no ranked status', () => {
    expect(leaderScore(row({}), card({ key: 'drapm' }), BLOCK).status).toBe('hidden');
    expect(leaderScore(row({}), card({ key: 'nope' }), BLOCK).status).toBeNull();
    expect(leaderScore(row({}), card({}), null).status).toBeNull();
    expect(leaderCardStatus('orapm', BLOCK)).toBe('early_read');
    expect(leaderCardStatus('pts', null)).toBeNull();
  });

  it('reads a real leader row from player_leaders.json', () => {
    const pts = leaders.cards.find((c) => c.key === 'pts')!;
    const top = pts.leaders.all[0] as LeaderRowWithScores;
    const d = leaderScore(top, pts, leadersBlock);
    expect(d.percentile).toBe(top.percentile_position);
    expect(d.leaguePercentile).toBe(top.percentile_league);
    expect(d.status).toBe(leadersBlock.stats.pts.status);
  });
});

describe('projectionScore and the per-position outlier rule', () => {
  it('reads the published projection fields, labelled projected, with no sample gate', () => {
    const wilson = projections.find((p) => p.player_name === "A'ja Wilson")!;
    const d = projectionScore(wilson, projBlock, 'proj_pra');
    expect(d.basis).toBe('projection');
    expect(d.percentile).toBe(wilson.proj_pra_percentile_position);
    expect(d.z).toBe(wilson.proj_pra_z_position);
    expect(d.leaguePercentile).toBe(wilson.proj_pra_percentile_league);
    const lines = standardScoreLines(d);
    expect(lines[0]).toBe(`${wilson.proj_pra!.toFixed(1)} points + rebounds + assists per game (projected)`);
    expect(lines[1]).toMatch(/^Projected: higher than \d+% of centers \(28 qualified, 2026\)\.$/);
    expect(lines).toContain('A projection from the model, so no sample minimum applies.');
  });

  it('matches |round(z_position, 2)| >= 2 on the file, and never for null z or no block', () => {
    for (const p of projections) {
      const z = p.proj_pra_z_position;
      const expected =
        typeof z === 'number' &&
        typeof p.proj_pra_percentile_position === 'number' &&
        Math.abs(Math.round(z * 100) / 100) >= 2;
      expect(isProjectionPraOutlier(p, projBlock), p.player_name).toBe(expected);
      expect(isProjectionPraOutlier(p, null)).toBe(false);
    }
    const p = { ...projections[0], proj_pra_z_position: 1.995, proj_pra_percentile_position: 97 };
    expect(isProjectionPraOutlier(p, projBlock)).toBe(true);
    expect(isProjectionPraOutlier({ ...p, proj_pra_z_position: 1.994 }, projBlock)).toBe(false);
    expect(isProjectionPraOutlier({ ...p, proj_pra_z_position: -2.1 }, projBlock)).toBe(true);
    expect(isProjectionPraOutlier({ ...p, proj_pra_z_position: null }, projBlock)).toBe(false);
  });
});

describe('compareNullsLast', () => {
  it('puts nulls last in both orders', () => {
    const v = [null, 10, 90, null, 50];
    expect([...v].sort((a, b) => compareNullsLast(a, b, 'desc'))).toEqual([90, 50, 10, null, null]);
    expect([...v].sort((a, b) => compareNullsLast(a, b, 'asc'))).toEqual([10, 50, 90, null, null]);
  });
});

describe('rawOutlierMarker (kept for parity; the WNBA raw view keeps the old pill)', () => {
  it('returns a marker for exactly the is_outlier rows', () => {
    for (const p of projections) {
      expect(rawOutlierMarker(p) !== null, p.player_name).toBe(p.is_outlier);
    }
    const wilson = projections.find((p) => p.player_name === "A'ja Wilson")!;
    expect(rawOutlierMarker(wilson)?.peerLabel).toMatch(/^players league-wide in projected (points|rebounds|assists)$/);
  });
});

describe('standardScoreMethodRows', () => {
  it('adds the Clutch and Defense blocks after the projections, each with its study status after the owner decisions', () => {
    const clutch = readJson<{ standard_scores: StandardScoresBlock }>('clutch_leverage_metrics.standard_scores.json').standard_scores;
    const defense = readJson<{ standard_scores: StandardScoresBlock }>('defensive_metrics.standard_scores.json').standard_scores;
    const { decisions } = readJson<{ decisions: StandardScoreOwnerDecision[] }>(
      '../../../docs/research/clutch_defense_reliability_owner_decisions.json',
    );
    const rows = standardScoreMethodRows({ cards: leaders.cards, block: leadersBlock }, projBlock, { clutch, defense, decisions });
    const tail = rows.filter((r) => r.source === 'clutch' || r.source === 'defense');
    expect(tail.map((r) => r.key)).toEqual([
      'clutchFgPct', 'clutchPpp', 'clutchPoints', 'dRapm', 'rimDfgDelta', 'rimDeterrenceIndex', 'versatilityScore',
    ]);
    expect(Object.fromEntries(tail.map((r) => [r.key, [r.status, r.minimumText]]))).toEqual({
      clutchFgPct: ['hidden', 'None reached'],
      clutchPpp: ['hidden', 'None reached'],
      clutchPoints: ['early_read', '14 games'],
      dRapm: ['hidden', 'None reached'],
      rimDfgDelta: ['hidden', 'Hidden by decision'],
      rimDeterrenceIndex: ['hidden', 'None reached'],
      versatilityScore: ['hidden', 'Hidden by decision'],
    });
    for (const r of tail) {
      expect(r.label).not.toBe(r.key);
      if (r.status === 'hidden') {
        expect(r.statusText).toBe(
          decisions.some((d) => d.key === r.key) ? 'Hidden by decision' : 'Hidden: below 0.5 split-half agreement',
        );
      }
    }
  });

  it('takes "Hidden by decision" from the decisions only: without them, or for a stat not hidden, the study text stays', () => {
    const defense = readJson<{ standard_scores: StandardScoresBlock }>('defensive_metrics.standard_scores.json').standard_scores;
    const text = (profiles: Parameters<typeof standardScoreMethodRows>[2], key: string) =>
      standardScoreMethodRows(null, null, profiles).find((r) => r.key === key)?.minimumText;
    const hide = (key: string): StandardScoreOwnerDecision => ({
      key, date: '2027-01-01', study_status: 'early_read', status: 'hidden', reason: 'test',
    });
    expect(text({ defense }, 'rimDfgDelta')).toBe('None reached');
    expect(text({ defense, decisions: [hide('dRapm')] }, 'dRapm')).toBe('Hidden by decision');
    expect(text({ defense, decisions: [hide('dRapm')] }, 'rimDfgDelta')).toBe('None reached');
    const ranked = { ...defense, stats: { dRapm: { ...defense.stats.dRapm, status: 'ranked' as const, sample_minimum: 500 } } };
    expect(text({ defense: ranked, decisions: [hide('dRapm')] }, 'dRapm')).toMatch(/^500 /);
  });

  it('lists every stat of both published blocks with status, z type and minimum', () => {
    const rows = standardScoreMethodRows({ cards: leaders.cards, block: leadersBlock }, projBlock);
    expect(rows.map((r) => r.key)).toEqual([
      ...leaders.cards.map((c) => c.key).filter((k) => k in leadersBlock.stats),
      ...Object.keys(projBlock.stats),
    ]);
    expect(rows).toHaveLength(Object.keys(leadersBlock.stats).length + Object.keys(projBlock.stats).length);
    for (const r of rows) {
      const meta = r.source === 'leaders' ? leadersBlock.stats[r.key] : projBlock.stats[r.key];
      expect(r.status).toBe(meta.status);
      if (meta.sample_minimum !== null) expect(r.minimumText).toContain(meta.sample_minimum.toLocaleString('en-US'));
    }
  });

  it('words each status and keeps projections ungated', () => {
    const rows = standardScoreMethodRows(
      { cards: [{ key: 'pts', label: 'Points per game', unit_label: 'games played' }], block: BLOCK },
      projBlock,
    );
    const by = (k: string) => rows.find((r) => r.key === k)!;
    expect(by('pts')).toMatchObject({ label: 'Points per game', statusText: 'Ranked', zType: 'square-root scale', minimumText: '2 games played', splitHalf: '0.79' });
    expect(by('orapm')).toMatchObject({ statusText: 'Early read', zType: 'standard', minimumText: '2,250 possessions per side' });
    expect(by('drapm')).toMatchObject({ statusText: 'Hidden: below 0.5 split-half agreement', minimumText: 'None reached', splitHalf: '—' });
    expect(by('proj_pra')).toMatchObject({
      label: 'Projected points + rebounds + assists per game',
      statusText: 'Ranked, labelled projected',
      minimumText: 'No sample gate (projection)',
    });
  });
});
