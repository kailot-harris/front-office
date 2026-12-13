/**
 * "Why the model said this" in the WNBA game panel (front-office#321, WM-2). Uses the published
 * matchups_slates.json and forecast_factors.json, so the tests follow the data as it changes.
 */
import React from 'react';
import fs from 'node:fs';
import path from 'node:path';
import { describe, it, expect, beforeEach, afterEach, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { GamePanel } from '@/components/gameDetail/GamePanel';
import {
  clearForecastFactorsCache,
  findForecastFactors,
  wnbaModelReasons,
  type ForecastFactorsPayload,
} from '@/lib/modelReasons';
import { formatReasonChance } from '@/components/fo-shared/reasonShape';
import type { MatchupsPayload } from '@/lib/matchupTypes';

const DATA = path.resolve(import.meta.dirname, '..', '..', 'public', 'data');
const read = <T,>(f: string): T => JSON.parse(fs.readFileSync(path.join(DATA, f), 'utf8')) as T;

const payload = read<MatchupsPayload>('matchups_slates.json');
const factors = read<ForecastFactorsPayload>('forecast_factors.json');
const forecastGames = payload.matchups.filter((m) => m.has_prediction);

/** Standard normal CDF (Abramowitz-Stegun 7.1.26 via erf), ample for 4 decimals. */
function pnorm(z: number): number {
  const t = 1 / (1 + 0.3275911 * (Math.abs(z) / Math.SQRT2));
  const y =
    1 -
    ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t + 0.254829592) *
      t *
      Math.exp(-(z * z) / 2);
  return z >= 0 ? (1 + y) / 2 : (1 - y) / 2;
}

describe('forecast_factors.json', () => {
  it('has one entry for every game with a forecast, with the published teams and chance', () => {
    expect(factors.games.length).toBe(forecastGames.length);
    for (const m of forecastGames) {
      const e = findForecastFactors(factors, m.game_id);
      expect(e, m.game_id).not.toBeNull();
      expect(e!.home_team).toBe(m.home_team);
      expect(e!.away_team).toBe(m.away_team);
      expect(e!.home_win_probability).toBe(m.home_win_prob);
    }
  });

  it('factors add up to the projected margin and the win probability, largest first', () => {
    let reconciled = 0;
    for (const m of forecastGames) {
      const e = findForecastFactors(factors, m.game_id)!;
      if (e.factors.length === 0) {
        expect(e.no_factors_reason, m.game_id).toBeTruthy();
        continue;
      }
      const sizes = e.factors.map((f) => f.size);
      expect([...sizes].sort((a, b) => b - a)).toEqual(sizes);
      const sum = e.factors.reduce((s, f) => s + (f.favors === 'home' ? f.size : -f.size), 0);
      expect(Math.abs(sum - (m.projected_margin as number)), m.game_id).toBeLessThanOrEqual(0.006);
      expect(Math.abs(pnorm(sum / factors.margin_sigma) - (m.home_win_prob as number)), m.game_id).toBeLessThanOrEqual(0.0006);
      reconciled += 1;
    }
    // Only forecasts made before the game have a breakdown (owner decision 2026-12-12).
    const logged = forecastGames.filter((m) => m.projection_basis === 'logged_model').length;
    expect(reconciled).toBeGreaterThan(0);
    expect(reconciled).toBeLessThanOrEqual(logged);
  });

  it('a rating-differential fill-in has no factors and says it was not made before the game', () => {
    for (const m of forecastGames.filter((g) => g.projection_basis === 'team_rating_differential')) {
      const e = findForecastFactors(factors, m.game_id)!;
      expect(e.factors, m.game_id).toEqual([]);
      expect(e.no_factors_reason).toBe('projection_not_pre_game');
      expect(e.no_factors_note).toBe("This game's projection was not made before the game.");
    }
  });

  it('uses no betting terms', () => {
    const text = JSON.stringify(factors).toLowerCase();
    for (const w of ['spread', 'moneyline', 'wager', 'sportsbook', 'parlay', 'implied_probability', 'betting']) {
      expect(text).not.toContain(w);
    }
  });
});

describe('wnbaModelReasons', () => {
  it('passes the entry through in the block shape and drops a malformed factor', () => {
    const e = factors.games.find((g) => g.factors.length > 1)!;
    const r = wnbaModelReasons({ ...e, factors: [...e.factors, { key: 'x', label: 'X', favors: 'home', size: -1, description: '' }] });
    expect(r!.factors).toEqual(e.factors);
    expect(r!.unit).toBe('points');
    expect(r!.home_win_probability).toBe(e.home_win_probability);
    expect(wnbaModelReasons(null)).toBeNull();
  });
});

describe('GamePanel: Why the model said this', () => {
  beforeEach(() => {
    clearForecastFactorsCache();
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => ({ ok: true, json: async () => factors })),
    );
  });
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it('a logged-model game shows the block with the same chance as the Projection section', async () => {
    const g = forecastGames.find(
      (m) => m.projection_basis === 'logged_model' && findForecastFactors(factors, m.game_id)!.factors.length > 0,
    )!;
    render(<GamePanel game={g} />);
    const why = await screen.findByTestId('game-panel-why');
    const p = g.home_win_prob!;
    const lead = formatReasonChance(Math.max(p, 1 - p));
    const fav = p > 0.5 ? g.home_team_name : g.away_team_name;
    expect(why.textContent).toContain(`The model gave ${fav} a ${lead} chance to win.`);
    expect(within(screen.getByTestId('game-section-projection')).getByText(`${(p * 100).toFixed(1)}%`)).toBeTruthy();
    expect(within(why).getByText('Team strength')).toBeTruthy();
  });

  it('a rating-differential game shows no breakdown and the reason', async () => {
    const g = forecastGames.find((m) => m.projection_basis === 'team_rating_differential')!;
    render(<GamePanel game={g} />);
    const why = await screen.findByTestId('game-panel-why');
    expect(why.textContent).toContain('No breakdown for this game.');
    expect(within(why).getByTestId('game-panel-why-note').textContent).toBe(
      "This game's projection was not made before the game.",
    );
    expect(within(why).queryByText('Season net rating')).toBeNull();
  });

  it('a game whose log kept no model terms says there is no breakdown', async () => {
    const g = forecastGames.find((m) => m.projection_basis === 'logged_model_prob_only')!;
    render(<GamePanel game={g} />);
    const why = await screen.findByTestId('game-panel-why');
    expect(why.textContent).toContain('No breakdown for this game.');
  });
});
