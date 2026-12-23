import { describe, it, expect } from 'vitest';
import { viewRows } from '@/lib/playerLeadersViews';
import type { LeaderViewKey, LeaderView, PlayerLeadersPayload } from '@/lib/playerLeadersTypes';

const payload = {
  players: {
    fields: ['player_id', 'player', 'team', 'position', 'position_group', 'conference', 'rookie'],
    rows: [
      ['1', 'Ann Able', 'BOS', 'G', 'G', 'East', false],
      ['2', 'Bo Baker', 'LAL', 'C', 'C', 'West', true],
    ],
  },
} as Pick<PlayerLeadersPayload, 'players'>;

const card: { key: string; views: Partial<Record<LeaderViewKey, LeaderView>> } = {
  key: 'pts',
  views: {
    'all.all.all': { count: 2, rows: [[1, 1, 30.5, 20, 10, 99, 2.5, 98, 2.4], [0, null, 20, 18, 10, null, null, null, null]] },
    'West.rookies.C': { count: 1, rows: [[1, 1, 30.5, 20, 10, 99, 2.5, 98, 2.4]] },
  },
};

describe('viewRows', () => {
  it('joins view rows to the player table in LeaderRow shape', () => {
    const rows = viewRows(payload, card, 'all', 'all', 'all');
    expect(rows).toHaveLength(2);
    expect(rows[0]).toMatchObject({
      rank: 1, player_id: '2', player: 'Bo Baker', team: 'LAL', position_group: 'C',
      value: 30.5, sample: 20, required: 10, team_games_played: 0, key: 'pts',
      percentile_position: 99, z_position: 2.5, percentile_league: 98, z_league: 2.4,
    });
    expect(rows[1].rank).toBeNull();
    expect(rows[1].player).toBe('Ann Able');
  });
  it('selects by conference, group and position', () => {
    expect(viewRows(payload, card, 'West', 'rookies', 'C').map((r) => r.player_id)).toEqual(['2']);
  });
  it('returns no rows for a missing view, empty views, or no player table', () => {
    expect(viewRows(payload, card, 'East', 'all', 'G')).toEqual([]);
    expect(viewRows(payload, { views: {} }, 'all', 'all', 'all')).toEqual([]);
    expect(viewRows(payload, { views: [] }, 'all', 'all', 'all')).toEqual([]);
    expect(viewRows({}, card, 'all', 'all', 'all')).toEqual([]);
  });
  it('returns no rows when the player table lacks a required field (never "undefined" names)', () => {
    for (const drop of ['player_id', 'player', 'team', 'position', 'position_group']) {
      const i = payload.players!.fields.indexOf(drop);
      const broken = {
        players: {
          fields: payload.players!.fields.filter((_, j) => j !== i),
          rows: payload.players!.rows.map((r) => r.filter((_, j) => j !== i)),
        },
      };
      expect(viewRows(broken, card, 'all', 'all', 'all'), drop).toEqual([]);
    }
  });
});
