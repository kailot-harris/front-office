/**
 * Pure view helpers for the Postseason page (front-office#287). No React here, so the
 * rules are unit-tested directly.
 */
import type { PostseasonDataset, PostseasonGame, PostseasonRound } from './types';

/** Rounds that have games, newest first (the current round leads the page). */
export function playedRoundsNewestFirst(data: PostseasonDataset): PostseasonRound[] {
  return data.rounds.filter((r) => r.games.length > 0).reverse();
}

/** The next round with no games yet, if the bracket has started and is not complete. */
export function nextUnsetRound(data: PostseasonDataset): PostseasonRound | null {
  if (data.status !== 'in_progress') return null;
  return data.rounds.find((r) => r.games.length === 0) ?? null;
}

/** Games grouped AFC first, then NFC, then the Super Bowl (no conference). */
export function byConference(games: PostseasonGame[]): { label: string | null; games: PostseasonGame[] }[] {
  const groups: { label: string | null; games: PostseasonGame[] }[] = [];
  for (const conf of ['AFC', 'NFC'] as const) {
    const g = games.filter((x) => x.conference === conf);
    if (g.length) groups.push({ label: conf, games: g });
  }
  const rest = games.filter((x) => x.conference !== 'AFC' && x.conference !== 'NFC');
  if (rest.length) groups.push({ label: null, games: rest });
  return groups;
}

const LIVE_LOOKBACK_MS = 6 * 3600_000;
const LIVE_LOOKAHEAD_MS = 12 * 3600_000;

/**
 * ESPN event ids worth polling: games not yet final in the file whose kickoff is within
 * 12 hours ahead or 6 hours behind `now`. Games further out are not on today's scoreboard.
 */
export function liveTrackedIds(data: PostseasonDataset, eventIds: Record<string, string>, now: number): string[] {
  const out: string[] = [];
  for (const r of data.rounds) {
    for (const g of r.games) {
      if (g.state === 'final' || !g.kickoff) continue;
      const ko = Date.parse(g.kickoff);
      if (Number.isNaN(ko) || ko - now > LIVE_LOOKAHEAD_MS || now - ko > LIVE_LOOKBACK_MS) continue;
      const id = eventIds[g.game_id];
      if (id) out.push(id);
    }
  }
  return out;
}

/** The side the forecast favours and its probability (home on an exact 50%, as the grading does). */
export function forecastPick(g: PostseasonGame): { team: string; probability: number } | null {
  if (!g.forecast) return null;
  const p = g.forecast.home_win_probability;
  return p >= 0.5 ? { team: g.home.team, probability: p } : { team: g.away.team, probability: 1 - p };
}

export const pct = (p: number) => `${Math.round(p * 100)}%`;

/** "Sat, Jan 9 · 4:30 PM ET" in US Eastern time, the NFL's own schedule clock. */
export function formatKickoff(iso: string | null, gameday: string): string {
  if (!iso) return `${gameday} · time to be announced`;
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return gameday;
  const day = new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', weekday: 'short', month: 'short', day: 'numeric' }).format(d);
  const time = new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', hour: 'numeric', minute: '2-digit' }).format(d);
  return `${day} · ${time} ET`;
}
