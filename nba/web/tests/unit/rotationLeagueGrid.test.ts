/** Unit tests for the league summary grid helpers (NBA_analytics#294 Phase 2). */
import { describe, expect, it } from 'vitest';
import {
  LEAGUE_GRID_CELLS,
  LEAGUE_GRID_DEFAULT_VISIBLE,
  LEAGUE_IMPACT_STATS,
  LEAGUE_STYLE_STATS,
  buildLeaguePlayerShortNames,
  buildUniquePlayerShortNames,
  formatShortPlayerName,
  impactDirection,
  leagueBucketRows,
  leagueClearCountMessage,
  leagueGridQuery,
  leagueOption,
  leagueRowHref,
  leagueTeamColor,
  parseLeagueMin,
  symmetricStyleAxis,
} from '@/lib/rotationLeagueGrid';
import { axisPercent } from '@/lib/rotationEstimates';
import { NBA_TEAMS_METADATA } from '@/lib/teams';
import type { RotationLeagueEstimateRow, RotationLeagueEstimatesFile } from '@/lib/types';

const metaFile = {
  minutes_options: [100, 250, 450],
  minutes_default: 250,
};

const makeRow = (overrides: Partial<RotationLeagueEstimateRow> = {}): RotationLeagueEstimateRow => ({
  team: 'NYK',
  player_a_id: '9000001',
  player_a_name: 'Test Guard One',
  player_b_id: '9000002',
  player_b_name: 'Test Guard Two',
  stat: 'net_rating',
  stat_category: 'impact',
  raw: 8.1,
  adjusted: 6.2,
  interval_low: 1.4,
  interval_high: 11.0,
  se: 2.4,
  p_value: 0.001,
  p_adjusted: 0.01,
  clear_of_zero: true,
  strong: true,
  minutes: 420,
  possessions: 860,
  ...overrides,
});

describe('rotationLeagueGrid helpers', () => {
  it('orders 3x3 desktop cells and places Style shifters 4th on narrow screens', () => {
    expect(LEAGUE_IMPACT_STATS).toEqual([
      'net_rating',
      'off_rating',
      'def_rating',
      'ts_pct',
      'tov_rate',
      'oreb_rate',
      'dreb_rate',
      'opp_efg_pct',
    ]);
    expect(LEAGUE_STYLE_STATS).toEqual(['ast_rate', 'shot_mix', 'usage']);

    // Desktop DOM order (middle cell is style at index 4)
    expect(LEAGUE_GRID_CELLS.map((c) => c.stat)).toEqual([
      'net_rating',
      'off_rating',
      'def_rating',
      'ts_pct',
      'style',
      'tov_rate',
      'oreb_rate',
      'dreb_rate',
      'opp_efg_pct',
    ]);

    // Narrow-screen order (style appears right after net_rating, off_rating, def_rating)
    const mobileSorted = [...LEAGUE_GRID_CELLS].sort((a, b) => a.mobileOrder - b.mobileOrder);
    expect(mobileSorted.map((c) => c.stat)).toEqual([
      'net_rating',
      'off_rating',
      'def_rating',
      'style',
      'ts_pct',
      'tov_rate',
      'oreb_rate',
      'dreb_rate',
      'opp_efg_pct',
    ]);

    const styleCell = LEAGUE_GRID_CELLS.find((c) => c.kind === 'style')!;
    expect(styleCell.orderClass).toBe('order-4 lg:order-none');
  });

  it('computes direction cues, flipping lower-is-better stats and keeping style neutral', () => {
    // Higher is better
    expect(impactDirection('net_rating', 6.2)).toBe('beneficial');
    expect(impactDirection('net_rating', -3.5)).toBe('detrimental');
    expect(impactDirection('off_rating', 2.4)).toBe('beneficial');
    expect(impactDirection('ts_pct', -1.8)).toBe('detrimental');
    expect(impactDirection('oreb_rate', 1.2)).toBe('beneficial');
    expect(impactDirection('dreb_rate', -1.1)).toBe('detrimental');

    // Lower is better (flipped)
    expect(impactDirection('def_rating', -4.5)).toBe('beneficial');
    expect(impactDirection('def_rating', 3.2)).toBe('detrimental');
    expect(impactDirection('tov_rate', -1.8)).toBe('beneficial');
    expect(impactDirection('tov_rate', 2.1)).toBe('detrimental');
    expect(impactDirection('opp_efg_pct', -2.5)).toBe('beneficial');
    expect(impactDirection('opp_efg_pct', 1.9)).toBe('detrimental');

    // Style stats (better: null) are always neutral
    for (const st of LEAGUE_STYLE_STATS) {
      expect(impactDirection(st, 5.0)).toBe('neutral');
      expect(impactDirection(st, -5.0)).toBe('neutral');
    }
  });

  it('parses ?min= with default fallback and writes query strings preserving other params', () => {
    expect(parseLeagueMin(null, metaFile)).toBe(250);
    expect(parseLeagueMin(new URLSearchParams('min=100'), metaFile)).toBe(100);
    expect(parseLeagueMin(new URLSearchParams('min=450'), metaFile)).toBe(450);
    expect(parseLeagueMin(new URLSearchParams('min=300'), metaFile)).toBe(250);
    expect(parseLeagueMin(new URLSearchParams('min=250.0'), metaFile)).toBe(250);
    expect(parseLeagueMin(new URLSearchParams('min=abc'), metaFile)).toBe(250);
    expect(parseLeagueMin(new URLSearchParams('min=__proto__'), metaFile)).toBe(250);

    expect(leagueGridQuery('?foo=bar&on=1,2', 450, metaFile)).toBe('foo=bar&on=1,2&min=450');
    expect(leagueGridQuery('?foo=bar&min=450', 250, metaFile)).toBe('foo=bar');
    expect(leagueGridQuery('', 250, metaFile)).toBe('');
    expect(leagueGridQuery('', 100, metaFile)).toBe('min=100');
  });

  it('builds root-relative row links and finds options cleanly', () => {
    expect(leagueRowHref('NYK', 'net_rating', 250)).toBe('/rotations/nyk?stat=net_rating&min=250');
    expect(leagueRowHref('BOS', 'def_rating', 450)).toBe('/rotations/bos?stat=def_rating&min=450');

    const emptyFile: RotationLeagueEstimatesFile = {
      generated_at: '2026-12-01T12:00:00Z',
      season: '2026-27',
      top_n: 8,
      minutes_options: [100, 250, 450],
      minutes_default: 250,
      missing_teams: [],
      options: [],
    };
    expect(leagueOption(emptyFile, 250)).toBeNull();
  });

  it('filters to clear_of_zero, caps at top_n, and formats partial/empty status messages', () => {
    const rows = Array.from({ length: 10 }, (_, i) =>
      makeRow({ player_a_id: String(9000010 + i), clear_of_zero: i !== 1 }),
    );
    const filtered = leagueBucketRows({ total_clear: 9, rows }, 8);
    expect(filtered).toHaveLength(8);
    expect(filtered.every((r) => r.clear_of_zero)).toBe(true);
    expect(leagueBucketRows(undefined, 8)).toEqual([]);

    expect(leagueClearCountMessage(0, 8, 250)).toBe('No pairings clear zero at 250 minutes');
    expect(leagueClearCountMessage(1, 8, 250)).toBe('Only 1 pairing clears zero at 250 minutes');
    expect(leagueClearCountMessage(5, 8, 450)).toBe('Only 5 pairings clear zero at 450 minutes');
    expect(leagueClearCountMessage(8, 8, 250)).toBeNull();
  });

  it('centers symmetric style axis on zero and resolves team onDark colors', () => {
    const axis = symmetricStyleAxis([
      makeRow({ stat: 'usage', adjusted: 3.0, interval_low: 1.0, interval_high: 5.0 }),
      makeRow({ stat: 'usage', adjusted: -4.0, interval_low: -8.0, interval_high: -0.5 }),
    ]);
    expect(axis.lo).toBe(-axis.hi);
    expect(axis.hi).toBeCloseTo(8.4);
    expect(axisPercent(0, axis)).toBe(50);
    expect(symmetricStyleAxis([])).toEqual({ lo: -1, hi: 1 });

    expect(leagueTeamColor('NYK')).toBe(NBA_TEAMS_METADATA.NYK.colors.onDark);
    expect(leagueTeamColor('bos')).toBe(NBA_TEAMS_METADATA.BOS.colors.onDark);
  });

  it('formats unique player short names with minimum first-name letters for disambiguation', () => {
    expect(LEAGUE_GRID_DEFAULT_VISIBLE).toBe(4);
    expect(formatShortPlayerName('Shai Gilgeous-Alexander')).toBe('S. Gilgeous-Alexander');
    expect(formatShortPlayerName('Darius Acuff Jr.')).toBe('D. Acuff Jr.');
    expect(formatShortPlayerName('Nene')).toBe('Nene');

    const map = buildUniquePlayerShortNames([
      { id: '1', name: 'Shai Gilgeous-Alexander' },
      { id: '1', name: 'Shai Gilgeous-Alexander' }, // duplicate ID must not self-collide
      { id: '2', name: 'Donovan Mitchell' },
      { id: '3', name: 'Davion Mitchell' },
      { id: '4', name: 'Miles Bridges' },
      { id: '5', name: 'Mikal Bridges' },
      { id: '6', name: 'Ty Jerome' },
      { id: '7', name: 'Tyler Jerome' },
      { id: '8', name: 'Jaden Williams' },
      { id: '9', name: 'Jalen Williams' },
      { id: '10', name: 'Jaylin Williams' },
      { id: '11', name: 'Darius Acuff Jr.' },
      { id: '12', name: 'Nene' },
    ]);

    expect(map.get('1')).toBe('S. Gilgeous-Alexander');
    expect(map.get('2')).toBe('Do. Mitchell');
    expect(map.get('3')).toBe('Da. Mitchell');
    expect(map.get('4')).toBe('Mil. Bridges');
    expect(map.get('5')).toBe('Mik. Bridges');
    expect(map.get('6')).toBe('Ty Jerome');
    expect(map.get('7')).toBe('Tyl. Jerome');
    expect(map.get('8')).toBe('Jad. Williams');
    expect(map.get('9')).toBe('Jal. Williams');
    expect(map.get('10')).toBe('Jay. Williams');
    expect(map.get('11')).toBe('D. Acuff Jr.');
    expect(map.get('12')).toBe('Nene');

    // buildLeaguePlayerShortNames collects across options & stats
    const file: Pick<RotationLeagueEstimatesFile, 'options'> = {
      options: [
        {
          min_minutes: 250,
          stats: {
            net_rating: {
              total_clear: 1,
              rows: [
                makeRow({
                  player_a_id: '2',
                  player_a_name: 'Donovan Mitchell',
                  player_b_id: '3',
                  player_b_name: 'Davion Mitchell',
                }),
              ],
            },
          } as RotationLeagueEstimatesFile['options'][number]['stats'],
        },
      ],
    };
    const leagueMap = buildLeaguePlayerShortNames(file);
    expect(leagueMap.get('2')).toBe('Do. Mitchell');
    expect(leagueMap.get('3')).toBe('Da. Mitchell');
  });
});
