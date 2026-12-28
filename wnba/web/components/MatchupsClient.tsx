'use client';

import React, { useState, useMemo, useEffect, useCallback } from 'react';
import { MatchupsPayload, Matchup, MatchupWeek } from '@/lib/matchupTypes';
import type { ClassificationReport } from '@/lib/types';
import type { FinalsGamePredictionSet, PlayoffBracketSeason } from '@/lib/playoffTypes';
import { useDetailQuery } from '@/components/fo-shared/DetailPanel';
import { GameDetailPanel } from '@/components/gameDetail/GamePanel';
import { findGameContext } from '@/components/gameDetail/gameContext';
import { MatchupCard } from '@/components/MatchupCard';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { FollowedTeamMark, MyTeamsStyles, followedRow, useFollowedTeam } from '@/components/myTeams/wnbaMyTeams';
import { HowToRead } from '@/components/HowToRead';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { InlineDrawer, MethodologyLink } from '@/components/MethodologyNotes';
import { LiveResultStrip, type LiveResultGame } from '@/components/live/LiveResultStrip';
import { committedPick } from '@/lib/live/cardState';
import { LayoutGrid, Table2, Calendar, Check, X, CircleDashed } from 'lucide-react';

const formatClassificationRate = (value: number | null): string =>
  value === null || !Number.isFinite(value) ? 'not available' : `${(value * 100).toFixed(1)}%`;

const ClassificationStrip: React.FC<{
  heading: string;
  report?: ClassificationReport;
  testId?: string;
}> = ({ heading, report, testId }) => {
  if (!report || (report.games === 0 && report.excluded === 0)) {
    return null;
  }

  return (
    <div
      className="bg-slate-800/40 border border-slate-700 rounded-lg px-4 py-2.5 text-xs flex flex-wrap items-center justify-between gap-x-6 gap-y-2"
      data-testid={testId}
    >
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <span className="font-mono uppercase text-[0.6875rem] font-semibold text-slate-300">
          {heading}
        </span>
        <span className="font-mono text-slate-400">
          {report.games} games
          {report.excluded > 0 ? ` · ${report.excluded} excluded` : ''}
        </span>
        {report.games < 20 && (
          <span className="px-1.5 py-0.5 rounded bg-slate-800/80 text-slate-400 text-[0.625rem]">
            small sample
          </span>
        )}
      </div>
      <div className="flex flex-wrap items-center gap-x-4 gap-y-1 font-mono text-slate-300">
        <span>
          TP {report.matrix.tp} · FP {report.matrix.fp} · FN {report.matrix.fn} · TN{' '}
          {report.matrix.tn}
        </span>
        <span>
          <GlossaryTerm term="precision" label="Precision" />:{' '}
          <strong className="text-white">
            {formatClassificationRate(report.metrics.precision)}
          </strong>
        </span>
        <span>
          <GlossaryTerm term="recall" label="Recall" />:{' '}
          <strong className="text-white">
            {formatClassificationRate(report.metrics.recall)}
          </strong>
        </span>
        <span>
          <GlossaryTerm term="specificity" label="Specificity" />:{' '}
          <strong className="text-white">
            {formatClassificationRate(report.metrics.specificity)}
          </strong>
        </span>
        <span>
          <GlossaryTerm term="F1" label="F1" />:{' '}
          <strong className="text-white">
            {formatClassificationRate(report.metrics.f1)}
          </strong>
        </span>
      </div>
    </div>
  );
};

interface MatchupsClientProps {
  data: MatchupsPayload;
  /** Freshness/source line rendered under the h1 (front-office#267). */
  dataStamp?: React.ReactNode;
  /** playoff_bracket_2026.json: series context for postseason games in the panel. */
  bracket?: PlayoffBracketSeason | null;
  /** finals_game_predictions_2026.json: per-game factors for Finals games in the panel. */
  finals?: FinalsGamePredictionSet | null;
}

/** Opens a game in the detail panel; the element is where focus returns on close. */
export type SelectGame = (game: Matchup, opener: HTMLElement | null) => void;

export const MatchupsClient: React.FC<MatchupsClientProps> = ({ data, dataStamp, bracket, finals }) => {
  const [selectedWeek, setSelectedWeek] = useState<number>(data.active_week);
  const [viewMode, setViewMode] = useState<'cards' | 'table'>('cards');
  const [returnFocusEl, setReturnFocusEl] = useState<HTMLElement | null>(null);

  // The open game lives in ?game=<id> (shared detail panel, front-office#284): a card
  // or row pushes it, Esc / close / Back remove it, and a deep link opens it on load.
  const { target: detailTarget, open: openDetail, close: closeDetail } = useDetailQuery();
  const selectedGame = useMemo(
    () =>
      detailTarget?.kind === 'game'
        ? (data.matchups.find((m) => m.game_id === detailTarget.id) ?? null)
        : null,
    [data.matchups, detailTarget],
  );
  const selectedContext = useMemo(
    () => (selectedGame ? findGameContext(selectedGame, bracket, finals) : undefined),
    [selectedGame, bracket, finals],
  );

  // A game opened from the URL jumps the week ribbon to that game's week.
  const selectedGameId = selectedGame?.game_id ?? null;
  const selectedGameWeek = selectedGame?.week ?? null;
  useEffect(() => {
    if (selectedGameId !== null && selectedGameWeek !== null) setSelectedWeek(selectedGameWeek);
  }, [selectedGameId, selectedGameWeek]);

  // Closing (by any route) forgets the opener so a later deep link does not refocus it.
  useEffect(() => {
    if (selectedGameId === null) setReturnFocusEl(null);
  }, [selectedGameId]);

  const handleSelectGame = useCallback<SelectGame>(
    (game, opener) => {
      setReturnFocusEl(opener);
      openDetail({ kind: 'game', id: game.game_id });
    },
    [openDetail],
  );

  const weekById = useMemo(() => {
    const m = new Map<number, MatchupWeek>();
    data.weeks.forEach((w) => m.set(w.week, w));
    return m;
  }, [data.weeks]);

  const gamesByWeek = useMemo(() => {
    const m = new Map<number, Matchup[]>();
    data.matchups.forEach((g) => {
      const list = m.get(g.week);
      if (list) list.push(g);
      else m.set(g.week, [g]);
    });
    return m;
  }, [data.matchups]);

  const games = gamesByWeek.get(selectedWeek) ?? [];
  const week = weekById.get(selectedWeek);

  // Today's games the published data has not finished, for the live strip (front-office#351).
  const liveGames = useMemo<LiveResultGame[]>(
    () =>
      data.matchups
        .filter((m) => !m.is_completed)
        .map((m) => ({
          game_id: m.game_id,
          game_date: m.game_date,
          home_team: m.home_team,
          away_team: m.away_team,
          predicted_winner: committedPick(m),
        })),
    [data.matchups],
  );

  return (
    <div className="flex flex-col gap-6">
      <Header data={data} dataStamp={dataStamp} />

      {/* Today's games with ESPN's live score, or its final before the published data has it
          (front-office#351). The season totals above change only through the published data. */}
      <LiveResultStrip games={liveGames} testId="matchups-live" showScheduled title="Today" />

      {/* WEEK RIBBON.
          Iterates available_weeks, NOT 1..max(): the week index is a label and
          the range is not dense (the 2026 season has no week 18 at all -- the
          pre-playoff break). Building this from a range would render a phantom
          empty week. See MatchupsPayload.available_weeks. */}
      <nav aria-label="Week selector" className="flex flex-col gap-2">
        <div className="flex items-center gap-2 text-sm text-slate-400">
          <Calendar className="w-4 h-4" aria-hidden="true" />
          <span>Week</span>
        </div>
        <div className="flex gap-1.5 overflow-x-auto pb-2">
          {data.available_weeks.map((w) => {
            const meta = weekById.get(w);
            const isActive = w === selectedWeek;
            const isCurrent = w === data.active_week;
            const allPlayed = meta ? meta.completed_games === meta.total_games : false;
            const nonePlayed = meta ? meta.completed_games === 0 : false;

            return (
              <button
                key={w}
                type="button"
                onClick={() => setSelectedWeek(w)}
                aria-current={isActive ? 'true' : undefined}
                title={
                  meta
                    ? `${meta.start_date} to ${meta.end_date} — ${meta.total_games} games`
                    : undefined
                }
                className={`flex-shrink-0 px-3 py-2 rounded-md border text-sm transition-colors ${
                  isActive
                    ? 'bg-amber-500/20 border-amber-500/60 text-amber-200 font-semibold'
                    : 'bg-slate-800/60 border-slate-700 text-slate-300 hover:border-slate-500'
                }`}
              >
                <span className="font-mono">{w}</span>
                <span className="block text-[0.6875rem] sm:text-[0.625rem] leading-tight mt-0.5">
                  {nonePlayed ? (
                    <span className="text-sky-400">Upcoming</span>
                  ) : allPlayed ? (
                    <span className={isCurrent ? 'text-amber-300' : 'text-slate-400'}>
                      Final
                    </span>
                  ) : (
                    <span className="text-sky-400">In progress</span>
                  )}
                </span>
              </button>
            );
          })}
        </div>
      </nav>

      {/* Selected week summary + view toggle */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-col gap-0.5">
          <h2 className="text-xl font-bold text-white">
            Week {selectedWeek}
            {week && (
              <span className="text-slate-400 text-sm font-normal ml-2 font-mono">
                {week.start_date} – {week.end_date}
              </span>
            )}
          </h2>
          {week && <WeekAccuracy week={week} />}
        </div>

        <div className="flex gap-1 rounded-md border border-slate-700 p-1 bg-slate-800/60">
          <ViewButton
            active={viewMode === 'cards'}
            onClick={() => setViewMode('cards')}
            icon={<LayoutGrid className="w-4 h-4" aria-hidden="true" />}
            label="Cards"
          />
          <ViewButton
            active={viewMode === 'table'}
            onClick={() => setViewMode('table')}
            icon={<Table2 className="w-4 h-4" aria-hidden="true" />}
            label="Table"
          />
        </div>
      </div>

      {week && (
        <ClassificationStrip
          heading={`Week ${week.week} classification (home wins)`}
          report={week.classification}
          testId="week-classification-summary"
        />
      )}

      {games.length === 0 ? (
        <p className="text-slate-400">No games in this week.</p>
      ) : viewMode === 'cards' ? (
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          {games.map((g) => (
            <MatchupCard key={g.game_id} game={g} onSelect={handleSelectGame} />
          ))}
        </div>
      ) : (
        <MatchupTable games={games} onSelect={handleSelectGame} />
      )}

      {/* Game detail panel. display:contents keeps the fixed panel out of the parent's
          gap/space-y layout, which would otherwise push it down from the viewport top. */}
      <div className="contents">
        <GameDetailPanel
          game={selectedGame}
          context={selectedContext}
          onClose={closeDetail}
          returnFocusTo={returnFocusEl}
        />
      </div>
    </div>
  );
};

const Header: React.FC<{ data: MatchupsPayload; dataStamp?: React.ReactNode }> = ({ data, dataStamp }) => {
  const s = data.summary;

  return (
    <header className="relative flex flex-col gap-3 pb-6">
      <div>
        <h1 className="text-3xl font-bold text-white">
          <span className="text-accent-400">WNBA</span> Matchups
        </h1>
        {dataStamp}
        <p className="text-slate-400 text-sm mt-1">
          {data.season} season · {s.total_games} games · {data.season_start} to{' '}
          {data.season_end}
        </p>
        <div className="mt-2">
          <HowToRead pageKey="matchups">
            Every game of the season is bucketed into a week, including completed games with a
            final score and upcoming games that only show a prediction. &quot;Graded&quot; games
            are completed games where the model&apos;s forecast has been checked against the actual
            result, so the accuracy stat only updates as weeks are actually played — it is not a
            running guess about weeks that haven&apos;t happened yet.
          </HowToRead>
        </div>
      </div>

      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        <Stat label="Played" value={`${s.completed_games} / ${s.total_games}`} />
        <Stat label="Scheduled" value={s.pending_games} />
        <Stat label="Graded" value={s.graded_games} />
        {/* Accuracy is shown ONLY when something is graded. The payload sets
            accuracy_pct to null otherwise, so there is no 0% / NaN% branch. */}
        <Stat
          label="Model accuracy"
          value={
            s.graded_games_available && s.accuracy_pct !== null
              ? `${s.accuracy_pct}%`
              : 'Not yet graded'
          }
          sub={
            s.graded_games_available && s.correct_games !== null
              ? `${s.correct_games} of ${s.graded_games} correct`
              : undefined
          }
        />
      </div>

      <ClassificationStrip
        heading="Season classification (home wins)"
        report={s.classification}
        testId="season-classification-summary"
      />

      {/* COVERAGE DISCLOSURE. Not decoration: for 2026, 308 of 352 played games
          have no logged prediction, because prediction_accuracy_logger.R only
          began writing on 2026-09-17. Without this note the accuracy figure
          reads as a season-long record when it covers ~6 weeks. */}
      {s.played_without_logged_prediction > 0 && (
        <div className="rounded-lg border border-slate-700 bg-slate-800/40 px-4 py-3 text-sm text-slate-300">
          <p data-testid="prediction-coverage">
            Accuracy is based on the {s.graded_games} games with a pre-game forecast on record.
          </p>
          <InlineDrawer className="mt-1.5">
            The other {s.played_without_logged_prediction} show a season-rating estimate, labeled on
            each card and never graded.{' '}
            <MethodologyLink href="/matchups/methodology/" />
          </InlineDrawer>
        </div>
      )}
      <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-violet-400 via-violet-500/40 to-transparent" />
    </header>
  );
};

const WeekAccuracy: React.FC<{ week: MatchupWeek }> = ({ week }) => {
  // Null accuracy_pct means this week graded nothing. Say so rather than
  // rendering 0%, which would read as "the model got every game wrong".
  if (week.graded_games === 0 || week.accuracy_pct === null) {
    return (
      <p className="text-sm text-slate-400">
        {week.completed_games} of {week.total_games} played · no graded
        predictions this week
      </p>
    );
  }

  return (
    <p className="text-sm text-slate-400">
      {week.completed_games} of {week.total_games} played ·{' '}
      <span className="text-slate-200 font-semibold">
        {week.correct_games} / {week.graded_games} correct ({week.accuracy_pct}%)
      </span>
    </p>
  );
};

const Stat: React.FC<{ label: string; value: React.ReactNode; sub?: string }> = ({
  label,
  value,
  sub,
}) => (
  <div className="rounded-lg border border-slate-700 bg-slate-800/50 px-4 py-3">
    <p className="text-xs uppercase tracking-wide text-slate-400">{label}</p>
    <p className="text-lg font-bold text-white mt-0.5">{value}</p>
    {sub && <p className="text-xs text-slate-400 mt-0.5">{sub}</p>}
  </div>
);

const ViewButton: React.FC<{
  active: boolean;
  onClick: () => void;
  icon: React.ReactNode;
  label: string;
}> = ({ active, onClick, icon, label }) => (
  <button
    type="button"
    onClick={onClick}
    aria-pressed={active}
    className={`flex items-center gap-1.5 px-3 py-1.5 rounded text-sm transition-colors ${
      active
        ? 'bg-amber-500/20 text-amber-200 font-semibold'
        : 'text-slate-400 hover:text-slate-200'
    }`}
  >
    {icon}
    {label}
  </button>
);

// My Teams (front-office#315): a game involving a followed team gets the shared row
// highlight, and the followed side gets the star mark.
const MatchupTable: React.FC<{ games: Matchup[]; onSelect: SelectGame }> = ({ games, onSelect }) => {
  const isFollowed = useFollowedTeam();
  return (
  <div className="overflow-x-auto rounded-lg border border-slate-700">
    <MyTeamsStyles />
    <table className="w-full text-sm">
      <thead className="bg-slate-800/80 text-slate-400 text-xs uppercase tracking-wide">
        <tr>
          <th className="px-3 py-2 text-left font-medium">Date</th>
          <th className="px-3 py-2 text-left font-medium">Matchup</th>
          <th className="px-3 py-2 text-right font-medium">Score</th>
          <th className="px-3 py-2 text-left font-medium">Projected</th>
          <th className="px-3 py-2 text-right font-medium">Home win %</th>
          <th className="px-3 py-2 text-center font-medium">Result</th>
        </tr>
      </thead>
      <tbody className="divide-y divide-slate-700/70">
        {games.map((g) => (
          <tr
            key={g.game_id}
            {...followedRow('hover:bg-slate-800/40 cursor-pointer', isFollowed(g.home_team) || isFollowed(g.away_team))}
            data-testid="matchup-row"
            data-game-id={g.game_id}
            onClick={(e) => {
              // Team links stop propagation themselves; the date button handles keyboard use.
              const btn = e.currentTarget.querySelector<HTMLButtonElement>('button[data-game-open]');
              onSelect(g, btn);
            }}
          >
            <td className="px-3 py-2 font-mono text-xs text-slate-400 whitespace-nowrap">
              <button
                type="button"
                data-game-open
                className="underline-offset-2 hover:underline hover:text-slate-200 focus-visible:outline focus-visible:outline-2 focus-visible:outline-amber-400 rounded"
                onClick={(e) => {
                  e.stopPropagation();
                  onSelect(g, e.currentTarget);
                }}
              >
                {g.game_date}
                <span className="sr-only">
                  {' '}
                  game details, {g.away_team_name} at {g.home_team_name}
                </span>
              </button>
            </td>
            <td className="px-3 py-2">
              <div className="flex items-center gap-1.5 whitespace-nowrap">
                <TeamLink team={g.away_team}><TeamLogo team={g.away_team} size="xs" /></TeamLink>
                <span className="text-slate-300"><TeamLink team={g.away_team}>{g.away_team}</TeamLink><FollowedTeamMark team={g.away_team} /></span>
                <span className="text-slate-400">@</span>
                <TeamLink team={g.home_team}><TeamLogo team={g.home_team} size="xs" /></TeamLink>
                <span className="text-slate-300"><TeamLink team={g.home_team}>{g.home_team}</TeamLink><FollowedTeamMark team={g.home_team} /></span>
              </div>
            </td>
            <td className="px-3 py-2 text-right font-mono tabular-nums whitespace-nowrap">
              {g.is_completed ? (
                <span className="text-slate-200">
                  {g.away_score} – {g.home_score}
                </span>
              ) : (
                <span className="text-slate-400">—</span>
              )}
            </td>
            <td className="px-3 py-2 whitespace-nowrap">
              {g.predicted_winner ? (
                <span className="text-slate-300">
                  {g.predicted_winner}
                  {g.projected_margin !== null && (
                    <span className="text-slate-400 font-mono ml-1">
                      by {Math.abs(g.projected_margin).toFixed(1)}
                    </span>
                  )}
                  {/* The weaker basis is marked inline so a reader scanning the
                      table can tell the two models apart without opening a card. */}
                  {g.projection_basis === 'team_rating_differential' && (
                    <span
                      className="text-slate-400 ml-1.5 text-xs"
                      title="Rating differential, not the per-game model. Never graded."
                    >
                      (rating)
                    </span>
                  )}
                </span>
              ) : (
                <span className="text-slate-400">—</span>
              )}
            </td>
            <td className="px-3 py-2 text-right font-mono tabular-nums text-slate-400">
              {g.home_win_prob !== null
                ? `${(g.home_win_prob * 100).toFixed(1)}%`
                : '—'}
            </td>
            <td className="px-3 py-2 text-center">
              {g.is_graded ? (
                g.prediction_correct ? (
                  <Check
                    className="w-4 h-4 text-emerald-400 inline"
                    aria-label="Correct"
                  />
                ) : (
                  <X className="w-4 h-4 text-amber-400 inline" aria-label="Upset" />
                )
              ) : (
                <CircleDashed
                  className="w-4 h-4 text-slate-400 inline"
                  aria-label={
                    g.has_logged_prediction ? 'Not resolved' : 'No prediction logged'
                  }
                />
              )}
            </td>
          </tr>
        ))}
      </tbody>
    </table>
  </div>
  );
};
