/**
 * NFL half of the game awards (NFL_analytics#290): the one sport-specific step,
 * which is reading the players credited on a play out of the archive. The method
 * itself lives in lib/flow/awards.ts, byte-identical to the NBA repo's copy
 * (NBA_analytics#373), so both sports score games the same way.
 *
 * Every play counts, including special teams and returns
 * -----------------------------------------------------
 * Each archived participant carries the team they play for, resolved at archive
 * time from the summary feed's own box score (nflArchive.athleteTeams). So this
 * resolver reads the side off the play exactly as the NBA one does, and infers
 * nothing from the role.
 *
 * That is what lets kickoffs, punts, field goals and turnover returns be scored
 * like any other play. A role cannot place a player on those: after a change of
 * possession the tacklers are the team that just had the ball, so `tackler ->
 * the defending team` is backwards on a return and right on a snap. The stored
 * side is simply correct in both cases, so there is no play-type list, no
 * special-teams branch, and no exclusion of a whole class of play.
 *
 * Offense and defense then follow the shared rule unchanged: offense is the team
 * with possession on the play, defense is the other team. A sack, an
 * interception or a tackle on a kick return books as defense because those
 * players are on the non-possession team. On a punt the punting team has
 * possession, so coverage counts as offense and the return counts as defense --
 * the ticket's definition applied to a play where neither word is colloquial.
 * The impact award uses net credit over all plays, so it does not depend on
 * where that line falls.
 *
 * Who is on a play without being credited with it
 * ----------------------------------------------
 * Two things in ESPN's participant lists would otherwise hand a player credit
 * for something they did not do. Both are about which players a play lists, not
 * about which plays count, so neither removes a play from the scoring.
 *
 * 1. `snapper` and `penalized` name a player who is on the play without being
 *    credited with making it: a long snapper, or a lineman flagged for a foul.
 *    They are also the only two roles the box score does not reliably list,
 *    since such a player often records no statistic -- in a full game checked
 *    against the core plays feed they were the only unresolved participants at
 *    all (8 of 158 plays with participants).
 *
 * 2. ESPN files a touchdown and the point-after that follows it as one play.
 *    "C.Hubbard right guard for 3 yards, TOUCHDOWN. R.Fitzgerald extra point is
 *    GOOD" is a single item listing the running back and the kicker alike, so an
 *    even split would pay the kicker half of the touchdown's win-probability
 *    gain. Over a game that is decisive: in the game above it made the kicker
 *    the offensive player of the match at +32.2 pp, ahead of the back who scored
 *    three times. The extra point is a separate scoring act worth a fraction of
 *    the touchdown, so the crew that only took the point-after is not credited
 *    with the touchdown it is bundled into.
 *
 *    A `patScorer` or `patPasser` in the list is what says a play carries a
 *    point-after at all, and that participant's team is the converting team, so
 *    the exclusion is read off the participants rather than off the play type.
 *    Both parts matter. A field goal lists no point-after role, so the kicker is
 *    the play and keeps all of it. And on a kickoff returned for a score the
 *    kicking team's kicker holds the same bare `kicker` role as the kicker who
 *    then converts -- only their teams separate them, so a rule that went by
 *    play type would strip the wrong one.
 *
 *    `patPasser` covers the two-point conversion as well, so a player whose only
 *    part in the play was converting is left out of it too -- the same judgement
 *    for the same reason. It reaches only a player who did nothing else on the
 *    play, since a player's roles are judged together.
 */
import type { FlowArchive, FlowPlay, NflParticipant } from '@/lib/flow/archiveSchema';
import { computeGameAwards, type AwardPlayer, type GameAwards, type PlayersOnPlay } from '@/lib/flow/awards';

/**
 * Roles that put a player on the play without crediting them with it. See the
 * file comment: these are not awards candidates, and are also the roles the box
 * score is least likely to place.
 */
export const NFL_UNCREDITED_ROLES: ReadonlySet<string> = new Set(['snapper', 'penalized']);

/**
 * The roles that only exist on a point-after attempt. One of these in a play's
 * participant list is what says the play carries a point-after, and the player
 * holding it is on the converting team.
 */
export const NFL_POINT_AFTER_ROLES: ReadonlySet<string> = new Set(['patScorer', 'patPasser']);

/**
 * Roles that make up the crew on a point-after attempt. On a play that carries
 * one these belong to the point-after rather than to the touchdown; on a field
 * goal, which lists no point-after role, they are the play itself.
 */
export const NFL_KICK_CREW_ROLES: ReadonlySet<string> = new Set(['kicker', 'holder', ...NFL_POINT_AFTER_ROLES]);

/** True when a participant's role makes them a candidate for credit on any play. */
export const nflRoleIsCredited = (role: string): boolean => !NFL_UNCREDITED_ROLES.has(role);

/**
 * The participants credited on a play, before their team is checked: everyone
 * whose role credits them, less the crew of a point-after bundled into the play.
 */
export function nflCreditedParticipants(play: FlowPlay): NflParticipant[] {
  const credited = (play.nfl?.participants ?? []).filter((p) => nflRoleIsCredited(p.role));
  const pointAfter = credited.find((p) => NFL_POINT_AFTER_ROLES.has(p.role));
  if (!pointAfter) return credited;

  // A player's roles are judged together: the scorer is often listed twice
  // (`rusher` and `scorer`), and the kicker as both `kicker` and `patScorer`.
  const rolesOf = new Map<string, string[]>();
  for (const p of credited) rolesOf.set(p.athleteId, [...(rolesOf.get(p.athleteId) ?? []), p.role]);

  // The converting team is the one the point-after role is on. If the archive
  // could not place that player, team is no help and every kick-crew-only
  // player on the play is left out.
  const side = pointAfter.side;
  return credited.filter(
    (p) => !((side == null || p.side === side) && (rolesOf.get(p.athleteId) ?? []).every((r) => NFL_KICK_CREW_ROLES.has(r))),
  );
}

/**
 * The players credited on an NFL play, each with the team they play for as the
 * archive stored it.
 *
 * A player the archive could not place on a team takes the whole play out of the
 * scoring rather than being dropped from it: the method splits a play's value
 * evenly between the players on each side, so an incomplete set would give a
 * wrong denominator, not a partial answer.
 */
export const nflPlayersOnPlay: PlayersOnPlay = (play: FlowPlay): AwardPlayer[] => {
  const credited = nflCreditedParticipants(play);
  if (credited.length === 0) return [];
  if (credited.some((p) => p.side == null)) return [];

  const byId = new Map<string, AwardPlayer>();
  for (const p of credited) {
    // A player listed in two roles on one play is one player, not two shares.
    if (p.side == null || byId.has(p.athleteId)) continue;
    byId.set(p.athleteId, { id: p.athleteId, name: p.name ?? p.athleteId, side: p.side });
  }
  return [...byId.values()];
};

/** The three NFL game awards as of play `through`. */
export function nflGameAwards(archive: FlowArchive, through: number): GameAwards {
  return computeGameAwards(archive, nflPlayersOnPlay, through);
}
