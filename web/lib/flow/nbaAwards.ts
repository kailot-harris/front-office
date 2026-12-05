/**
 * NBA half of the game awards (NBA_analytics#373): the one sport-specific step,
 * which is reading the players credited on a play out of the archive. The method
 * itself lives in lib/flow/awards.ts and is shared with NFL_analytics#290.
 *
 * NBA plays already carry `athleteIds` (shooter, assister, blocker, stealer,
 * rebounder). The archive's `nba` block carries `athleteNames` and
 * `athleteSides` in the same order, both taken from ESPN's box-score rosters at
 * archive time. A player ESPN does not place on either roster has a null side
 * and is left out rather than assigned to a team by guesswork.
 */
import type { FlowArchive, FlowPlay } from '@/lib/flow/archiveSchema';
import { computeGameAwards, type AwardPlayer, type GameAwards } from '@/lib/flow/awards';

/** The players credited on an NBA play, with the team each plays for. */
export function nbaPlayersOnPlay(play: FlowPlay): AwardPlayer[] {
  const block = play.nba;
  if (!block) return [];

  const players: AwardPlayer[] = [];
  play.athleteIds.forEach((id, i) => {
    const side = block.athleteSides[i];
    if (side == null) return;
    players.push({ id, name: block.athleteNames[i] || id, side });
  });
  return players;
}

/** The three NBA game awards as of play `through`. */
export function nbaGameAwards(archive: FlowArchive, through: number): GameAwards {
  return computeGameAwards(archive, nbaPlayersOnPlay, through);
}
