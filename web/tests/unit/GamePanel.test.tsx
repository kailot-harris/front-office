/**
 * MLB game panel (front-office#284): content built from published matchup and World Series
 * rows, team links in the header, sections left out when the data does not support them,
 * and the panel chrome's open/closed/loading/missing states.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  GameDetailPanel,
  GamePanel,
  gamePanelTitle,
  gameViewFromMatchup,
  gameViewFromWorldSeries,
} from '@/components/gameDetail/GamePanel';
import { MatchupCard } from '@/components/MatchupCard';
import type { Matchup } from '@/lib/matchupTypes';
import type { WorldSeriesData } from '@/lib/types';

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const dataDir = path.join(__dirname, '..', '..', 'public', 'data');
const ws = JSON.parse(readFileSync(path.join(dataDir, 'world_series.json'), 'utf8')) as WorldSeriesData;
const index = JSON.parse(readFileSync(path.join(dataDir, 'matchups_index.json'), 'utf8')) as {
  available_weeks: { week: number }[];
};
const allRows: Matchup[] = index.available_weeks.flatMap(
  (w) =>
    JSON.parse(
      readFileSync(path.join(dataDir, 'matchups', `week-${String(w.week).padStart(2, '0')}.json`), 'utf8'),
    ) as Matchup[],
);

const graded = allRows.find((m) => m.is_completed && m.prediction_correct !== null)!;
const upcoming = allRows.find((m) => !m.is_completed);
const ungradedFinal = allRows.find((m) => m.is_completed && m.prediction_correct === null);

let host: HTMLDivElement;
let root: Root;
const renderEl = (el: JSX.Element) => {
  act(() => {
    root.render(el);
  });
};

beforeEach(() => {
  host = document.createElement('div');
  document.body.appendChild(host);
  root = createRoot(host);
});

afterEach(() => {
  act(() => root.unmount());
  host.remove();
  document.body.innerHTML = '';
});

describe('gameView adapters', () => {
  it('copies a matchup row and derives the winner from the final score', () => {
    const v = gameViewFromMatchup(graded);
    expect(v.game_pk).toBe(graded.game_pk);
    expect(v.home_win_prob).toBe(graded.home_win_prob);
    expect(v.away_win_prob).toBe(graded.away_win_prob);
    const expected =
      graded.home_score! > graded.away_score! ? graded.home_team : graded.away_score! > graded.home_score! ? graded.away_team : null;
    expect(v.winner).toBe(expected);
    expect(v.series).toBeNull();
  });

  it('merges a World Series game with its matchup row', () => {
    const g = ws.games[0];
    const row = allRows.find((m) => m.game_pk === g.game_pk) ?? null;
    const v = gameViewFromWorldSeries(g, ws, row);
    expect(v.series).toEqual({ title: ws.title, format: ws.format, game_number: g.game_number });
    expect(v.winner).toBe(g.winner);
    expect(v.home_win_prob).toBe(g.home_win_prob);
    expect(v.away_win_prob).toBe(row ? row.away_win_prob : null);
  });

  it('works from world_series.json alone, without inventing the missing fields', () => {
    const v = gameViewFromWorldSeries(ws.games[0], ws, null);
    expect(v.away_win_prob).toBeNull();
    expect(v.projection_source).toBeNull();
    expect(v.prediction_correct).toBeNull();
    expect(v.week).toBeNull();
  });
});

describe('GamePanel', () => {
  it('shows teams as team-page links, the score, the facts and the graded forecast', () => {
    renderEl(<GamePanel game={gameViewFromMatchup(graded)} slateLabel="Test slate" />);
    const away = host.querySelector(`[data-testid="game-panel-team-away"] a[data-team-link]`);
    const home = host.querySelector(`[data-testid="game-panel-team-home"] a[data-team-link]`);
    expect(away?.getAttribute('href')).toMatch(new RegExp(`/teams/${graded.away_team}/?$`));
    expect(home?.getAttribute('href')).toMatch(new RegExp(`/teams/${graded.home_team}/?$`));
    expect(away?.querySelector('img')).not.toBeNull();
    expect(away?.textContent).toContain(graded.away_team_name);
    expect(host.querySelector('button a, a button')).toBeNull();

    expect(host.querySelector('[data-testid="game-panel-score-away"]')?.textContent).toBe(String(graded.away_score));
    expect(host.querySelector('[data-testid="game-panel-score-home"]')?.textContent).toBe(String(graded.home_score));
    const info = host.querySelector('[data-testid="game-panel-info"]')!.textContent!;
    expect(info).toContain(graded.venue_name);
    expect(info).toContain(`Week ${graded.week} · Test slate`);
    const model = host.querySelector('[data-testid="game-panel-model"]')!.textContent!;
    expect(model).toContain(`${(graded.home_win_prob * 100).toFixed(1)}%`);
    expect(model).toContain(`${(graded.away_win_prob * 100).toFixed(1)}%`);
    expect(host.querySelector('[data-testid="game-panel-graded"]')?.textContent).toContain(
      graded.prediction_correct ? 'Correct' : 'Upset',
    );
    expect(host.querySelector('[data-testid="game-panel-series"]')).toBeNull();
  });

  it('leaves out the score and graded sections for a game not yet played', () => {
    if (!upcoming) return;
    renderEl(<GamePanel game={gameViewFromMatchup(upcoming)} />);
    expect(host.querySelector('[data-testid="game-panel-score-home"]')).toBeNull();
    expect(host.querySelector('[data-testid="game-panel-graded"]')).toBeNull();
    expect(host.querySelector('[data-testid="game-panel-status"]')?.textContent).toBe(upcoming.status_detail);
  });

  it('leaves out the graded section for a finished game with no gradeable forecast', () => {
    if (!ungradedFinal) return;
    renderEl(<GamePanel game={gameViewFromMatchup(ungradedFinal)} />);
    expect(host.querySelector('[data-testid="game-panel-graded"]')).toBeNull();
  });

  it('shows the World Series game number and round', () => {
    const g = ws.games[0];
    const row = allRows.find((m) => m.game_pk === g.game_pk) ?? null;
    renderEl(<GamePanel game={gameViewFromWorldSeries(g, ws, row)} />);
    expect(host.querySelector('[data-testid="game-panel-series"]')?.textContent).toBe(
      `Game ${g.game_number} of the ${ws.title} (${ws.format})`,
    );
    if (row && row.game_type !== 'R') {
      expect(host.querySelector('[data-testid="game-panel-info"]')!.textContent).toContain(row.series_description);
    }
  });
});

describe('GameDetailPanel', () => {
  it('renders nothing when closed', () => {
    renderEl(<GameDetailPanel gameId={null} game={null} state="missing" onClose={() => {}} />);
    expect(document.querySelector('[data-testid="detail-panel"]')).toBeNull();
  });

  it('opens with the away @ home title and closes through onClose', () => {
    const onClose = vi.fn();
    const v = gameViewFromMatchup(graded);
    renderEl(<GameDetailPanel gameId={String(graded.game_pk)} game={v} state="ready" onClose={onClose} />);
    const panel = document.querySelector('[data-testid="detail-panel"]')!;
    expect(panel.getAttribute('data-detail-id')).toBe(String(graded.game_pk));
    expect(panel.querySelector('h2')?.textContent).toBe(gamePanelTitle(v));
    act(() => {
      (document.querySelector('[data-testid="detail-panel-close"]') as HTMLButtonElement).click();
    });
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it('shows a loading status, then a not-found message for an unknown id', () => {
    renderEl(<GameDetailPanel gameId="123" game={null} state="loading" onClose={() => {}} />);
    expect(document.querySelector('[data-testid="detail-panel"] [role="status"]')).not.toBeNull();
    renderEl(<GameDetailPanel gameId="123" game={null} state="missing" onClose={() => {}} />);
    expect(document.querySelector('[data-testid="game-panel-missing"]')?.textContent).toContain('123');
  });
});

describe('MatchupCard opener', () => {
  it('opens through a stretched button, with team links outside it', () => {
    const onSelect = vi.fn();
    renderEl(<MatchupCard matchup={graded} onSelect={onSelect} />);
    const btn = host.querySelector<HTMLButtonElement>('[data-testid="matchup-card-open"]')!;
    expect(btn.querySelector('a')).toBeNull();
    act(() => btn.click());
    expect(onSelect).toHaveBeenCalledWith(graded, btn);
    // A team link click does not also open the game.
    act(() => (host.querySelector('a[data-team-link]') as HTMLAnchorElement).dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true })));
    expect(onSelect).toHaveBeenCalledTimes(1);
  });

  it('renders no opener without onSelect', () => {
    renderEl(<MatchupCard matchup={graded} />);
    expect(host.querySelector('[data-testid="matchup-card-open"]')).toBeNull();
  });
});
