/**
 * One playthrough of the playoff bracket for the Playoff Simulator page. A finished playoff game
 * keeps its real winner; every other game is simulated from the power ratings.
 */
import type { PlayoffDataset, PlayoffSeed } from '@/lib/types';
import { normalCdf } from '@/lib/math';
import modelDiagnostics from '@/public/data/model_diagnostics.json';
import type { PostseasonDataset, RoundCode } from './types';

export interface BracketRun {
  status: 'ok';
  champion: PlayoffSeed;
  afc: PlayoffSeed;
  nfc: PlayoffSeed;
  /** The champion's winning margin: real when `superBowlFinal` (null without scores), otherwise simulated. */
  margin: number | null;
  superBowlFinal: boolean;
  /** How many real results this run kept. */
  finishedGames: number;
}

/**
 * no_field: the projected field does not have seven seeds a side.
 * unreadable: the results file has no list of games, so finished games could be missed.
 * mismatch: a finished game is not a matchup this field produces, so the run would contradict it.
 */
export type BracketResult = BracketRun | { status: 'no_field' | 'unreadable' | 'mismatch' };

interface GameResult {
  winner: PlayoffSeed;
  margin: number | null;
  final: boolean;
}

/**
 * mulberry32 — small, fast, deterministic PRNG. Seeded from the matchup key (plus a re-roll
 * counter) so selecting the same matchup/re-roll combination always reproduces identical results
 * (see #128: the previous implementation called Math.random() directly, so nothing was
 * reproducible, and it invented a displayed score margin from the *absolute* rating gap
 * regardless of which side actually won — an upset winner showed the favorite's margin).
 */
function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Deterministic 32-bit hash of a string, used to turn a matchup key into a PRNG seed. */
function hashStringToSeed(str: string): number {
  let h = 2166136261 >>> 0; // FNV-1a offset basis
  for (let i = 0; i < str.length; i++) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

/** Simulate one game from power ratings, with home field for `home` unless the site is neutral. */
function simulateGame(home: PlayoffSeed, away: PlayoffSeed, rng: () => number, isNeutral: boolean): GameResult {
  const hca = isNeutral ? 0 : 1.93;
  const diff = home.power_rating - away.power_rating + hca;
  const homeWins = rng() < normalCdf(diff / modelDiagnostics.margin_sigma);

  // Simulated margin depends on which side actually won, never on the absolute rating gap
  // alone — that was the #128 bug (an upset winner displayed the favorite's larger margin).
  // When the favored side wins, the margin scales with the model's edge; when the lower-rated
  // side upsets the favorite, the margin is a smaller, independent draw that never reuses the
  // favorite's edge-based figure.
  const favoriteWon = homeWins === (diff >= 0);
  const margin = favoriteWon
    ? Math.max(1, Math.round(Math.abs(diff) * 0.4 + rng() * 9))
    : Math.max(1, Math.round(rng() * 6) + 1);

  return { winner: homeWins ? home : away, margin, final: false };
}

export function simulateBracket(
  field: PlayoffDataset,
  postseason: PostseasonDataset | null | undefined,
  rollNumber: number,
): BracketResult {
  if (field.afc_seeds.length !== 7 || field.nfc_seeds.length !== 7) return { status: 'no_field' };

  const teams = (seeds: PlayoffSeed[]) => seeds.map((s) => s.team).join(',');
  const rng = mulberry32(hashStringToSeed(`${teams(field.afc_seeds)}|${teams(field.nfc_seeds)}|roll:${rollNumber}`));

  const rounds = postseason?.season === field.season ? postseason.rounds : [];
  if (!Array.isArray(rounds) || !rounds.every((r) => Array.isArray(r?.games))) return { status: 'unreadable' };
  const finished = rounds.flatMap((r) =>
    r.games.filter((g) => g.state === 'final').map((game) => ({ round: r.code, game })),
  );
  let kept = 0;

  const play = (round: RoundCode, a: PlayoffSeed, b: PlayoffSeed): GameResult => {
    // The better seed hosts. The Super Bowl is at a neutral site, so its order does not matter.
    const [home, away] = round === 'SB' || a.seed < b.seed ? [a, b] : [b, a];
    const real = finished.find(
      ({ round: code, game }) =>
        code === round &&
        [game.home.team, game.away.team].includes(home.team) &&
        [game.home.team, game.away.team].includes(away.team),
    )?.game;
    const winner = [home, away].find((s) => s.team === real?.winner);
    if (real && winner) {
      kept += 1;
      const scored = real.home_score != null && real.away_score != null;
      return { winner, margin: scored ? Math.abs(real.home_score! - real.away_score!) : null, final: true };
    }
    return simulateGame(home, away, rng, round === 'SB');
  };

  const conferenceChampion = (s: PlayoffSeed[]): PlayoffSeed => {
    // Wild Card: 2 vs 7, 3 vs 6, 4 vs 5 (1 has the bye), then reseed: the lowest seed left plays #1.
    const left = [play('WC', s[1], s[6]), play('WC', s[2], s[5]), play('WC', s[3], s[4])]
      .map((g) => g.winner)
      .sort((x, y) => y.seed - x.seed);
    const top = play('DIV', s[0], left[0]).winner;
    const other = play('DIV', left[1], left[2]).winner;
    return play('CON', top, other).winner;
  };

  const afc = conferenceChampion(field.afc_seeds);
  const nfc = conferenceChampion(field.nfc_seeds);
  const superBowl = play('SB', afc, nfc);

  // Every finished game has to be in the run. If one is not, the field and the results disagree.
  if (kept !== finished.length) return { status: 'mismatch' };

  return {
    status: 'ok',
    champion: superBowl.winner,
    afc,
    nfc,
    margin: superBowl.margin,
    superBowlFinal: superBowl.final,
    finishedGames: kept,
  };
}
