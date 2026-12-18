import { describe, expect, it } from 'vitest';
import { render, screen } from '@testing-library/react';
import {
  AttributionSection,
  formatForecastLoggedTimestamp,
} from '@/components/gameDetail/GameDetailSections';
import type { GameExplainabilityPayload } from '@/lib/gameDetailTypes';

describe('formatForecastLoggedTimestamp', () => {
  it('formats ISO UTC timestamps in US Eastern Time (EST and EDT)', () => {
    // Jan 1 14:00Z = 9:00 AM EST
    expect(formatForecastLoggedTimestamp('2027-01-01T14:00:00Z')).toBe('Jan 1, 2027, 9:00 AM ET');
    // Oct 18 02:38Z = Oct 17 10:38 PM EDT
    expect(formatForecastLoggedTimestamp('2026-10-18T02:38:27Z')).toBe('Oct 17, 2026, 10:38 PM ET');
  });

  it('normalizes space-separated POSIX UTC timestamps to US Eastern Time', () => {
    expect(formatForecastLoggedTimestamp('2026-12-29 10:39:44')).toBe('Dec 29, 2026, 5:39 AM ET');
  });

  it('handles explicit timezone offsets', () => {
    expect(formatForecastLoggedTimestamp('2027-01-01T09:00:00-05:00')).toBe(
      'Jan 1, 2027, 9:00 AM ET',
    );
  });

  it('falls back gracefully for unparseable or empty timestamps', () => {
    expect(formatForecastLoggedTimestamp('not-a-timestamp')).toBe('not-a-timestamp');
    expect(formatForecastLoggedTimestamp('')).toBe('—');
    expect(formatForecastLoggedTimestamp(null)).toBe('—');
  });
});

describe('AttributionSection forecast logged label', () => {
  it('displays "Forecast logged <date, time ET>" instead of raw "Recorded:" timestamp', () => {
    const explainability: GameExplainabilityPayload = {
      projection_basis: 'logged_model_margin',
      predicted_home_win_prob: 0.612,
      predicted_margin: 3.4,
      sigma_game: 11.8,
      margin_waterfall: [],
      logged_forecast: {
        log_source: 'LOGGED_PREGAME',
        prediction_timestamp: '2027-01-01T14:00:00Z',
        brier_component: null,
        log_loss_component: null,
      },
      xgboost_shap: null,
      entering_baselines: null,
    };

    render(
      <AttributionSection
        explainability={explainability}
        awayAbbr="BOS"
        homeAbbr="NYK"
        isCompleted={false}
        hasBoxScoreData={false}
        missingBoxMessage="Box score appears after the game."
      />,
    );

    expect(screen.getByText('Forecast logged Jan 1, 2027, 9:00 AM ET')).toBeInTheDocument();
    expect(screen.queryByText(/Recorded:/)).toBeNull();
  });
});
