import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { describe, expect, it } from 'vitest';
import { render, screen } from '@testing-library/react';
import {
  GameDayForecastNote,
  GAME_DAY_FORECAST_START,
  easternDate,
  gameDayForecastsShown,
} from '@/components/GameDayForecastNote';

describe('GameDayForecastNote (NBA_analytics#515)', () => {
  it('starts on 2027-01-01, the date R starts game-day logging', () => {
    expect(GAME_DAY_FORECAST_START).toBe('2027-01-01');
  });

  it('uses the US Eastern date, not UTC', () => {
    // 23:30 ET on Dec 31 is already Jan 1 in UTC.
    expect(easternDate(new Date('2027-01-01T04:30:00Z'))).toBe('2026-12-31');
    expect(gameDayForecastsShown(new Date('2027-01-01T04:30:00Z'))).toBe(false);
    expect(gameDayForecastsShown(new Date('2027-01-01T05:00:00Z'))).toBe(true);
  });

  it('is hidden before the start date', () => {
    const { container } = render(<GameDayForecastNote now={new Date('2026-12-29T15:00:00Z')} />);
    expect(container.textContent).toBe('');
  });

  it('shows one plain line from the start date on', () => {
    render(<GameDayForecastNote now={new Date('2027-01-01T14:00:00Z')} />);
    const line = screen.getByTestId('game-day-forecast-note');
    expect(line.textContent).toBe(
      "Since January 1, each game's forecast is logged on the morning of game day, before tip-off.",
    );
    expect(line.textContent).not.toMatch(/\b(odds|bet|betting|wager|spread|line)\b/i);
  });

  it('is still shown later in the season', () => {
    render(<GameDayForecastNote now={new Date('2027-03-15T14:00:00Z')} />);
    expect(screen.getByTestId('game-day-forecast-note')).toBeTruthy();
  });

  it('is placed on the matchups page', () => {
    const page = fs.readFileSync(path.resolve(__dirname, '../../app/matchups/page.tsx'), 'utf8')
      .replace(/\{\/\*[\s\S]*?\*\/\}/g, '')
      .replace(/^\s*\/\/.*$/gm, '');
    expect(page).toMatch(/import \{ GameDayForecastNote \} from '@\/components\/GameDayForecastNote';/);
    expect(page.match(/<GameDayForecastNote\s*\/>/g) ?? []).toHaveLength(1);
  });
});
