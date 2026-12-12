/** front-office#292: the Defense page's pure helpers select, filter and sort; they never compute a figure. */
import { describe, expect, it } from 'vitest';
import {
  buildDefensePageData,
  coverageShownCount,
  defenseCoverage,
  defenseLeaders,
  filterCoverage,
  formatTeamValue,
  sortCoverage,
  sortTeams,
  teamDefenseRows,
  teamWindow,
} from '@/lib/defense/view';
import type { PlayerLeadersPayload, LeaderCard } from '@/lib/playerLeadersTypes';
import type { CoverageIndex, CoverageIndexEntry } from '@/lib/coverageDefenders';
import type { TeamEpaProfile } from '@/lib/types';
import type { TeamDefenseRow } from '@/lib/defense/types';

const card = (key: string, group: string, through: string | null): LeaderCard =>
  ({ key, label: key, group, through_date: through, leaders: [] }) as unknown as LeaderCard;

const leaders = {
  season: '2026',
  generated_at: '2026-12-09T22:00:00Z',
  cards: [card('pass_yds', 'passing', '2026-12-08'), card('sacks', 'defense', '2026-12-07'), card('pressures', 'defense', '2026-12-08')],
} as unknown as PlayerLeadersPayload;

const entry = (id: string, name: string, team: string, position: 'CB' | 'S', targets: number, snaps: number, games: number): CoverageIndexEntry => ({
  player_id: id,
  player_name: name,
  team,
  position,
  games,
  pass_snaps_estimated: snaps,
  targets,
  tiers: { targets_per_100_pass_snaps: 'ranked', completion_rate: 'hidden', yards_per_target: 'early_read' },
});

const players = [
  entry('00-1', 'Alpha Corner', 'KC', 'CB', 40, 300, 12),
  entry('00-2', 'Beta Safety', 'BUF', 'S', 20, 400, 13),
  entry('00-3', 'Gamma Corner', 'BUF', 'CB', 40, 200, 10),
];

const coverage = {
  generated_at: '2026-12-09T22:08:00Z',
  season: 2026,
  through_week: 13,
  norms: [],
  limits: ['one limit'],
  tier_counts: {
    targets_per_100_pass_snaps: { ranked: 3, early_read: 0, hidden: 0 },
    completion_rate: { ranked: 0, early_read: 1, hidden: 2 },
    yards_per_target: { ranked: 0, early_read: 3, hidden: 0 },
  },
  players,
} as unknown as CoverageIndex;

const team = (t: string, epa: number, early: number | null, games = 4): TeamEpaProfile =>
  ({
    generated_at: '2026-12-09T22:05:05Z',
    team: t,
    team_name: `${t} name`,
    conference: 'AFC',
    division: 'AFC East',
    games_in_sample: games,
    off_epa_per_play: 0.5,
    def_epa_per_play: epa,
    def_success_rate: 45,
    def_early_down_epa: early,
    def_money_down_epa: null,
    def_redzone_success: 50,
    def_explosive_rate: 9,
  }) as TeamEpaProfile;

describe('defense view helpers', () => {
  it('keeps only the defense leader cards, in file order, with the latest through date', () => {
    const d = defenseLeaders(leaders)!;
    expect(d.cards.map((c) => c.key)).toEqual(['sacks', 'pressures']);
    expect(d.through_date).toBe('2026-12-08');
    expect(defenseLeaders(null)).toBeNull();
    expect(defenseLeaders({ ...leaders, cards: [card('x', 'passing', null)] })).toBeNull();
  });

  it('copies the coverage index without changing its figures', () => {
    const c = defenseCoverage(coverage)!;
    expect(c.players).toBe(players);
    expect(c.through_week).toBe(13);
    expect(coverageShownCount(c)).toBe(3 + 1 + 3);
    expect(defenseCoverage(null)).toBeNull();
  });

  it('filters coverage by position and by name or team', () => {
    expect(filterCoverage(players, '', 'CB').map((p) => p.player_id)).toEqual(['00-1', '00-3']);
    expect(filterCoverage(players, 'buf', 'ALL').map((p) => p.player_id)).toEqual(['00-2', '00-3']);
    expect(filterCoverage(players, 'beta', 'CB')).toHaveLength(0);
  });

  it('sorts coverage highest first with a stable tie on the name', () => {
    expect(sortCoverage(players, 'targets').map((p) => p.player_id)).toEqual(['00-1', '00-3', '00-2']);
    expect(sortCoverage(players, 'pass_snaps_estimated')[0].player_id).toBe('00-2');
    expect(players[0].player_id).toBe('00-1'); // input not mutated
  });

  it('keeps only the defensive team columns and sorts lowest first, missing values last', () => {
    const rows = teamDefenseRows([team('A', 0.1, 0.2), team('B', -0.1, null), team('C', 0.0, -0.3)]);
    expect(Object.keys(rows[0])).not.toContain('off_epa_per_play');
    expect(sortTeams(rows, 'def_epa_per_play').map((r) => r.team)).toEqual(['B', 'C', 'A']);
    expect(sortTeams(rows, 'def_early_down_epa').map((r) => r.team)).toEqual(['C', 'A', 'B']);
    expect(teamDefenseRows(null)).toEqual([]);
  });

  it('formats EPA with a real minus sign and rates as percentages, never NaN', () => {
    expect(formatTeamValue(-0.0456, 'epa')).toBe('−0.046');
    expect(formatTeamValue(0.1, 'epa')).toBe('+0.100');
    expect(formatTeamValue(48.9, 'pct')).toBe('48.9%');
    expect(formatTeamValue(null, 'pct')).toBe('—');
    expect(formatTeamValue(Number.NaN, 'epa')).toBe('—');
  });

  it('reports the games window only when every team shares it', () => {
    const same = teamDefenseRows([team('A', 0, 0), team('B', 0, 0)]);
    expect(teamWindow(same)).toBe(4);
    const mixed: TeamDefenseRow[] = [...same, { ...same[0], team: 'C', games_in_sample: 3 }];
    expect(teamWindow(mixed)).toBeNull();
  });

  it('composes the page data and leaves a missing file empty', () => {
    const d = buildDefensePageData(leaders, null, null, [team('A', 0, 0)]);
    expect(d.leaders?.cards).toHaveLength(2);
    expect(d.coverage).toBeNull();
    expect(d.deterrence).toBeNull();
    expect(d.teams).toHaveLength(1);
    expect(d.generated_at).toBe('2026-12-09T22:05:05Z');
  });
});
