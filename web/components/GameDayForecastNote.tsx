import React from 'react';

/**
 * One line on the weekly matchups page (NBA_analytics#515, owner decision Q6):
 * from 2027-01-01 each game's forecast is logged on the morning of its game
 * day, not once a week. Shown only from that date in US Eastern time; the page
 * is rebuilt by every pipeline run, so the line appears with the first build
 * on or after it. If R's NBA_DAILY_FORECAST_ENABLED is turned off again,
 * remove this line too.
 */
export const GAME_DAY_FORECAST_START = '2027-01-01';

export function easternDate(now: Date): string {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/New_York',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(now);
}

export function gameDayForecastsShown(now: Date = new Date()): boolean {
  return easternDate(now) >= GAME_DAY_FORECAST_START;
}

export function GameDayForecastNote({ now = new Date() }: { now?: Date }) {
  if (!gameDayForecastsShown(now)) return null;
  return (
    <p className="text-slate-400 text-xs mt-1 max-w-3xl" data-testid="game-day-forecast-note">
      Since January 1, each game&apos;s forecast is logged on the morning of game day, before tip-off.
    </p>
  );
}
