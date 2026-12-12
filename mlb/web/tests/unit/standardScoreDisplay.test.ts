/**
 * Players hub ZS-1 wiring (front-office#385): lib/standardScoreDisplay.ts maps the
 * published projection rows, leader rows and blocks onto the shared components' props.
 * Checked against the published files, so a data change that breaks the mapping fails here.
 */
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { showsOutlierMarker, standardScoreDisplay } from '@/components/fo-shared/standardScores';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import type { PlayerProjection } from '@/lib/types';
import type { PlayerLeadersPayload } from '@/lib/playerLeadersTypes';
import {
  PROJECTION_STATS,
  compareNullsLast,
  isProjectionHeadlineOutlier,
  leaderCardStatus,
  leaderScore,
  positionPeerLabel,
  projectionScore,
  projectionStatFor,
  standardScoreMethodRows,
} from '@/lib/standardScoreDisplay';

const DATA = path.join(__dirname, '..', '..', 'public', 'data');
const read = <T>(f: string): T => JSON.parse(fs.readFileSync(path.join(DATA, f), 'utf8')) as T;
const players = read<PlayerProjection[]>('projections_season_players.json');
const projBlock = read<{ standard_scores: StandardScoresBlock }>(
  'projections_season_players.standard_scores.json',
).standard_scores;
const leaders = read<PlayerLeadersPayload>('player_leaders.json');
const leaderBlock = leaders.standard_scores!;

describe('projection scores', () => {
  it('every block stat has a display spec and every spec a block entry', () => {
    expect(PROJECTION_STATS.map((s) => s.key).sort()).toEqual(Object.keys(projBlock.stats).sort());
  });

  it('a row only carries its own type, and the spec value equals the column it copies', () => {
    for (const p of players.slice(0, 200)) {
      for (const s of PROJECTION_STATS) {
        const v = (p as unknown as Record<string, unknown>)[s.key];
        if (s.type === p.player_type) expect(v).toBe(p[s.column]);
        else expect(v).toBeUndefined();
      }
    }
  });

  it('reads the position headline and the league line, labelled projected', () => {
    const y = players.find((p) => p.player_name === 'Yordan Alvarez')!;
    const d = projectionScore(y, projBlock, 'proj_woba');
    expect(d.value).toBe(y.stat1_pooled);
    expect(d.percentile).toBe(y.proj_woba_percentile_position);
    expect(d.z).toBe(y.proj_woba_z_position);
    expect(d.leaguePercentile).toBe(y.proj_woba_percentile_league);
    expect(d.basis).toBe('projection');
    expect(d.peerLabel).toBe(positionPeerLabel(y.position_group));
    expect(d.peerCount).toBe(projBlock.stats.proj_woba.peer_groups.position![y.position_group!]);
    expect(standardScoreDisplay(d)).toBe('ranked');
  });

  it('headline outlier = ranked |round(z, 2)| >= 2 on the position z', () => {
    for (const p of players) {
      const key = p.player_type === 'Batter' ? 'proj_woba' : 'proj_xfip';
      const z = (p as unknown as Record<string, number | null>)[`${key}_z_position`];
      expect(isProjectionHeadlineOutlier(p, projBlock)).toBe(typeof z === 'number' && Math.abs(z) >= 2);
    }
  });

  it('rGS is ranked for starters only', () => {
    const rp = players.find((p) => p.position_group === 'RP')!;
    const d = projectionScore(rp, projBlock, 'proj_rgs');
    expect(d.percentile).toBeNull();
    expect(standardScoreDisplay(d)).toBe('value');
    expect(Object.keys(projBlock.stats.proj_rgs.peer_groups.position!)).toEqual(['SP']);
  });

  it('maps table columns to stats per player type', () => {
    expect(projectionStatFor('Batter', 'stat1_pooled')?.key).toBe('proj_woba');
    expect(projectionStatFor('Pitcher', 'stat1_pooled')?.key).toBe('proj_xfip');
    expect(projectionStatFor('Pitcher', 'stat1_raw')).toBeNull();
  });
});

describe('leader scores', () => {
  it('statuses come from the block: ranked K%, early-read HR, hidden AVG', () => {
    expect(leaderCardStatus('k_pct', leaderBlock)).toBe('ranked');
    expect(leaderCardStatus('hr', leaderBlock)).toBe('early_read');
    expect(leaderCardStatus('avg', leaderBlock)).toBe('hidden');
    expect(leaderCardStatus('nope', leaderBlock)).toBeNull();
  });

  it('a ranked leader row: percent cards on the card scale, lowest-leads wording, card sample', () => {
    const card = leaders.cards.find((c) => c.key === 'k_pct')!;
    const row = card.leaders.all[0];
    const d = leaderScore(row, card, leaderBlock);
    expect(d.value).toBeCloseTo(row.value * 100, 6);
    expect(d.percentile).toBe(row.percentile_position);
    expect(d.lowerIsBetter).toBe(true);
    expect(d.unit).toMatch(/lowest leads/);
    expect(d.sampleUnit).toBe(card.unit_label);
    expect(showsOutlierMarker(d)).toBe(Math.abs(row.z_position!) >= 2);
  });

  it('an early-read card shows no percentile', () => {
    const card = leaders.cards.find((c) => c.key === 'hr')!;
    const d = leaderScore(card.leaders.all[0], card, leaderBlock);
    expect(d.percentile).toBeNull();
    expect(standardScoreDisplay(d)).toBe('early_read');
  });
});

describe('methodology rows', () => {
  it('lists every leader card in card order, then the projections', () => {
    const rows = standardScoreMethodRows({ cards: leaders.cards, block: leaderBlock }, projBlock);
    expect(rows.slice(0, leaders.cards.length).map((r) => r.key)).toEqual(leaders.cards.map((c) => c.key));
    expect(rows.length).toBe(leaders.cards.length + PROJECTION_STATS.length);
    const k = rows.find((r) => r.key === 'k_pct')!;
    expect(k.minimumText).toBe(`${leaderBlock.stats.k_pct.sample_minimum} plate appearances`);
    expect(rows.find((r) => r.key === 'avg')!.statusText).toMatch(/^Hidden/);
    expect(rows.find((r) => r.key === 'proj_woba')!.minimumText).toBe('No sample gate (projection)');
  });
});

describe('compareNullsLast', () => {
  it('puts nulls last in both orders', () => {
    expect([3, null, 1].sort((a, b) => compareNullsLast(a, b, 'asc'))).toEqual([1, 3, null]);
    expect([3, null, 1].sort((a, b) => compareNullsLast(a, b, 'desc'))).toEqual([3, 1, null]);
  });
});
