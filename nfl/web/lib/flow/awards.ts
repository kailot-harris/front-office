/**
 * Game awards from per-play win-probability change (NBA_analytics#373; the twin
 * ticket NFL_analytics#290 uses this same file, so the method is identical in
 * both sports). Every sport-specific detail is injected through one resolver,
 * `PlayersOnPlay`; nothing below this line knows which sport it is scoring.
 *
 * Method
 * ------
 * A play's value is the change in the home team's stored win probability across
 * it, `homeWp[i] - homeWp[i - 1]`, seen from each team's side (the away team's
 * value is the negative of the home team's). The team whose probability rose has
 * its players on the play split the gain evenly; the other team's players on the
 * play split the loss evenly. All three awards use net totals, gains minus
 * losses.
 *
 * Offense is the team holding possession on the play (`play.side`, the team ESPN
 * credits the play to); defense is the other team. The ticket's examples - a
 * block, steal, defensive rebound, sack or interception - need no special case:
 * those players are on the non-possession team, so the rule already books their
 * credit as defense.
 *
 * Nothing is substituted for missing data. `homeWp` is null for a whole game
 * when the pre-game inputs were unavailable, and the first play has no
 * predecessor to measure a change against, so neither yields a value. Win
 * probability is read from the archive as stored and never recomputed here, so
 * these awards do not move when the live model is refit.
 */
import type { FlowArchive, FlowPlay } from '@/lib/flow/archiveSchema';

export type TeamSide = 'home' | 'away';

/** Shown instead of the awards when the archived game has no stored win probability. */
export const AWARDS_UNAVAILABLE_MESSAGE = 'Awards unavailable for this game.';

/** The awards stay hidden until the second half starts. */
export const AWARDS_FIRST_PERIOD = 3;

/**
 * Credits are compared at this tolerance before two players are called tied, so
 * that an even split of the same win-probability change does not separate two
 * players on floating-point noise alone.
 */
export const AWARDS_TIE_EPSILON = 1e-9;

/** One player credited on one play, with the team they play for. */
export interface AwardPlayer {
  id: string;
  name: string;
  side: TeamSide;
}

/**
 * The players credited on a play. Sport-specific: the names and team sides live
 * in the play's `nba` / `nfl` block, so each repo supplies its own resolver
 * (lib/flow/nbaAwards.ts, lib/flow/nflAwards.ts). Players whose team cannot be
 * established are left out rather than guessed.
 */
export type PlayersOnPlay = (play: FlowPlay) => AwardPlayer[];

/** A player's net win-probability credit, in win-probability units (0..1 scale). */
export interface AwardTotals {
  id: string;
  name: string;
  side: TeamSide;
  /** Net credit on plays where the player's team had possession. */
  offense: number;
  /** Net credit on plays where the other team had possession. */
  defense: number;
  /**
   * Net credit over every play. Equal to `offense + defense` except on plays
   * whose possession the archive does not record, which count here only.
   */
  net: number;
}

/** Which players lead an award, and the net total they lead it with. */
export interface AwardLeaders {
  players: AwardTotals[];
  value: number;
}

export interface GameAwards {
  /** False when the game stores no win probability; the card shows the message instead. */
  available: boolean;
  /** The winning team, or null when the archived final score is level. */
  winningSide: TeamSide | null;
  /** Winning-team player with the highest net offensive total. */
  offensive: AwardLeaders | null;
  /** Winning-team player with the highest net defensive total. */
  defensive: AwardLeaders | null;
  /** Highest net total over all plays, either team. */
  impact: AwardLeaders | null;
}

/**
 * The change in home win probability across play `index`, or null when it cannot
 * be measured: the game stores no win probability, or this is the first play and
 * so has no predecessor.
 */
export function playValue(plays: readonly FlowPlay[], index: number): number | null {
  if (index <= 0 || index >= plays.length) return null;
  const now = plays[index]?.homeWp;
  const before = plays[index - 1]?.homeWp;
  if (now == null || before == null) return null;
  return now - before;
}

/** The team that won, or null when the archived final score is level. */
export function winningSide(archive: FlowArchive): TeamSide | null {
  if (archive.home.score > archive.away.score) return 'home';
  if (archive.away.score > archive.home.score) return 'away';
  return null;
}

/** True once the replay has reached the second half. */
export function awardsVisibleAt(plays: readonly FlowPlay[], index: number): boolean {
  const play = plays[index];
  return play != null && play.period >= AWARDS_FIRST_PERIOD;
}

/**
 * Net offensive, defensive and overall credit per player over `plays[0..through]`.
 *
 * On each play the gaining team's players split that play's win-probability gain
 * evenly between them, and the conceding team's players split the same amount as
 * a loss. A team with no credited players on a play simply has nobody to split
 * its share between.
 */
export function awardTotals(
  plays: readonly FlowPlay[],
  playersOn: PlayersOnPlay,
  through: number,
): AwardTotals[] {
  const totals = new Map<string, AwardTotals>();
  const last = Math.min(through, plays.length - 1);

  for (let i = 0; i <= last; i++) {
    const value = playValue(plays, i);
    if (value == null || value === 0) continue;

    const play = plays[i];
    const players = playersOn(play);
    if (players.length === 0) continue;

    const gainingSide: TeamSide = value > 0 ? 'home' : 'away';
    const magnitude = Math.abs(value);

    for (const side of ['home', 'away'] as const) {
      const onSide = players.filter((p) => p.side === side);
      if (onSide.length === 0) continue;
      const share = (side === gainingSide ? magnitude : -magnitude) / onSide.length;

      for (const player of onSide) {
        const row =
          totals.get(player.id) ??
          { id: player.id, name: player.name, side: player.side, offense: 0, defense: 0, net: 0 };
        row.net += share;
        if (play.side === player.side) row.offense += share;
        else if (play.side != null) row.defense += share;
        totals.set(player.id, row);
      }
    }
  }

  return [...totals.values()];
}

/**
 * The players with the highest value of `metric`, including every player tied for
 * it. Null when no player qualifies. A negative leader is still the leader: the
 * award names whoever did best, not only players who finished in credit.
 */
export function leadersBy(
  totals: readonly AwardTotals[],
  metric: (t: AwardTotals) => number,
  eligible: (t: AwardTotals) => boolean = () => true,
): AwardLeaders | null {
  const pool = totals.filter(eligible);
  if (pool.length === 0) return null;

  const best = pool.reduce((max, t) => Math.max(max, metric(t)), -Infinity);
  if (!Number.isFinite(best)) return null;

  const players = pool
    .filter((t) => Math.abs(metric(t) - best) <= AWARDS_TIE_EPSILON)
    .sort((a, b) => a.name.localeCompare(b.name) || a.id.localeCompare(b.id));

  return { players, value: best };
}

/**
 * The three awards as of play `through`, from the archive's stored win
 * probability. Pass the last play index for the final winners.
 *
 * The offensive and defensive awards are limited to the winning team, so a game
 * archived with a level final score leaves them null and names only an impact
 * player.
 */
export function computeGameAwards(
  archive: FlowArchive,
  playersOn: PlayersOnPlay,
  through: number,
): GameAwards {
  const winner = winningSide(archive);
  const totals = awardTotals(archive.plays, playersOn, through);
  const available = totals.length > 0;

  if (!available) {
    return { available: false, winningSide: winner, offensive: null, defensive: null, impact: null };
  }

  const onWinner = (t: AwardTotals) => winner != null && t.side === winner;

  return {
    available: true,
    winningSide: winner,
    offensive: winner == null ? null : leadersBy(totals, (t) => t.offense, onWinner),
    defensive: winner == null ? null : leadersBy(totals, (t) => t.defense, onWinner),
    impact: leadersBy(totals, (t) => t.net),
  };
}

/**
 * A net total written in percentage points, the unit the card shows. Credits are
 * accumulated on win probability's 0..1 scale, so a 0.0423 net reads "+4.2 pp".
 */
export function formatNetPoints(value: number): string {
  const points = value * 100;
  const rounded = Math.abs(points) < 0.05 ? 0 : points;
  return `${rounded > 0 ? '+' : rounded < 0 ? '-' : ''}${Math.abs(rounded).toFixed(1)} pp`;
}
