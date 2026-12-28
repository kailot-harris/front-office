'use client';

/**
 * A WNBA game in the shared detail panel (front-office#284, E2-3; spec decisions 6
 * and 7). WNBA had no game detail before this; the panel shows only what the
 * published payloads hold for a game:
 *
 *   - Header and Result: matchups_slates.json (teams, score, date, week, status,
 *     actual winner and margin, the grade of a logged prediction).
 *   - Projection: matchups_slates.json (predicted winner, projected margin, home
 *     win probability, and which model produced them).
 *   - Why the model said this (front-office#321): the shared block, under the
 *     header as in NBA and NFL, from forecast_factors.json, the terms each
 *     forecast adds up from (web/lib/modelReasons.ts).
 *   - Playoff series: playoff_bracket_2026.json, for postseason games only (round,
 *     game number, series score, the series prediction and its provenance).
 *   - Finals game factors: finals_game_predictions_2026.json, for Finals games only
 *     (host, rest, back-to-backs, travel, fatigue drag, the per-game win
 *     probabilities with and without rest, and the pre-series chance the game would be played).
 *
 * A section with no data is left out rather than shown empty. There is no box
 * score, play-by-play or player stats for WNBA games in the published data, so the
 * panel has none.
 *
 * DetailPanel owns the chrome (dialog, close button, Esc, focus trap, return focus,
 * the ?game= history entry and Back). The panel is 480px wide on desktop, so the
 * body is one column; the factors table scrolls sideways in its own box if needed.
 */
import React from 'react';
import { DetailPanel } from '@/components/fo-shared/DetailPanel';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import type { Matchup, ProjectionBasis } from '@/lib/matchupTypes';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import { committedPick } from '@/lib/live/cardState';
import type { GameContext, SeriesContext, FinalsContext } from './gameContext';
import { ModelReasonsBlock } from '@/components/fo-shared/ModelReasons';
import { useWnbaModelReasons } from '@/lib/modelReasons';

/** How each projection basis is named; the same wording MatchupCard uses. */
export const BASIS_TEXT: Record<ProjectionBasis, { label: string; hint: string }> = {
  logged_model: {
    label: 'Model',
    hint: 'Per-game model prediction, logged before tip-off. This is the basis the accuracy log grades.',
  },
  logged_model_prob_only: {
    label: 'Model (margin derived)',
    hint: 'Same logged per-game model, but it recorded only a win probability; the margin shown is that probability inverted through margin = qnorm(p) x sigma.',
  },
  team_rating_differential: {
    label: 'Rating differential',
    hint: 'Not the per-game model: a season-long net-rating difference plus a flat home-court constant, used to fill games the model never predicted. Never graded.',
  },
};

const pct = (p: number): string => `${(p * 100).toFixed(1)}%`;

/** "Away @ Home": the panel's title and accessible name. */
export function gamePanelTitle(game: Pick<Matchup, 'away_team_name' | 'home_team_name'>): string {
  return `${game.away_team_name} @ ${game.home_team_name}`;
}

function teamName(game: Matchup, abbr: string | null | undefined): string {
  if (!abbr) return '';
  if (abbr === game.home_team) return game.home_team_name;
  if (abbr === game.away_team) return game.away_team_name;
  return abbr;
}

function gamePanelSubtitle(game: Matchup): string {
  return [
    game.game_date,
    `Week ${game.week}`,
    game.season_type === 'postseason' ? 'Postseason' : 'Regular season',
    game.is_completed ? 'Final' : 'Scheduled',
  ].join(' · ');
}

const Section: React.FC<{ id: string; title: string; children: React.ReactNode }> = ({ id, title, children }) => (
  <section
    className="rounded-lg border border-slate-700 bg-slate-800/40 p-3 flex flex-col gap-2"
    aria-labelledby={`game-section-${id}-title`}
    data-testid={`game-section-${id}`}
  >
    <h3 id={`game-section-${id}-title`} className="text-xs font-semibold uppercase tracking-wide text-slate-300">
      {title}
    </h3>
    {children}
  </section>
);

const Row: React.FC<{ label: React.ReactNode; children: React.ReactNode }> = ({ label, children }) => (
  <div className="flex items-baseline justify-between gap-3 text-sm">
    <dt className="text-slate-400">{label}</dt>
    <dd className="text-slate-100 font-mono tabular-nums text-right">{children}</dd>
  </div>
);

const TeamLine: React.FC<{
  abbr: string;
  name: string;
  score: number | null;
  isWinner: boolean;
  isHome?: boolean;
}> = ({ abbr, name, score, isWinner, isHome = false }) => (
  <div className="flex items-center justify-between gap-2" data-testid="game-panel-team">
    <div className="flex items-center gap-2 min-w-0">
      <TeamLink team={abbr}>
        <TeamLogo team={abbr} size="sm" />
      </TeamLink>
      <span className={`truncate text-sm ${isWinner ? 'text-white font-semibold' : 'text-slate-300'}`}>
        <TeamLink team={abbr}>{name}</TeamLink>
      </span>
      {isHome && <span className="text-[0.6875rem] text-slate-400 font-mono flex-shrink-0">HOME</span>}
    </div>
    {score !== null && (
      <span className={`font-mono text-lg tabular-nums ${isWinner ? 'text-white font-bold' : 'text-slate-400'}`}>
        {score}
      </span>
    )}
  </div>
);

const Header: React.FC<{ game: Matchup }> = ({ game }) => {
  const homeWon = game.is_completed && game.actual_winner === game.home_team;
  const awayWon = game.is_completed && game.actual_winner === game.away_team;
  return (
    <div className="flex flex-col gap-2" data-testid="game-panel-header">
      <TeamLine
        abbr={game.away_team}
        name={game.away_team_name}
        score={game.is_completed ? game.away_score : null}
        isWinner={awayWon}
      />
      <TeamLine
        abbr={game.home_team}
        name={game.home_team_name}
        score={game.is_completed ? game.home_score : null}
        isWinner={homeWon}
        isHome
      />
    </div>
  );
};

function gradeText(game: Matchup): string {
  if (game.is_graded) return game.prediction_correct ? 'Correct' : 'Upset';
  return game.has_logged_prediction ? 'Not resolved yet' : 'No prediction logged';
}

const ResultSection: React.FC<{ game: Matchup }> = ({ game }) => {
  if (!game.is_completed || game.home_score === null || game.away_score === null) return null;
  return (
    <Section id="result" title="Result">
      <dl className="flex flex-col gap-1">
        <Row label="Final">
          {game.away_team} {game.away_score} – {game.home_score} {game.home_team}
        </Row>
        {game.actual_winner && (
          <Row label="Winner">
            {teamName(game, game.actual_winner)}
            {game.actual_margin !== null && ` by ${Math.abs(game.actual_margin)}`}
          </Row>
        )}
        <Row label="Model grade">{gradeText(game)}</Row>
      </dl>
      {!game.has_logged_prediction && (
        <p className="text-xs text-slate-400">
          No pre-game forecast was logged for this game, so it is not counted as a hit or a miss.
        </p>
      )}
    </Section>
  );
};

const ProjectionSection: React.FC<{ game: Matchup }> = ({ game }) => {
  if (!game.has_prediction || !game.projection_basis) return null;
  const basis = BASIS_TEXT[game.projection_basis];
  return (
    <Section id="projection" title="Projection">
      <dl className="flex flex-col gap-1">
        <Row label="Basis">
          <span className="font-sans" data-testid="game-projection-basis">{basis.label}</span>
        </Row>
        {game.predicted_winner && (
          <Row label="Projected winner">
            {teamName(game, game.predicted_winner)}
            {game.projected_margin !== null && ` by ${Math.abs(game.projected_margin).toFixed(1)}`}
          </Row>
        )}
        {game.home_win_prob !== null && (
          <Row label={`${game.home_team} win probability`}>{pct(game.home_win_prob)}</Row>
        )}
      </dl>
      <p className="text-xs text-slate-400">{basis.hint}</p>
    </Section>
  );
};

const RESULT_STATUS: Record<'correct' | 'incorrect' | 'pending', string> = {
  correct: 'Correct',
  incorrect: 'Upset',
  pending: 'Pending',
};

const SeriesSection: React.FC<{ ctx: SeriesContext }> = ({ ctx }) => {
  const { series, gameNumber } = ctx;
  const f = series.prediction?.available ? series.prediction.forecast : null;
  return (
    <Section id="series" title="Playoff series">
      <dl className="flex flex-col gap-1">
        <Row label="Round">
          <span className="font-sans">{series.round}</span>
        </Row>
        <Row label="Game">
          {gameNumber} of {series.gamesPlayed}
        </Row>
        <Row label={series.seriesComplete ? 'Series result' : 'Series score'}>
          {series.teamA} {series.winsA} – {series.winsB} {series.teamB}
        </Row>
        {series.seriesComplete && series.winnerName && (
          <Row label="Series winner">
            <span className="font-sans">{series.winnerName}</span>
          </Row>
        )}
        {f && (
          <>
            <Row label="Series prediction">
              <span className="font-sans">{f.predictedWinnerName}</span>
            </Row>
            <Row label={`${f.teamHighAbbr} series win probability`}>{pct(f.pHighSeedWin)}</Row>
            <Row label="Expected length">{f.expectedGames.toFixed(2)} games</Row>
            <Row label="Prediction outcome">{RESULT_STATUS[f.resultStatus] ?? f.resultStatus}</Row>
          </>
        )}
      </dl>
      {series.prediction?.provenanceLabel && (
        <p className="text-xs text-slate-400">{series.prediction.provenanceLabel}</p>
      )}
      {f?.ratingBasis && <p className="text-xs text-slate-400">Ratings: {f.ratingBasis}</p>}
    </Section>
  );
};

const yesNo = (v: boolean): string => (v ? 'Yes' : 'No');

const FinalsSection: React.FC<{ ctx: FinalsContext }> = ({ ctx }) => {
  const { game: g, set } = ctx;
  const m = set.matchup;
  if (!m) return null;
  const hi = m.teamHighAbbr;
  const lo = m.teamLowAbbr;
  const factorRows: { label: string; high: string; low: string }[] = [];
  if (g.restApplied) {
    if (g.daysRestHigh !== null && g.daysRestLow !== null)
      factorRows.push({ label: 'Days of rest', high: String(g.daysRestHigh), low: String(g.daysRestLow) });
    factorRows.push({ label: 'Back-to-back', high: yesNo(g.backToBackHigh), low: yesNo(g.backToBackLow) });
    if (g.travelMilesHigh !== null && g.travelMilesLow !== null)
      factorRows.push({
        label: 'Travel (miles)',
        high: g.travelMilesHigh.toLocaleString('en-US'),
        low: g.travelMilesLow.toLocaleString('en-US'),
      });
    if (g.fatigueDragHigh !== null && g.fatigueDragLow !== null)
      factorRows.push({
        label: 'Fatigue drag (pts)',
        high: g.fatigueDragHigh.toFixed(2),
        low: g.fatigueDragLow.toFixed(2),
      });
  }
  factorRows.push({ label: 'Win probability, home court', high: pct(g.pHighSeedWinHca), low: pct(g.pLowSeedWinHca) });
  if (g.restApplied && g.pHighSeedWinWithRest !== null && g.pLowSeedWinWithRest !== null)
    factorRows.push({
      label: 'Win probability, with rest',
      high: pct(g.pHighSeedWinWithRest),
      low: pct(g.pLowSeedWinWithRest),
    });

  return (
    <Section id="finals" title={`Finals game ${g.game} factors`}>
      <dl className="flex flex-col gap-1">
        <Row label="Host">
          <span className="font-sans">{g.hostName}</span>
        </Row>
        <Row label="Pre-series chance it would be played">{pct(g.pGamePlayed)}</Row>
        <Row label="Prediction outcome">{RESULT_STATUS[g.resultStatus] ?? g.resultStatus}</Row>
      </dl>
      <div className="overflow-x-auto">
        <table className="w-full text-sm" data-testid="game-finals-factors">
          <caption className="sr-only">Finals game {g.game} factors by team</caption>
          <thead className="text-xs text-slate-400">
            <tr>
              <th scope="col" className="text-left font-medium py-1 pr-2">Factor</th>
              <th scope="col" className="text-right font-medium py-1 px-2">{hi}</th>
              <th scope="col" className="text-right font-medium py-1 pl-2">{lo}</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-700/60">
            {factorRows.map((r) => (
              <tr key={r.label}>
                <th scope="row" className="text-left font-normal text-slate-400 py-1 pr-2">{r.label}</th>
                <td className="text-right font-mono tabular-nums text-slate-100 py-1 px-2">{r.high}</td>
                <td className="text-right font-mono tabular-nums text-slate-100 py-1 pl-2">{r.low}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {!g.restApplied && set.restNote && <p className="text-xs text-slate-400">{set.restNote}</p>}
      <p className="text-xs text-slate-400">
        {set.formatLabel}. The pre-series chance comes from the series-length forecast; the win probabilities
        assume the game is played.
      </p>
    </Section>
  );
};

/** "Why the model said this" (front-office#321): nothing until the file is in, then the block. */
const WhySection: React.FC<{ game: Matchup }> = ({ game }) => {
  const why = useWnbaModelReasons(game.game_id);
  if (!game.has_prediction || why === undefined) return null;
  return (
    <div data-testid="game-panel-why" className="flex flex-col gap-1">
      <ModelReasonsBlock
        reasons={why.reasons}
        methodologyHref="/methodology"
        teamName={(abbr) => teamName(game, abbr)}
      />
      {/* Why there is no breakdown (e.g. a projection not made before the game): from the file. */}
      {why.note && (
        <p className="text-xs text-slate-400" data-testid="game-panel-why-note">
          {why.note}
        </p>
      )}
    </div>
  );
};

export interface GamePanelProps {
  game: Matchup;
  context?: GameContext;
}

/** The panel body for one game: content only, no chrome. */
export const GamePanel: React.FC<GamePanelProps> = ({ game, context }) => (
  <div className="flex flex-col gap-4 min-w-0" data-testid="game-panel">
    <Header game={game} />
    {/* ESPN's live score, or its final before the published data has it (front-office#351). */}
    {!game.is_completed && (
      <LiveResultStrip
        testId="game-panel-live"
        games={[
          {
            game_id: game.game_id,
            game_date: game.game_date,
            home_team: game.home_team,
            away_team: game.away_team,
            predicted_winner: committedPick(game),
          },
        ]}
      />
    )}
    <WhySection game={game} />
    <ResultSection game={game} />
    <ProjectionSection game={game} />
    {context?.series && <SeriesSection ctx={context.series} />}
    {context?.finals && <FinalsSection ctx={context.finals} />}
  </div>
);

export interface GameDetailPanelProps {
  /** null means closed. */
  game: Matchup | null;
  context?: GameContext;
  /** Must remove ?game= (useDetailQuery().close). */
  onClose: () => void;
  returnFocusTo?: HTMLElement | null;
}

/** A game in the shared detail panel: DetailPanel chrome around GamePanel content. */
export const GameDetailPanel: React.FC<GameDetailPanelProps> = ({ game, context, onClose, returnFocusTo }) => (
  <DetailPanel
    target={game ? { kind: 'game', id: game.game_id } : null}
    title={game ? gamePanelTitle(game) : ''}
    subtitle={game ? gamePanelSubtitle(game) : undefined}
    onClose={onClose}
    returnFocusTo={returnFocusTo}
  >
    {game && <GamePanel key={game.game_id} game={game} context={context} />}
  </DetailPanel>
);
