/**
 * Advanced box score for the live companion, computed in the browser from
 * ESPN's counting stats (no extra feed). Standard public formulas:
 *
 *   TS%        = PTS / (2 * (FGA + 0.44 * FTA))
 *   eFG%       = (FGM + 0.5 * 3PM) / FGA
 *   USG%       = (FGA + 0.44 FTA + TOV) * (team MIN / 5) / (MIN * (team FGA + 0.44 team FTA + team TOV))
 *   Game Score = PTS + 0.4 FGM - 0.7 FGA - 0.4 (FTA - FTM) + 0.7 OREB + 0.3 DREB + STL + 0.7 AST + 0.7 BLK - 0.4 PF - TOV
 *   Possessions = FGA - OREB + TOV + 0.44 FTA (each team; the game uses their average)
 *   Pace       = possessions per 48 minutes of game time played
 *   ORtg/DRtg  = points scored / allowed per 100 possessions
 *   Four factors: eFG%, TOV% (TOV / poss), ORB% (OREB / (OREB + opp DREB)), FT rate (FTM / FGA)
 *
 * Every rate returns null when its denominator is zero, so the UI shows a dash
 * instead of 0% or NaN early in a game.
 */
import type { BoxPlayer, BoxTeam } from '@/lib/live/espnAdapter';

export const FTA_WEIGHT = 0.44;

const ratio = (n: number, d: number): number | null => (d > 0 ? n / d : null);

export interface Totals {
  min: number;
  pts: number;
  fgm: number;
  fga: number;
  tpm: number;
  tpa: number;
  ftm: number;
  fta: number;
  oreb: number;
  dreb: number;
  reb: number;
  ast: number;
  tov: number;
  stl: number;
  blk: number;
  pf: number;
}

export function teamTotals(team: BoxTeam): Totals {
  const t: Totals = { min: 0, pts: 0, fgm: 0, fga: 0, tpm: 0, tpa: 0, ftm: 0, fta: 0, oreb: 0, dreb: 0, reb: 0, ast: 0, tov: 0, stl: 0, blk: 0, pf: 0 };
  for (const p of team.players) for (const k of Object.keys(t) as (keyof Totals)[]) t[k] += p[k];
  return t;
}

export const trueShooting = (s: Pick<Totals, 'pts' | 'fga' | 'fta'>) => ratio(s.pts, 2 * (s.fga + FTA_WEIGHT * s.fta));
export const effectiveFg = (s: Pick<Totals, 'fgm' | 'tpm' | 'fga'>) => ratio(s.fgm + 0.5 * s.tpm, s.fga);
export const possessions = (s: Pick<Totals, 'fga' | 'oreb' | 'tov' | 'fta'>) => s.fga - s.oreb + s.tov + FTA_WEIGHT * s.fta;

export function gameScore(p: Pick<BoxPlayer, 'pts' | 'fgm' | 'fga' | 'fta' | 'ftm' | 'oreb' | 'dreb' | 'stl' | 'ast' | 'blk' | 'pf' | 'tov'>): number {
  return p.pts + 0.4 * p.fgm - 0.7 * p.fga - 0.4 * (p.fta - p.ftm) + 0.7 * p.oreb + 0.3 * p.dreb + p.stl + 0.7 * p.ast + 0.7 * p.blk - 0.4 * p.pf - p.tov;
}

export function usage(p: BoxPlayer, team: Totals): number | null {
  const teamUse = team.fga + FTA_WEIGHT * team.fta + team.tov;
  if (p.min <= 0 || teamUse <= 0 || team.min <= 0) return null;
  return ((p.fga + FTA_WEIGHT * p.fta + p.tov) * (team.min / 5)) / (p.min * teamUse);
}

export interface AdvancedPlayer {
  id: string;
  name: string;
  min: number;
  ts: number | null;
  efg: number | null;
  usg: number | null;
  astTo: number | null;
  gmsc: number;
}

export function advancedPlayers(team: BoxTeam): AdvancedPlayer[] {
  const tot = teamTotals(team);
  return team.players
    .filter((p) => !p.dnp && p.min > 0)
    .map((p) => ({
      id: p.id,
      name: p.name,
      min: p.min,
      ts: trueShooting(p),
      efg: effectiveFg(p),
      usg: usage(p, tot),
      astTo: p.tov > 0 ? p.ast / p.tov : null,
      gmsc: gameScore(p),
    }))
    .sort((a, b) => b.min - a.min);
}

export interface AdvancedTeam {
  teamId: string;
  abbr: string;
  poss: number;
  pace: number | null;
  ortg: number | null;
  drtg: number | null;
  efg: number | null;
  ts: number | null;
  tovPct: number | null;
  orbPct: number | null;
  ftRate: number | null;
}

/** Team ratings for both teams. `gameSecondsPlayed` is game time elapsed (for pace). */
export function advancedTeams(box: { teams: BoxTeam[] }, gameSecondsPlayed: number): AdvancedTeam[] {
  if (box.teams.length !== 2) return [];
  const tot = box.teams.map(teamTotals);
  const poss = tot.map(possessions);
  const gamePoss = (poss[0] + poss[1]) / 2;
  return box.teams.map((team, i) => {
    const t = tot[i];
    const o = tot[1 - i];
    return {
      teamId: team.teamId,
      abbr: team.abbr,
      poss: gamePoss,
      pace: gameSecondsPlayed > 0 && gamePoss > 0 ? (gamePoss * 2880) / gameSecondsPlayed : null,
      ortg: gamePoss > 0 ? (100 * t.pts) / gamePoss : null,
      drtg: gamePoss > 0 ? (100 * o.pts) / gamePoss : null,
      efg: effectiveFg(t),
      ts: trueShooting(t),
      tovPct: gamePoss > 0 ? t.tov / gamePoss : null,
      orbPct: ratio(t.oreb, t.oreb + o.dreb),
      ftRate: ratio(t.ftm, t.fga),
    };
  });
}
