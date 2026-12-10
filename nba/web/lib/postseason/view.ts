/**
 * Pure view helpers for the Postseason page (front-office#288). No React here, so the
 * rules are unit-tested directly.
 */
import type { Conference, PlayInGame, PostseasonDataset, PostseasonRound, PostseasonSeries } from './types';

/** Rounds that have series, newest first (the current round leads the page). */
export function playedRoundsNewestFirst(data: PostseasonDataset): PostseasonRound[] {
  return data.rounds.filter((r) => r.series.length > 0).reverse();
}

/** The next round with no series yet, while the postseason is under way. */
export function nextUnsetRound(data: PostseasonDataset): PostseasonRound | null {
  if (data.status !== 'in_progress') return null;
  return data.rounds.find((r) => r.series.length === 0) ?? null;
}

/** Items grouped East first, then West, then those with no conference (the Finals). */
export function byConference<T extends { conference: Conference | null }>(items: T[]): { label: Conference | null; items: T[] }[] {
  const groups: { label: Conference | null; items: T[] }[] = [];
  for (const conf of ['East', 'West'] as const) {
    const g = items.filter((x) => x.conference === conf);
    if (g.length) groups.push({ label: conf, items: g });
  }
  const rest = items.filter((x) => x.conference !== 'East' && x.conference !== 'West');
  if (rest.length) groups.push({ label: null, items: rest });
  return groups;
}

/** The team the series prediction favours and its probability (team_a on an exact 50%, as the grading does). */
export function seriesPick(s: PostseasonSeries): { team: string; probability: number } | null {
  if (!s.prediction) return null;
  const p = s.prediction.team_a_win_probability;
  return p >= 0.5 ? { team: s.team_a.team, probability: p } : { team: s.team_b.team, probability: 1 - p };
}

/** The side a play-in forecast favours (home on an exact 50%). */
export function playInPick(g: PlayInGame): { team: string; probability: number } | null {
  if (!g.forecast) return null;
  const p = g.forecast.home_win_probability;
  return p >= 0.5 ? { team: g.home.team, probability: p } : { team: g.away.team, probability: 1 - p };
}

/** "BOS leads 3-2", "Tied 2-2", "BOS won 4-1", "Game 1 not played yet". */
export function seriesScoreline(s: PostseasonSeries): string {
  const hi = Math.max(s.wins_a, s.wins_b);
  const lo = Math.min(s.wins_a, s.wins_b);
  if (s.winner) return `${s.winner} won ${hi}-${lo}`;
  if (s.wins_a === 0 && s.wins_b === 0) return s.state === 'in_progress' ? 'Game 1 under way' : 'Game 1 not played yet';
  if (s.wins_a === s.wins_b) return `Tied ${hi}-${lo}`;
  return `${s.wins_a > s.wins_b ? s.team_a.team : s.team_b.team} leads ${hi}-${lo}`;
}

const LIVE_LOOKBACK_MS = 6 * 3600_000;
const LIVE_LOOKAHEAD_MS = 12 * 3600_000;

function inWindow(state: string, tipoff: string | null, now: number): boolean {
  if (state === 'final' || !tipoff) return false;
  const t = Date.parse(tipoff);
  return !Number.isNaN(t) && t - now <= LIVE_LOOKAHEAD_MS && now - t <= LIVE_LOOKBACK_MS;
}

/**
 * ESPN event ids worth polling (game_id is the ESPN event id): games not final in the file
 * whose tip-off is within 12 hours ahead or 6 hours behind `now`.
 */
export function liveTrackedIds(data: PostseasonDataset, now: number): string[] {
  const out: string[] = [];
  for (const g of data.play_in.games) if (inWindow(g.state, g.tipoff, now)) out.push(g.game_id);
  for (const r of data.rounds) {
    for (const s of r.series) for (const g of s.games) if (inWindow(g.state, g.tipoff, now)) out.push(g.game_id);
  }
  return out;
}

/** The series game that is current: the first one not final, if any. */
export function currentSeriesGame(s: PostseasonSeries) {
  return s.state === 'complete' ? null : (s.games.find((g) => g.state !== 'final') ?? null);
}

export const pct = (p: number) => `${Math.round(p * 100)}%`;

/** "Sat, Apr 18 · 1:00 PM ET" in US Eastern time, the NBA's own schedule clock. */
export function formatTipoff(iso: string | null, gameDate: string): string {
  if (!iso) return `${gameDate} · time to be announced`;
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return gameDate;
  const day = new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', weekday: 'short', month: 'short', day: 'numeric' }).format(d);
  const time = new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', hour: 'numeric', minute: '2-digit' }).format(d);
  return `${day} · ${time} ET`;
}
