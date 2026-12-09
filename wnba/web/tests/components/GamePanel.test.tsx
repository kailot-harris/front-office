/**
 * WNBA game detail panel (front-office#284, E2-3). Every case uses the published
 * payloads, so the tests follow the data as it changes.
 */
import React from 'react';
import fs from 'node:fs';
import path from 'node:path';
import { describe, it, expect, beforeEach } from 'vitest';
import { render, screen, fireEvent, within, act } from '@testing-library/react';
import { GamePanel, GameDetailPanel, gamePanelTitle } from '@/components/gameDetail/GamePanel';
import {
  buildGameIdIndex,
  findGameContext,
  gameKey,
  gamePanelHref,
} from '@/components/gameDetail/gameContext';
import { MatchupsClient } from '@/components/MatchupsClient';
import type { Matchup, MatchupsPayload } from '@/lib/matchupTypes';
import type { FinalsGamePredictionSet, PlayoffBracketSeason } from '@/lib/playoffTypes';

const DATA = path.resolve(import.meta.dirname, '..', '..', 'public', 'data');
const read = <T,>(f: string): T => JSON.parse(fs.readFileSync(path.join(DATA, f), 'utf8')) as T;

const payload = read<MatchupsPayload>('matchups_slates.json');
const bracket = read<PlayoffBracketSeason>('playoff_bracket_2026.json');
const finals = read<FinalsGamePredictionSet>('finals_game_predictions_2026.json');

const graded = payload.matchups.find((m) => m.is_graded && m.season_type === 'regular');
const unlogged = payload.matchups.find((m) => m.is_completed && !m.has_logged_prediction);
const scheduled = payload.matchups.find((m) => !m.is_completed);
const finalsGame = finals.matchup
  ? payload.matchups.find(
      (m) =>
        m.season_type === 'postseason' &&
        gameKey('', m.home_team, m.away_team) ===
          gameKey('', finals.matchup!.teamHighAbbr, finals.matchup!.teamLowAbbr) &&
        finals.games.some((g) => g.gameDate === m.game_date),
    )
  : undefined;

const noop = () => {};

describe('gameContext', () => {
  it('keys a game the same way whichever team is listed first', () => {
    expect(gameKey('2026-10-17', 'ATL', 'GS')).toBe(gameKey('2026-10-17', 'gs', 'atl'));
    expect(gamePanelHref('401918305')).toBe('/matchups?game=401918305');
  });

  it('indexes every matchup by date and team pair', () => {
    const idx = buildGameIdIndex(payload.matchups);
    for (const m of payload.matchups.slice(0, 20)) {
      expect(idx[gameKey(m.game_date, m.away_team, m.home_team)]).toBe(m.game_id);
    }
  });

  it('finds no postseason context for a regular-season game', () => {
    const g = payload.matchups.find((m) => m.season_type === 'regular')!;
    expect(findGameContext(g, bracket, finals)).toEqual({ series: null, finals: null });
  });

  it('every postseason game in the bracket resolves to its series', () => {
    for (const m of payload.matchups.filter((x) => x.season_type === 'postseason')) {
      const ctx = findGameContext(m, bracket, finals);
      const inBracket = bracket.series.some((s) =>
        s.games.some((g) => gameKey(g.gameDate, g.teamA, g.teamB) === gameKey(m.game_date, m.home_team, m.away_team)),
      );
      expect(ctx.series !== null).toBe(inBracket);
    }
  });
});

describe('GamePanel', () => {
  it('header links both teams (logo and name) to their team pages', () => {
    const g = graded ?? payload.matchups[0];
    render(<GamePanel game={g} />);
    const header = screen.getByTestId('game-panel-header');
    const links = header.querySelectorAll('a[data-team-link]');
    expect(links).toHaveLength(4);
    for (const a of Array.from(links)) expect(a.getAttribute('href')).toMatch(/\/teams\/[A-Z]{2,3}\/?$/);
    expect(within(header).getByRole('link', { name: g.home_team_name })).toBeInTheDocument();
    expect(document.querySelectorAll('button a, button [data-team-link]')).toHaveLength(0);
  });

  it('a graded game shows its result, grade and projection from the payload', () => {
    expect(graded).toBeDefined();
    const g = graded!;
    render(<GamePanel game={g} />);
    const result = screen.getByTestId('game-section-result');
    expect(result).toHaveTextContent(`${g.away_team} ${g.away_score} – ${g.home_score} ${g.home_team}`);
    expect(result).toHaveTextContent(g.prediction_correct ? 'Correct' : 'Upset');
    const proj = screen.getByTestId('game-section-projection');
    expect(proj).toHaveTextContent(`${(g.home_win_prob! * 100).toFixed(1)}%`);
    expect(proj).toHaveTextContent(`by ${Math.abs(g.projected_margin!).toFixed(1)}`);
    expect(screen.queryByTestId('game-section-series')).toBeNull();
    expect(screen.queryByTestId('game-section-finals')).toBeNull();
  });

  it('a played game with no logged prediction is never shown as a miss', () => {
    expect(unlogged).toBeDefined();
    render(<GamePanel game={unlogged!} />);
    const result = screen.getByTestId('game-section-result');
    expect(result).toHaveTextContent('No prediction logged');
    expect(result).not.toHaveTextContent('Upset');
  });

  it('a scheduled game has no result section and no scores', () => {
    expect(scheduled).toBeDefined();
    render(<GamePanel game={scheduled!} />);
    expect(screen.queryByTestId('game-section-result')).toBeNull();
    if (scheduled!.has_prediction) expect(screen.getByTestId('game-section-projection')).toBeInTheDocument();
  });

  it('leaves the projection section out when the game has none', () => {
    const g: Matchup = {
      ...(scheduled ?? payload.matchups[0]),
      has_prediction: false,
      projection_basis: null,
      projected_margin: null,
      home_win_prob: null,
      predicted_winner: null,
    };
    render(<GamePanel game={g} />);
    expect(screen.queryByTestId('game-section-projection')).toBeNull();
  });

  it('a Finals game shows its series and per-game factors from the postseason payloads', () => {
    expect(finalsGame).toBeDefined();
    const g = finalsGame!;
    const ctx = findGameContext(g, bracket, finals);
    expect(ctx.series?.series.round).toBe('Finals');
    expect(ctx.finals).not.toBeNull();
    render(<GamePanel game={g} context={ctx} />);
    const series = screen.getByTestId('game-section-series');
    expect(series).toHaveTextContent('Finals');
    expect(series).toHaveTextContent(`Game${ctx.series!.gameNumber} of`);
    const f = screen.getByTestId('game-section-finals');
    const row = ctx.finals!.game;
    expect(f).toHaveTextContent(row.hostName);
    expect(f).toHaveTextContent(`${(row.pHighSeedWinHca * 100).toFixed(1)}%`);
    if (row.travelMilesHigh !== null) expect(f).toHaveTextContent(row.travelMilesHigh.toLocaleString('en-US'));
  });

  it('GameDetailPanel renders nothing when closed and titles the dialog Away @ Home', () => {
    const { rerender } = render(<GameDetailPanel game={null} onClose={noop} />);
    expect(screen.queryByTestId('detail-panel')).toBeNull();
    const g = payload.matchups[0];
    rerender(<GameDetailPanel game={g} onClose={noop} />);
    expect(screen.getByRole('dialog', { name: gamePanelTitle(g) })).toBeInTheDocument();
    expect(screen.getByTestId('detail-panel')).toHaveAttribute('data-detail-id', g.game_id);
  });
});

describe('MatchupsClient opens the panel', () => {
  beforeEach(() => {
    window.history.replaceState(null, '', '/matchups');
  });

  it('a card opens the game in place via ?game=, and close removes it', async () => {
    render(<MatchupsClient data={payload} bracket={bracket} finals={finals} />);
    const card = screen.getAllByTestId('matchup-card')[0];
    const id = card.getAttribute('data-game-id')!;
    fireEvent.click(within(card).getByRole('button'));
    const panel = await screen.findByTestId('detail-panel');
    expect(panel).toHaveAttribute('data-detail-id', id);
    expect(new URLSearchParams(window.location.search).get('game')).toBe(id);
    // Close goes back in history; jsdom fires popstate asynchronously.
    await act(async () => {
      fireEvent.click(screen.getByTestId('detail-panel-close'));
      await new Promise((r) => setTimeout(r, 50));
    });
    expect(screen.queryByTestId('detail-panel')).toBeNull();
    expect(new URLSearchParams(window.location.search).get('game')).toBeNull();
  });

  it('a table row opens the game in place', async () => {
    render(<MatchupsClient data={payload} />);
    fireEvent.click(screen.getByRole('button', { name: 'Table' }));
    const row = screen.getAllByTestId('matchup-row')[0];
    fireEvent.click(row);
    const panel = await screen.findByTestId('detail-panel');
    expect(panel).toHaveAttribute('data-detail-id', row.getAttribute('data-game-id'));
  });

  it('a deep link opens the panel on load, on the game week', async () => {
    const g = scheduled ?? payload.matchups[0];
    window.history.replaceState(null, '', `/matchups?game=${g.game_id}`);
    render(<MatchupsClient data={payload} />);
    const panel = await screen.findByTestId('detail-panel');
    expect(panel).toHaveAttribute('data-detail-id', g.game_id);
    expect(screen.getByRole('heading', { level: 2, name: new RegExp(`^Week ${g.week}`) })).toBeInTheDocument();
  });
});
