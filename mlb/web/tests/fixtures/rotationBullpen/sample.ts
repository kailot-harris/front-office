/**
 * A small synthetic rotation_bullpen.json for the unit and component tests (front-office#290).
 * Names are placeholders; the real file is checked by tests/contracts/rotation_bullpen.contract.test.ts.
 */
import type { RotationBullpenDataset, RotationBullpenTeam } from '@/lib/rotationBullpen/types';

const zeroInning = { '1-5': 0, '6': 0, '7': 0, '8': 0, '9+': 0 };
const zeroScore = { lead_4plus: 0, lead_1_3: 0, tied: 0, trail_1_3: 0, trail_4plus: 0 };

const slots = (first: string) =>
  Array.from({ length: 9 }, (_, i) => ({
    slot: i + 1,
    players: [{ player_id: i === 0 ? first : `b${i + 1}`, player: i === 0 ? first : `Batter ${i + 1}`, starts: 4 }],
  }));

export const sampleTeam: RotationBullpenTeam = {
  team: 'KC',
  team_name: 'Kansas City Royals',
  games: 6,
  rotation: {
    turn: [
      { slot: 1, pitcher_id: 's1', pitcher: 'Starter One', date: '2026-09-25' },
      { slot: 2, pitcher_id: 's2', pitcher: 'Starter Two', date: '2026-09-26' },
    ],
    starters: [
      {
        pitcher_id: 's1',
        pitcher: 'Starter One',
        starts: 3,
        ip_per_start: 5.6667,
        median_rest_days: 4,
        rest_4_or_less: 2,
        rest_5: 0,
        rest_6_plus: 0,
        long_breaks: 0,
        first_start: '2026-04-01',
        last_start: '2026-09-25',
      },
    ],
    other_starts: 3,
  },
  bullpen: [
    {
      pitcher_id: 'cl',
      pitcher: 'Closer Arm',
      role: 'closer',
      appearances: 6,
      saves: 5,
      holds: 0,
      blown_saves: 1,
      games_finished: 6,
      outs_per_appearance: 3,
      gm_li: 1.91,
      entry_inning: { ...zeroInning, '9+': 6 },
      entry_score: { ...zeroScore, lead_1_3: 5, tied: 1 },
    },
    {
      pitcher_id: 'mr',
      pitcher: 'Middle Arm',
      role: 'middle',
      appearances: 2,
      saves: 0,
      holds: 0,
      blown_saves: 0,
      games_finished: 0,
      outs_per_appearance: 6,
      gm_li: null,
      entry_inning: { ...zeroInning, '6': 2 },
      entry_score: { ...zeroScore, trail_4plus: 2 },
    },
    {
      pitcher_id: 'su',
      pitcher: 'Setup Arm',
      role: 'setup',
      appearances: 4,
      saves: 0,
      holds: 4,
      blown_saves: 0,
      games_finished: 0,
      outs_per_appearance: 3,
      gm_li: 1.4,
      entry_inning: { ...zeroInning, '8': 4 },
      entry_score: { ...zeroScore, lead_1_3: 4 },
    },
  ],
  lineups: {
    games: 6,
    games_vs_rhp: 4,
    games_vs_lhp: 2,
    distinct_lineups: 2,
    batting_order_vs_rhp: slots('Lefty Bat'),
    batting_order_vs_lhp: slots('Righty Bat'),
    positions: [
      {
        position: '1B',
        platoon: true,
        players: [
          { player_id: 'lefty', player: 'Lefty Bat', starts: 4, vs_rhp: 4, vs_lhp: 0 },
          { player_id: 'righty', player: 'Righty Bat', starts: 2, vs_rhp: 0, vs_lhp: 2 },
        ],
      },
      {
        position: 'C',
        platoon: false,
        players: [{ player_id: 'b2', player: 'Batter 2', starts: 6, vs_rhp: 4, vs_lhp: 2 }],
      },
    ],
  },
};

export const emptyTeam: RotationBullpenTeam = {
  team: 'ATH',
  team_name: 'Athletics',
  games: 0,
  rotation: { turn: [], starters: [], other_starts: 0 },
  bullpen: [],
  lineups: {
    games: 0,
    games_vs_rhp: 0,
    games_vs_lhp: 0,
    distinct_lineups: 0,
    batting_order_vs_rhp: [],
    batting_order_vs_lhp: [],
    positions: [],
  },
};

export const sampleDataset: RotationBullpenDataset = {
  schema_version: 1,
  generated_at: '2026-12-10T08:00:00Z',
  season: 2026,
  season_label: '2026 regular season',
  through_date: '2026-09-27',
  games: 6,
  games_expected: 7,
  games_missing: ['7'],
  rules: {
    rotation_min_starts: 2,
    long_break_days: 14,
    bullpen_min_appearances: 1,
    closer_min_saves: 1,
    setup_min_holds: 1,
    setup_max: 2,
    lineup_top_n: 3,
  },
  sources: { games: 'MLB Stats API box scores and play-by-play', leverage: 'FanGraphs gmLI' },
  teams: [sampleTeam, emptyTeam],
};
