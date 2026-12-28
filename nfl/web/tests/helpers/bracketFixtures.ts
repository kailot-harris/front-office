/** Builders for the bracket tests (NFL_analytics#507): the 27 December 2026 seeds, made-up games. */
import type { PostseasonDataset, PostseasonGame, ProjectedField, RoundCode } from '@/lib/postseason/types';

type Conf = 'AFC' | 'NFC';
export const SEEDS: Record<Conf, [string, string, string, number, number][]> = {
  AFC: [
    ['BUF', 'Buffalo Bills', '13-2', 0.867, 1], ['DEN', 'Denver Broncos', '11-4', 0.733, 1],
    ['JAX', 'Jacksonville Jaguars', '10-4', 0.714, 1], ['CIN', 'Cincinnati Bengals', '10-5', 0.667, 0.973],
    ['KC', 'Kansas City Chiefs', '9-5', 0.643, 0.946], ['PIT', 'Pittsburgh Steelers', '8-5-1', 0.607, 0.755],
    ['NE', 'New England Patriots', '8-6', 0.571, 0.835],
  ],
  NFC: [
    ['SF', 'San Francisco 49ers', '13-1', 0.929, 1], ['CHI', 'Chicago Bears', '12-3', 0.8, 1],
    ['NYG', 'New York Giants', '8-5-1', 0.607, 0.837], ['CAR', 'Carolina Panthers', '8-6', 0.571, 1],
    ['DET', 'Detroit Lions', '11-3', 0.786, 1], ['MIN', 'Minnesota Vikings', '10-5', 0.667, 0.974],
    ['SEA', 'Seattle Seahawks', '10-5', 0.667, 0.966],
  ],
};
const side = (conf: Conf, seed: number) => {
  const [team, name, record] = SEEDS[conf][seed - 1];
  return { team, name, record, seed };
};
const LABELS: Record<RoundCode, [string, string]> = {
  WC: ['wild_card', 'Wild Card'], DIV: ['divisional', 'Divisional'],
  CON: ['conference', 'Conference Championships'], SB: ['super_bowl', 'Super Bowl'],
};

export function game(
  round: RoundCode, conf: Conf, awaySeed: number, homeSeed: number,
  opts: { winnerSeed?: number } & Partial<PostseasonGame> = {},
): PostseasonGame {
  const { winnerSeed, ...over } = opts;
  const home = side(conf, homeSeed);
  const away = side(conf, awaySeed);
  const done = winnerSeed != null;
  const week = { WC: 19, DIV: 20, CON: 21, SB: 22 }[round];
  return {
    game_id: `2026_${week}_${away.team}_${home.team}`, conference: conf, gameday: '2027-01-09',
    kickoff: '2027-01-09T21:30:00Z', neutral_site: round === 'SB', state: done ? 'final' : 'scheduled', home, away,
    home_score: done ? (winnerSeed === homeSeed ? 27 : 17) : null,
    away_score: done ? (winnerSeed === homeSeed ? 13 : 24) : null,
    winner: done ? side(conf, winnerSeed).team : null,
    forecast: { kind: done ? 'pregame' : 'current', home_win_probability: 0.61, generated_at: null },
    forecast_correct: null, ...over,
  };
}

const ROUND_OF: Record<string, RoundCode> = { 19: 'WC', 20: 'DIV', 21: 'CON', 22: 'SB' };
export function postseason(games: PostseasonGame[]): PostseasonDataset {
  const finals = games.filter((g) => g.state === 'final').length;
  return {
    schema_version: 1, sport: 'nfl', season: 2026, generated_at: '2027-01-08T09:25:00Z',
    status: games.length ? 'in_progress' : 'not_set', regular_season_complete: games.length > 0, seeds_verified: games.length > 0,
    rounds: (['WC', 'DIV', 'CON', 'SB'] as const).map((code) => ({
      code, key: LABELS[code][0], label: LABELS[code][1], games: games.filter((g) => ROUND_OF[g.game_id.slice(5, 7)] === code),
    })),
    summary: { games_scheduled: games.length, games_final: finals, graded: 0, correct: 0 },
  };
}

export function field(): ProjectedField {
  const conf = (c: Conf, next_out: [string, string, number][], level: ProjectedField['conferences'][0]['level_on_record']) => ({
    conference: c,
    seeds: SEEDS[c].map(([team, name, record, win_pct, playoff_prob], i) => ({
      seed: i + 1, team, name, role: i < 4 ? ('division_winner' as const) : ('wildcard' as const), record, win_pct, playoff_prob,
    })),
    wild_card: [2, 3, 4].map((h) => ({ home_seed: h, away_seed: 9 - h })),
    next_out: next_out.map(([team, name, playoff_prob]) => ({ team, name, playoff_prob })),
    level_on_record: level,
  });
  return {
    schema_version: 1, sport: 'nfl', season: 2026, generated_at: '2026-12-27T09:26:00Z', as_of: '2026-12-27T09:25:02Z',
    status: 'projected',
    conferences: [
      conf('AFC', [['CLE', 'Cleveland Browns', 0.491]], [{ record: '8-6', in_field: ['NE'], out: ['CLE'] }]),
      conf('NFC', [['WAS', 'Washington Commanders', 0.163], ['GB', 'Green Bay Packers', 0.034]], [{ record: '10-5', in_field: ['MIN', 'SEA'], out: [] }]),
    ],
    byes: [],
  };
}

/** The file once every Wild Card game is scheduled: no projection, only the two bye clubs. */
export function bracketSet(): ProjectedField {
  return {
    ...field(), status: 'bracket_set', conferences: [],
    byes: (['AFC', 'NFC'] as const).map((conference) => ({ conference, ...side(conference, 1) })),
  };
}
