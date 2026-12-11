/**
 * NBA archive adapter for the flow match check (front-office#429).
 *
 * Turns the rows of a stored NBA flow archive into inputs for the shared NBA model
 * (shared-ui/live/wp/nbaLiveWp.js liveHomeWp), the same way the NBA app's
 * web/lib/live/keyMoments.ts playWps and web/lib/live/possession.ts do when the archive
 * is written. It is the reference the NBA move (#430) is checked against: NBA's own
 * adapter on the shared layer must give the same inputs.
 *
 * Possession: who has the ball after each play, from the play's type, side, shooting
 * and scoring (archive `type`, `side`, `nba.shooting`, `scoring`). The term's parameters
 * come from the sport's live_params.json (points_per_possession, offensive_rebound_rate):
 * archives do not store them, so a refit since the archive was written shows up as a
 * mismatch, which is what the match check is for.
 */
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { liveHomeWp } from '../../../shared-ui/live/wp/nbaLiveWp.js';

export const sport = 'nba';

/** Context the adapter needs beyond the archive, read from the sport's published data. */
export function loadContext(webDir) {
  const file = join(webDir, 'public/data/live_params.json');
  if (!existsSync(file)) return { ok: false, error: `missing ${file}` };
  const lp = JSON.parse(readFileSync(file, 'utf8'));
  const wp = lp.win_probability ?? {};
  const ppp = wp.points_per_possession;
  const orb = wp.offensive_rebound_rate;
  if (!(Number.isFinite(ppp) && ppp > 0) || !(Number.isFinite(orb) && orb >= 0 && orb <= 1)) {
    return { ok: false, error: 'live_params.json win_probability has no usable possession parameters' };
  }
  return { ok: true, ctx: { possession: { pointsPerPossession: ppp, offensiveReboundRate: orb }, modelVersion: lp.model_version ?? null } };
}

const other = (s) => (s === 'home' ? 'away' : 'home');

/** Mirrors NBA web/lib/live/possession.ts isTurnover. */
export function isTurnover(type) {
  return (type.includes('Turnover') && type !== 'No Turnover') || type === 'Traveling' || type === 'Offensive Foul' || type === 'Offensive Charge';
}

/** Mirrors NBA web/lib/live/possession.ts possessionAfter. */
export function possessionAfter(prev, { type, side, shooting, scoring }) {
  if (type === 'End Period' || type === 'End Game') return 'none';
  if (type.startsWith('Free Throw')) {
    const m = /(\d+) of (\d+)$/.exec(type);
    if (!m || side == null) return prev;
    const k = Number(m[1]);
    const n = Number(m[2]);
    if (k < n) return side;
    if (/Flagrant|Clear Path/.test(type)) return side;
    return scoring ? other(side) : `loose_${side}`;
  }
  if (side == null) return prev;
  if (shooting) return scoring ? other(side) : `loose_${side}`;
  if (type === 'Offensive Rebound' || type === 'Defensive Rebound') return side;
  if (isTurnover(type)) return other(side);
  if (type === 'Jumpball' || type === 'Jump Ball') return side;
  return prev;
}

/** Mirrors NBA web/lib/live/possession.ts possessionPoints. */
export function possessionPoints(state, { pointsPerPossession, offensiveReboundRate }) {
  const half = pointsPerPossession / 2;
  const loose = (2 * offensiveReboundRate - 1) * half;
  switch (state) {
    case 'home': return half;
    case 'away': return -half;
    case 'loose_home': return loose;
    case 'loose_away': return -loose;
    default: return 0;
  }
}

/** Model inputs after each stored play, in stored order. */
export function modelInputs(archive, ctx) {
  const { margin, sigma } = archive.wpInputs;
  let st = 'none';
  return archive.plays.map((p) => {
    st = possessionAfter(st, { type: p.type, side: p.side, shooting: p.nba?.shooting ?? false, scoring: p.scoring });
    return {
      state: 'in',
      lead: p.homeScore - p.awayScore,
      period: p.period,
      clockSec: p.clockSec,
      margin,
      sigma,
      possessionPoints: possessionPoints(st, ctx.possession),
    };
  });
}

/** The shared NBA model. */
/**
 * The adapter (contracts.js SportFlowAdapter, archive side only) and the shared NBA model
 * (SportWpModel) for one web directory, or `{ ok: false, error }`.
 */
export function createAdapter(webDir) {
  const r = loadContext(webDir);
  if (!r.ok) return r;
  const ctx = r.ctx;
  return {
    ok: true,
    adapter: { sport, regulationPeriods: 4, modelInputs: (game) => modelInputs(game, ctx) },
    model: { sport, version: ctx.modelVersion ?? 'unversioned', homeWp: (input) => liveHomeWp(input) },
  };
}

/** Shared live-model modules whose golden cases (wp/_fixtures/parity.json) are this sport's live check. */
export const liveModules = ['nbaLiveWp'];
