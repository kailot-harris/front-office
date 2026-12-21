/**
 * Look-ahead schedule difficulty view on the Momentum Board (front-office#328, MB-4).
 * Read from the published momentum_board.json: every team shows its counted games
 * (home and road), the four terms and expected margin, expected wins as a separate
 * figure, a scatter with quadrant labels and a window selector, followed teams
 * highlighted by the shared My Teams style, and the board's view switch opens it.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { afterEach, describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MomentumClient } from '@/components/MomentumClient';
import {
  SD_QUADRANTS,
  ScheduleDifficultyView,
  scheduleEffect,
  sortScheduleRows,
  windowButtonLabel,
} from '@/components/ScheduleDifficulty';
import type { MomentumPayload, ScheduleDifficultyBlock, ScheduleDifficultyRow } from '@/lib/momentumTypes';

const DATA: MomentumPayload = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'momentum_board.json'), 'utf8'),
);
const SD = DATA.schedule_difficulty as ScheduleDifficultyBlock;
const METHODS = DATA.methods.schedule_difficulty;

afterEach(() => window.localStorage.clear());

const row = (over: Partial<ScheduleDifficultyRow>): ScheduleDifficultyRow => ({
  team: 'BOS',
  team_name: 'Celtics',
  window_label: 'Rest of season',
  scheduled_games_counted: 10,
  home_games: 5,
  road_games: 5,
  neutral_site_games: 0,
  provisional_games_excluded: 0,
  not_standings_games_excluded: 0,
  travel_context_missing_games: 0,
  opponent_quality_pts: -1,
  home_court_pts: 0,
  travel_rest_pts: 0.1,
  own_rating_pts: 5,
  schedule_drag_pts: 0.1,
  expected_margin_pts: 4.1,
  model_margin_pts: 4.1,
  expected_wins: 6.2,
  ...over,
});

/** A team with no game left in the window, as published on the last day of a slate (#607). */
const idle = (team: string, team_name: string) =>
  row({
    team,
    team_name,
    scheduled_games_counted: 0,
    home_games: 0,
    road_games: 0,
    opponent_quality_pts: null,
    home_court_pts: null,
    travel_rest_pts: null,
    own_rating_pts: null,
    schedule_drag_pts: null,
    expected_margin_pts: null,
    model_margin_pts: null,
    expected_wins: null,
    null_reason: 'no scheduled games counted in this window',
  });

/** A one-window block built here, so these cases do not depend on the published file. */
const fixedBlock = (rows: ScheduleDifficultyRow[]): ScheduleDifficultyBlock => {
  const teams_with_games = rows.filter((r) => r.scheduled_games_counted > 0).length;
  const window_ = {
    window: 'next_slate' as const,
    label: 'This week',
    rule: 'Tuesday to Monday',
    team_count: rows.length,
    teams_with_games,
    league_mean: teams_with_games
      ? { opponent_quality_pts: 0, schedule_drag_pts: 0 }
      : { opponent_quality_pts: null, schedule_drag_pts: null },
    provisional_games_excluded: 0,
    not_standings_games_excluded: 0,
    rows,
  };
  return {
    schema: 'fo.schedule_difficulty.v1',
    sport: 'nba',
    units: 'points per game',
    as_of: null,
    windows: ['next_slate'],
    default_window: 'next_slate',
    terms: [],
    counts: { counted_games: 0, completed_games: 0, provisional_games_excluded: 0, not_standings_games_excluded: 0 },
    by_window: { next_slate: window_ } as ScheduleDifficultyBlock['by_window'],
  };
};

describe('sortScheduleRows', () => {
  it('puts the hardest schedule (lowest opponent quality + drag) first and teams with no games last', () => {
    const rows = [
      row({ team: 'AAA', opponent_quality_pts: 1, schedule_drag_pts: 0 }),
      row({ team: 'BBB', opponent_quality_pts: -2, schedule_drag_pts: -0.5 }),
      row({ team: 'CCC', opponent_quality_pts: null, schedule_drag_pts: null, expected_margin_pts: null }),
    ];
    expect(sortScheduleRows(rows).map((r) => r.team)).toEqual(['BBB', 'AAA', 'CCC']);
    expect(scheduleEffect(rows[1])).toBeCloseTo(-2.5);
  });
});

describe('ScheduleDifficultyView', () => {
  it('shows every team with counted games (home / road), the four terms, expected margin and expected wins', () => {
    render(<ScheduleDifficultyView block={SD} methods={METHODS} />);
    const rows = SD.by_window[SD.default_window].rows;
    for (const r of rows) {
      const tr = document.querySelector<HTMLElement>(`tr[data-team="${r.team}"]`)!;
      expect(tr).not.toBeNull();
      expect(within(tr).getByTestId('sd-games').textContent).toContain(
        `${r.scheduled_games_counted} (${r.home_games} home / ${r.road_games} road)`,
      );
      if (r.expected_margin_pts !== null) {
        for (const id of ['sd-opp', 'sd-home', 'sd-travel', 'sd-own', 'sd-margin', 'sd-wins']) {
          expect(within(tr).getByTestId(id).textContent).not.toBe('');
        }
      }
    }
  });

  it('draws the scatter with four quadrant labels and one labelled point per team with games', () => {
    render(<ScheduleDifficultyView block={SD} methods={METHODS} />);
    const sc = screen.getByTestId('sd-scatter');
    const labels = within(sc).getByTestId('sd-quadrant-labels').textContent ?? '';
    for (const q of Object.values(SD_QUADRANTS)) expect(labels).toContain(q);
    const w = SD.by_window[SD.default_window];
    // queryAll: a published window in which no team has a game left has no points.
    expect(within(sc).queryAllByTestId('sd-point')).toHaveLength(w.teams_with_games);
    expect(within(sc).getByRole('img').getAttribute('aria-label')).toMatch(/opponent quality/);
  });

  it('switches windows with the selector and states the excluded games', async () => {
    render(<ScheduleDifficultyView block={SD} methods={METHODS} />);
    const sw = screen.getByTestId('sd-window-switch');
    const buttons = within(sw).getAllByRole('button');
    expect(buttons).toHaveLength(3);
    await userEvent.click(within(sw).getByRole('button', { name: 'Rest of season' }));
    expect(within(sw).getByRole('button', { name: 'Rest of season' })).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByTestId('sd-window-label').textContent).toBe(SD.by_window.rest_of_season.label);
    expect(screen.getByTestId('sd-excluded').textContent).toMatch(/provisional game\(s\)/);
    await userEvent.click(within(sw).getByRole('button', { name: windowButtonLabel(SD, 'month') }));
    expect(screen.getByTestId('sd-window-label').textContent).toBe(SD.by_window.month.label);
  });

  it('labels the month fallback and shows a null reason for a team with no counted games', () => {
    const block: ScheduleDifficultyBlock = JSON.parse(JSON.stringify(SD));
    block.default_window = 'month';
    block.by_window.month.rows[0] = row({
      team: block.by_window.month.rows[0].team,
      team_name: block.by_window.month.rows[0].team_name,
      month: '2027-01',
      month_fallback: true,
      window_label: 'January 2027 (fewer than 4 games left in December)',
    });
    block.by_window.month.rows[1] = row({
      team: block.by_window.month.rows[1].team,
      team_name: block.by_window.month.rows[1].team_name,
      scheduled_games_counted: 0,
      home_games: 0,
      road_games: 0,
      opponent_quality_pts: null,
      home_court_pts: null,
      travel_rest_pts: null,
      own_rating_pts: null,
      schedule_drag_pts: null,
      expected_margin_pts: null,
      model_margin_pts: null,
      expected_wins: null,
      null_reason: 'no scheduled games counted in this window',
    });
    render(<ScheduleDifficultyView block={block} methods={METHODS} />);
    const fb = document.querySelector<HTMLElement>(`tr[data-team="${block.by_window.month.rows[0].team}"]`)!;
    expect(within(fb).getByTestId('sd-month-fallback').textContent).toMatch(/fewer than 4 games left/);
    const empty = document.querySelector<HTMLElement>(`tr[data-team="${block.by_window.month.rows[1].team}"]`)!;
    expect(within(empty).getByTestId('sd-null').textContent).toBe('no scheduled games counted in this window');
    expect(within(empty).getByTestId('sd-games').textContent).toContain('0 (0 home / 0 road)');
    expect(screen.getByTestId('sd-no-games').textContent).toContain(block.by_window.month.rows[1].team_name);
  });

  it('highlights followed teams in the table and the scatter (My Teams, #312)', () => {
    // Late in a window some teams have no game left and so no point (#607): follow one that has games.
    const rows = SD.by_window[SD.default_window].rows;
    const played = rows.find((r) => r.scheduled_games_counted > 0);
    const team = (played ?? rows[0]).team;
    window.localStorage.setItem('fo-teams', JSON.stringify({ v: 1, teams: [{ sport: 'nba', team }] }));
    render(<ScheduleDifficultyView block={SD} methods={METHODS} />);
    const tr = document.querySelector<HTMLElement>(`tr[data-team="${team}"]`)!;
    expect(tr.getAttribute('data-followed')).toBe('true');
    expect(within(tr).getByTestId('followed-mark')).toBeInTheDocument();
    if (!played) {
      expect(screen.queryAllByTestId('sd-point')).toHaveLength(0);
      const noGames = screen.getByTestId('sd-no-games').textContent;
      for (const r of rows) expect(noGames).toContain(r.team_name);
      return;
    }
    const pt = document.querySelector<SVGGElement>(`[data-testid="sd-point"][data-team="${team}"]`)!;
    expect(pt).not.toBeNull();
    expect(pt.getAttribute('data-followed')).toBe('true');
    expect(pt.querySelector('circle')!.getAttribute('stroke')).toBe('var(--fo-text)');
  });

  it('highlights a followed team with no games in the window in the table only (#607)', () => {
    window.localStorage.setItem('fo-teams', JSON.stringify({ v: 1, teams: [{ sport: 'nba', team: 'BOS' }] }));
    render(<ScheduleDifficultyView block={fixedBlock([idle('BOS', 'Celtics'), row({ team: 'NYK', team_name: 'Knicks' })])} />);
    const tr = document.querySelector<HTMLElement>('tr[data-team="BOS"]')!;
    expect(tr.getAttribute('data-followed')).toBe('true');
    expect(within(tr).getByTestId('followed-mark')).toBeInTheDocument();
    expect(within(tr).getByTestId('sd-null').textContent).toBe('no scheduled games counted in this window');
    const points = screen.getAllByTestId('sd-point');
    expect(points.map((p) => p.getAttribute('data-team'))).toEqual(['NYK']);
    expect(points[0].getAttribute('data-followed')).toBeNull();
    expect(screen.getByTestId('sd-no-games').textContent).toContain('Celtics');
  });

  it('draws an empty scatter and names every team when none has a game in the window (#607)', () => {
    render(<ScheduleDifficultyView block={fixedBlock([idle('BOS', 'Celtics'), idle('NYK', 'Knicks')])} />);
    expect(screen.queryAllByTestId('sd-point')).toHaveLength(0);
    expect(screen.getByTestId('sd-no-games').textContent).toContain('Celtics, Knicks');
    expect(screen.getByTestId('sd-scatter').innerHTML).not.toMatch(/NaN|Infinity/);
  });

  it('says expected wins are a separate figure', () => {
    render(<ScheduleDifficultyView block={SD} methods={METHODS} />);
    expect(screen.getByTestId('schedule-difficulty-notes').textContent).toMatch(/separate figure/);
  });
});

describe('MomentumClient view switch', () => {
  it('opens the schedule difficulty view and goes back to the board', async () => {
    render(<MomentumClient data={DATA} />);
    await userEvent.click(screen.getByRole('button', { name: 'Schedule difficulty ahead' }));
    expect(screen.getByTestId('schedule-difficulty-view')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'Momentum board' }));
    expect(screen.queryByTestId('schedule-difficulty-view')).toBeNull();
  });
});
