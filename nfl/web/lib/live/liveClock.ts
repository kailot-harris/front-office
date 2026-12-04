/**
 * Game-time helpers for live NFL play-by-play: seconds since kickoff.
 * Four 15-minute quarters; regular-season overtime is one 10-minute period
 * (a game can end tied). Postseason overtime is 15-minute periods, so the
 * period length comes from `otPeriodSec`, which callers can change for January.
 */
export const REGULATION_PERIODS = 4;
export const REGULATION_PERIOD_SEC = 900;
export const OT_PERIOD_SEC = 600;
export const REGULATION_GAME_SEC = REGULATION_PERIODS * REGULATION_PERIOD_SEC;

export const periodLengthSec = (period: number) => (period <= REGULATION_PERIODS ? REGULATION_PERIOD_SEC : OT_PERIOD_SEC);

/** Game seconds at the start of a period. */
export function periodStartGameSec(period: number): number {
  if (period <= REGULATION_PERIODS) return (Math.max(1, period) - 1) * REGULATION_PERIOD_SEC;
  return REGULATION_GAME_SEC + (period - REGULATION_PERIODS - 1) * OT_PERIOD_SEC;
}

export const periodEndGameSec = (period: number) => periodStartGameSec(period) + periodLengthSec(period);

/** Game seconds played when the period clock shows `clockSec` left. */
export function gameSecondsAt(period: number, clockSec: number): number {
  return periodStartGameSec(period) + Math.max(0, periodLengthSec(period) - clockSec);
}

export function formatClock(clockSec: number): string {
  const s = Math.max(0, Math.floor(clockSec));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}

export const periodLabel = (period: number) =>
  period <= REGULATION_PERIODS ? `Q${period}` : period === REGULATION_PERIODS + 1 ? 'OT' : `${period - REGULATION_PERIODS}OT`;
