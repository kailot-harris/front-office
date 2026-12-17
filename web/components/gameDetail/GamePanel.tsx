'use client';

/**
 * MLB game detail for the shared detail panel (front-office#284, spec decisions 6 and 7).
 *
 * One game, opened by ?game=<game_pk> from the Matchups cards and table rows, the
 * World Series game strip on Postseason, and the team pages' schedule links. Everything
 * the inline game views showed lives here: teams and logos, the final score and winner
 * or the game's status, date, venue, round, World Series game number, the week slate,
 * the model's win probabilities with their basis, and the graded result.
 *
 * Every figure comes from the published matchups/week-NN.json rows and world_series.json;
 * a section the data does not support for a game is left out. The panel is 480px wide on
 * desktop, so the content is one column.
 */
import React from 'react';
import { AlertTriangle, CheckCircle2, Loader2, XCircle } from 'lucide-react';
import type { Matchup, ProjectionSource } from '@/lib/matchupTypes';
import type { WorldSeriesData, WorldSeriesGame } from '@/lib/types';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { DetailPanel } from '@/components/fo-shared/DetailPanel';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import { MlbGameFlow } from '@/components/flow/MlbGameFlow';
import { committedPick } from '@/lib/live/cardState';
import { pregameHomeWp } from '@/lib/live/liveWpModel';

/** One game as the panel shows it, from a matchup row and/or a World Series game. */
export interface GameView {
  game_pk: number;
  game_date: string;
  venue_name: string;
  status_detail: string;
  is_completed: boolean;
  home_team: string;
  home_team_name: string;
  home_score: number | null;
  away_team: string;
  away_team_name: string;
  away_score: number | null;
  home_win_prob: number;
  /** Null when the source row has no away probability (World Series payload only). */
  away_win_prob: number | null;
  projection_source: ProjectionSource | null;
  prediction_correct: boolean | null;
  /** MLB game type code (R, F, D, L, W); null when unknown. */
  game_type: string | null;
  series_description: string | null;
  week: number | null;
  /** Winning club's code from the payload (World Series) or the final score. */
  winner: string | null;
  /** World Series context, when the game is one of world_series.json's games. */
  series: { title: string; format: string; game_number: number } | null;
}

function winnerFromScore(home: string, away: string, hs: number | null, as: number | null): string | null {
  if (hs === null || as === null || hs === as) return null;
  return hs > as ? home : away;
}

/** A matchups/week-NN.json row as a GameView. */
export function gameViewFromMatchup(m: Matchup): GameView {
  return {
    game_pk: m.game_pk,
    game_date: m.game_date,
    venue_name: m.venue_name,
    status_detail: m.status_detail,
    is_completed: m.is_completed,
    home_team: m.home_team,
    home_team_name: m.home_team_name,
    home_score: m.home_score,
    away_team: m.away_team,
    away_team_name: m.away_team_name,
    away_score: m.away_score,
    home_win_prob: m.home_win_prob,
    away_win_prob: m.away_win_prob,
    projection_source: m.projection_source,
    prediction_correct: m.prediction_correct,
    game_type: m.game_type,
    series_description: m.series_description,
    week: m.week,
    winner: m.is_completed ? winnerFromScore(m.home_team, m.away_team, m.home_score, m.away_score) : null,
    series: null,
  };
}

/**
 * A world_series.json game as a GameView. When the same game's matchup row is known
 * (same game_pk), its fields fill in what world_series.json does not carry: the away
 * probability, the projection basis, the graded result, the round and the week.
 */
export function gameViewFromWorldSeries(
  g: WorldSeriesGame,
  ws: Pick<WorldSeriesData, 'title' | 'format'>,
  row?: Matchup | null,
): GameView {
  const base = row ? gameViewFromMatchup(row) : null;
  return {
    game_pk: g.game_pk,
    game_date: g.game_date,
    venue_name: g.venue_name,
    status_detail: g.status_detail,
    is_completed: g.is_completed,
    home_team: g.home_team,
    home_team_name: g.home_team_name,
    home_score: g.home_score,
    away_team: g.away_team,
    away_team_name: g.away_team_name,
    away_score: g.away_score,
    home_win_prob: g.home_win_prob,
    away_win_prob: base?.away_win_prob ?? null,
    projection_source: base?.projection_source ?? null,
    prediction_correct: base?.prediction_correct ?? null,
    game_type: base?.game_type ?? null,
    series_description: base?.series_description ?? null,
    week: base?.week ?? null,
    winner: g.winner ?? (g.is_completed ? winnerFromScore(g.home_team, g.away_team, g.home_score, g.away_score) : null),
    series: { title: ws.title, format: ws.format, game_number: g.game_number },
  };
}

/** "Away @ Home": the panel's title and accessible name. */
export function gamePanelTitle(g: Pick<GameView, 'away_team_name' | 'home_team_name'>): string {
  return `${g.away_team_name} @ ${g.home_team_name}`;
}

/** "Sat, Oct 31, 2026" from YYYY-MM-DD, read as a calendar date (no time zone shift). */
export function formatPanelDate(iso: string): string {
  const [y, m, d] = iso.split('-').map(Number);
  if (!y || !m || !d) return iso;
  return new Date(Date.UTC(y, m - 1, d)).toLocaleDateString('en-US', {
    weekday: 'short',
    month: 'short',
    day: 'numeric',
    year: 'numeric',
    timeZone: 'UTC',
  });
}

const pct = (p: number): string => `${(p * 100).toFixed(1)}%`;

const BASIS_COPY: Record<ProjectionSource, { label: string; note: string }> = {
  walk_forward: {
    label: 'Pre-game',
    note: 'From the current Elo model replayed over the season, using only games before this one. It can differ from the number shown on the day.',
  },
  current_elo: {
    label: 'Current Elo',
    note: 'A forward-looking projection from each club’s current Elo rating.',
  },
};

const sectionHead = 'text-[11px] font-mono font-bold uppercase tracking-wider text-slate-400 mb-2';

function TeamRow({
  side,
  code,
  name,
  score,
  isWinner,
  completed,
}: {
  side: 'Away' | 'Home';
  code: string;
  name: string;
  score: number | null;
  isWinner: boolean;
  completed: boolean;
}) {
  return (
    <div className="flex items-center gap-3" data-testid={`game-panel-team-${side.toLowerCase()}`}>
      <TeamLink team={code} className="inline-flex items-center gap-2.5 min-w-0 flex-1">
        <TeamLogo team={code} size="lg" />
        <span className="min-w-0">
          <span className="block text-[11px] font-mono uppercase text-slate-400">{side}</span>
          <span className={`block text-sm font-bold truncate ${completed && !isWinner ? 'text-slate-300' : 'text-white'}`}>
            {name}
          </span>
        </span>
      </TeamLink>
      {isWinner && (
        <span className="text-[11px] font-mono font-bold uppercase px-1.5 py-0.5 rounded bg-emerald-500/10 text-emerald-400 border border-emerald-500/20">
          Winner
        </span>
      )}
      {completed && score !== null && (
        <span
          className={`text-2xl font-black font-mono tabular-nums w-10 text-right ${isWinner ? 'text-emerald-400' : 'text-slate-300'}`}
          data-testid={`game-panel-score-${side.toLowerCase()}`}
        >
          {score}
        </span>
      )}
    </div>
  );
}

export interface GamePanelProps {
  game: GameView;
  /** The week slate's label from matchups_index.json, e.g. "Oct 26 - Nov 1". */
  slateLabel?: string | null;
}

/** The game's content inside the panel (no chrome). */
export const GamePanel: React.FC<GamePanelProps> = ({ game: g, slateLabel }) => {
  const final = g.is_completed && g.home_score !== null && g.away_score !== null;
  const isPostseason = g.game_type !== null && g.game_type !== 'R';
  const basis = g.projection_source ? BASIS_COPY[g.projection_source] : null;
  const homeFavored = g.home_win_prob > 0.5;
  const favoredTeam = homeFavored ? g.home_team : g.away_team;
  const favoredProb = homeFavored ? g.home_win_prob : g.away_win_prob;

  return (
    <div className="space-y-5" data-testid="game-panel" data-game-pk={g.game_pk}>
      {/* Teams, score and status */}
      <section aria-labelledby="game-panel-result" className="bg-surface/60 border border-slate-800 rounded-xl p-3.5 space-y-3">
        <div className="flex items-center justify-between gap-2">
          <h3 id="game-panel-result" className={sectionHead + ' mb-0'}>
            {final ? 'Final score' : 'Matchup'}
          </h3>
          <span
            className="text-[11px] font-mono px-2 py-0.5 rounded bg-slate-800 text-slate-300 border border-slate-700/50"
            data-testid="game-panel-status"
          >
            {g.status_detail}
          </span>
        </div>
        <TeamRow
          side="Away"
          code={g.away_team}
          name={g.away_team_name}
          score={g.away_score}
          isWinner={final && g.winner === g.away_team}
          completed={final}
        />
        <TeamRow
          side="Home"
          code={g.home_team}
          name={g.home_team_name}
          score={g.home_score}
          isWinner={final && g.winner === g.home_team}
          completed={final}
        />
      </section>

      {/* ESPN's live score, or its final before the published data has it (front-office#351). */}
      {!g.is_completed && (
        <LiveResultStrip
          testId="game-panel-live"
          games={[
            {
              game_id: String(g.game_pk),
              game_date: g.game_date,
              home_team: g.home_team,
              away_team: g.away_team,
              predicted_winner: committedPick(g),
              status_detail: g.status_detail,
              pregame_home_wp: pregameHomeWp(g),
              postseason: isPostseason,
            },
          ]}
        />
      )}

      {/* Date, place, round */}
      <section aria-labelledby="game-panel-info">
        <h3 id="game-panel-info" className={sectionHead}>
          Game
        </h3>
        <dl className="grid grid-cols-[auto_1fr] gap-x-4 gap-y-1.5 text-sm" data-testid="game-panel-info">
          <dt className="text-slate-400">Date</dt>
          <dd className="text-white font-mono">{formatPanelDate(g.game_date)}</dd>
          <dt className="text-slate-400">Venue</dt>
          <dd className="text-white">{g.venue_name}</dd>
          {g.series && (
            <>
              <dt className="text-slate-400">Series</dt>
              <dd className="text-white" data-testid="game-panel-series">
                Game {g.series.game_number} of the {g.series.title} ({g.series.format})
              </dd>
            </>
          )}
          {isPostseason && g.series_description && (
            <>
              <dt className="text-slate-400">Round</dt>
              <dd className="text-white">{g.series_description}</dd>
            </>
          )}
          {g.week !== null && (
            <>
              <dt className="text-slate-400">Slate</dt>
              <dd className="text-white font-mono">
                Week {g.week}
                {slateLabel ? ` · ${slateLabel}` : ''}
              </dd>
            </>
          )}
        </dl>
      </section>

      {/* Model win probability */}
      <section aria-labelledby="game-panel-model" data-testid="game-panel-model">
        <h3 id="game-panel-model" className={sectionHead}>
          Model win probability{basis ? ` · ${basis.label}` : ''}
        </h3>
        <div className="space-y-1.5">
          <div className="flex items-center justify-between text-sm font-mono">
            <span className={!homeFavored ? 'text-accent-400 font-bold' : 'text-slate-300'}>
              {g.away_team} {g.away_win_prob !== null ? pct(g.away_win_prob) : ''}
            </span>
            <span className={homeFavored ? 'text-accent-400 font-bold' : 'text-slate-300'}>
              {g.home_team} {pct(g.home_win_prob)}
            </span>
          </div>
          {g.away_win_prob !== null && (
            <div className="h-2 w-full rounded-full bg-slate-800 overflow-hidden flex" aria-hidden="true">
              <div className="h-full bg-slate-600" style={{ width: `${g.away_win_prob * 100}%` }} />
              <div className="h-full bg-accent-500" style={{ width: `${g.home_win_prob * 100}%` }} />
            </div>
          )}
          {favoredProb !== null && (
            <p className="text-xs text-slate-400 font-mono">
              Model favorite: <strong className="text-slate-200">{favoredTeam}</strong> {pct(favoredProb)}
            </p>
          )}
          {basis && <p className="text-xs text-slate-400">{basis.note}</p>}
        </div>
      </section>

      {/* Game flow: the stored win-probability curve and replay (front-office#434) */}
      {final && (
        <section aria-labelledby="game-panel-flow" data-testid="game-panel-flow">
          <h3 id="game-panel-flow" className={sectionHead}>
            Game flow
          </h3>
          <MlbGameFlow gamePk={g.game_pk} />
        </section>
      )}

      {/* Graded result: only games carrying a gradeable pre-game forecast */}
      {g.prediction_correct !== null && (
        <section aria-labelledby="game-panel-graded" data-testid="game-panel-graded">
          <h3 id="game-panel-graded" className={sectionHead}>
            Forecast graded
          </h3>
          {g.prediction_correct ? (
            <p className="text-sm text-emerald-400 flex items-center gap-1.5">
              <CheckCircle2 className="w-4 h-4 flex-shrink-0" aria-hidden="true" />
              <span>
                <strong>Correct</strong>: the model&apos;s pre-game favorite won.
              </span>
            </p>
          ) : (
            <p className="text-sm text-amber-400 flex items-center gap-1.5">
              <XCircle className="w-4 h-4 flex-shrink-0" aria-hidden="true" />
              <span>
                <strong>Upset</strong>: the model&apos;s pre-game favorite lost.
              </span>
            </p>
          )}
        </section>
      )}
    </div>
  );
};

export type GameLookupState = 'ready' | 'loading' | 'missing' | 'error';

export interface GameDetailPanelProps {
  /** The ?game= id; null means closed. */
  gameId: string | null;
  /** The game, once found. */
  game: GameView | null;
  /** Where the lookup stands when game is null. */
  state: GameLookupState;
  slateLabel?: string | null;
  /** Must remove ?game= (useDetailQuery().close). */
  onClose: () => void;
  /** Retry a failed slate load. */
  onRetry?: () => void;
  returnFocusTo?: HTMLElement | null;
}

/** A game in the shared detail panel: DetailPanel chrome around GamePanel content. */
export const GameDetailPanel: React.FC<GameDetailPanelProps> = ({
  gameId,
  game,
  state,
  slateLabel,
  onClose,
  onRetry,
  returnFocusTo,
}) => (
  <DetailPanel
    target={gameId ? { kind: 'game', id: gameId } : null}
    title={game ? gamePanelTitle(game) : 'Game details'}
    subtitle={
      game
        ? `${formatPanelDate(game.game_date)} · ${game.venue_name}`
        : undefined
    }
    onClose={onClose}
    returnFocusTo={returnFocusTo}
  >
    {game ? (
      <GamePanel key={game.game_pk} game={game} slateLabel={slateLabel} />
    ) : state === 'error' ? (
      <div role="alert" className="text-sm text-amber-400 space-y-3">
        <p className="flex items-center gap-2">
          <AlertTriangle className="w-4 h-4" aria-hidden="true" /> Could not load this game&apos;s slate.
        </p>
        {onRetry && (
          <button
            type="button"
            onClick={onRetry}
            className="text-xs font-mono font-semibold px-3 py-1.5 rounded-lg bg-surface border border-slate-800 text-slate-300 hover:text-white"
          >
            Retry
          </button>
        )}
      </div>
    ) : state === 'missing' ? (
      <p className="text-sm text-slate-400" data-testid="game-panel-missing">
        No published game matches id {gameId}.
      </p>
    ) : (
      <div role="status" className="flex items-center gap-2 text-sm text-slate-400 font-mono">
        <Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" /> Loading game…
      </div>
    )}
  </DetailPanel>
);

export default GameDetailPanel;
