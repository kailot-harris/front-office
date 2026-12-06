/** Unit tests for the NFL Box Score Top Performers strip helper. */
import { describe, expect, it } from 'vitest';
import { computeNflTopPerformers } from '@/lib/nflTopPerformers';
import type { NflPlayerBoxRow } from '@/lib/gameDetailTypes';

const makePlayer = (overrides: Partial<NflPlayerBoxRow>): NflPlayerBoxRow => ({
  playerId: '00-0000001',
  playerName: 'Test Player',
  teamAbbr: 'BUF',
  position: 'QB',
  categories: ['passing'],
  snap_pct: 100,
  ...overrides,
});

describe('computeNflTopPerformers', () => {
  it('returns Passing, Rushing, Receiving, and Defense leaders with EPA when available', () => {
    const away: NflPlayerBoxRow[] = [
      makePlayer({
        playerId: 'qb-a',
        playerName: 'Josh Allen',
        teamAbbr: 'BUF',
        categories: ['passing', 'rushing'],
        completions: 24,
        attempts: 33,
        passing_yards: 298,
        passing_tds: 3,
        passing_interceptions: 1,
        passing_epa: 12.4,
        carries: 7,
        rushing_yards: 42,
        rushing_tds: 0,
        rushing_epa: 1.8,
      }),
      makePlayer({
        playerId: 'wr-a',
        playerName: 'Khalil Shakir',
        teamAbbr: 'BUF',
        position: 'WR',
        categories: ['receiving'],
        receptions: 8,
        targets: 10,
        receiving_yards: 134,
        receiving_tds: 1,
        receiving_epa: 8.5,
      }),
    ];
    const home: NflPlayerBoxRow[] = [
      makePlayer({
        playerId: 'qb-h',
        playerName: 'Patrick Mahomes',
        teamAbbr: 'KC',
        categories: ['passing'],
        completions: 26,
        attempts: 38,
        passing_yards: 310,
        passing_tds: 2,
        passing_interceptions: 2,
        passing_epa: 4.1,
      }),
      makePlayer({
        playerId: 'rb-h',
        playerName: 'Isiah Pacheco',
        teamAbbr: 'KC',
        position: 'RB',
        categories: ['rushing'],
        carries: 19,
        rushing_yards: 118,
        rushing_tds: 2,
        rushing_epa: 6.2,
      }),
      makePlayer({
        playerId: 'dl-h',
        playerName: 'Chris Jones',
        teamAbbr: 'KC',
        position: 'DT',
        categories: ['defense'],
        def_tackles_solo: 5,
        def_tackle_assists: 2,
        def_sacks: 2,
        def_tackles_for_loss: 2,
        def_interceptions: 0,
        def_fumbles_forced: 0,
      }),
    ];

    const res = computeNflTopPerformers(away, home);
    expect(res.map((r) => r.category)).toEqual(['passing', 'rushing', 'receiving', 'defense']);

    // Passing prefers higher EPA (12.4 vs 4.1)
    expect(res[0]).toMatchObject({
      teamAbbr: 'BUF',
      playerName: 'Josh Allen',
      statLine: '24/33 · 298 YDS · 3 TD · 1 INT',
      metricLabel: 'EPA',
      metricValue: '+12.4',
    });

    // Rushing
    expect(res[1]).toMatchObject({
      teamAbbr: 'KC',
      playerName: 'Isiah Pacheco',
      statLine: '19 CAR · 118 YDS · 2 TD',
      metricLabel: 'EPA',
      metricValue: '+6.2',
    });

    // Receiving
    expect(res[2]).toMatchObject({
      teamAbbr: 'BUF',
      playerName: 'Khalil Shakir',
      statLine: '8 REC · 134 YDS · 1 TD',
      metricLabel: 'EPA',
      metricValue: '+8.5',
    });

    // Defense
    expect(res[3]).toMatchObject({
      teamAbbr: 'KC',
      playerName: 'Chris Jones',
      statLine: '7 TKL · 2 SCK · 2 TFL',
      metricLabel: 'SCK',
      metricValue: '2',
    });
  });

  it('falls back cleanly to yards on nightly preliminary ESPN files where EPA is null', () => {
    const away: NflPlayerBoxRow[] = [
      makePlayer({
        playerId: 'qb-1',
        playerName: 'Preliminary QB',
        teamAbbr: 'LAR',
        categories: ['passing'],
        completions: 20,
        attempts: 30,
        passing_yards: 265,
        passing_tds: 2,
        passing_interceptions: 0,
        passing_epa: null,
      }),
    ];
    const res = computeNflTopPerformers(away, []);
    expect(res).toHaveLength(1);
    expect(res[0]).toMatchObject({
      category: 'passing',
      statLine: '20/30 · 265 YDS · 2 TD',
      metricLabel: 'YDS',
      metricValue: '265',
    });
  });

  it('returns an empty list when no players are present', () => {
    expect(computeNflTopPerformers([], [])).toEqual([]);
  });
});
