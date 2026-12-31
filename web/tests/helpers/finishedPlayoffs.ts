/** A postseason.json whose first rounds are finished, built from the real projected field. */
import type { PlayoffDataset, PlayoffSeed } from '@/lib/types';
import type { PostseasonDataset, PostseasonGame, RoundCode } from '@/lib/postseason/types';

const LABELS: Record<RoundCode, string> = { WC: 'Wild Card', DIV: 'Divisional', CON: 'Conference Championships', SB: 'Super Bowl' };

function game(code: RoundCode, conference: 'AFC' | 'NFC' | null, home: PlayoffSeed, away: PlayoffSeed, winner: PlayoffSeed | null): PostseasonGame {
  const side = (s: PlayoffSeed) => ({ team: s.team, name: s.team_name, seed: s.seed, record: null });
  const score = (s: PlayoffSeed) => (winner ? (s === winner ? 27 : 10) : null);
  return {
    game_id: `${code}_${away.team}_${home.team}`, conference, gameday: '2027-01-10', kickoff: null, neutral_site: code === 'SB',
    state: winner ? 'final' : 'scheduled', home: side(home), away: side(away), home_score: score(home), away_score: score(away),
    winner: winner?.team ?? null, forecast: null, forecast_correct: null,
  };
}

/**
 * The upset path: seeds 7, 6 and 5 win the Wild Card games, 7 beats the top seed, 5 beats 6,
 * 7 wins the conference, and the AFC wins the Super Bowl. `through` is the last finished round.
 */
export function finishedPlayoffs(field: PlayoffDataset, through: RoundCode | 'none'): PostseasonDataset {
  const games: Record<RoundCode, PostseasonGame[]> = { WC: [], DIV: [], CON: [], SB: [] };
  for (const [conf, s] of [['AFC', field.afc_seeds], ['NFC', field.nfc_seeds]] as const) {
    games.WC.push(game('WC', conf, s[1], s[6], s[6]), game('WC', conf, s[2], s[5], s[5]), game('WC', conf, s[3], s[4], s[4]));
    games.DIV.push(game('DIV', conf, s[0], s[6], s[6]), game('DIV', conf, s[4], s[5], s[4]));
    games.CON.push(game('CON', conf, s[4], s[6], s[6]));
  }
  games.SB.push(game('SB', null, field.nfc_seeds[6], field.afc_seeds[6], field.afc_seeds[6]));
  const order: RoundCode[] = ['WC', 'DIV', 'CON', 'SB'];
  const last = through === 'none' ? -1 : order.indexOf(through);
  const rounds = order.map((code, i) => ({ code, key: code, label: LABELS[code], games: i <= last ? games[code] : [] }));
  const n = rounds.reduce((sum, r) => sum + r.games.length, 0);
  return {
    schema_version: 1, sport: 'nfl', season: field.season, generated_at: field.generated_at,
    status: last < 0 ? 'not_set' : last === 3 ? 'complete' : 'in_progress',
    regular_season_complete: last >= 0, seeds_verified: last >= 0, rounds,
    summary: { games_scheduled: n, games_final: n, graded: 0, correct: 0 },
  };
}
