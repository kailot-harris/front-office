import React, { Suspense } from 'react';
import { pickFromMargin } from '@/lib/live/cardState';
import {
  getLiveAccountability,
  getLiveEventIds,
  getLiveParams,
  getLiveQbRosters,
  getLiveSeasonLines,
  getLiveWpModel,
  getMatchupsData,
  getPostseason,
} from '@/lib/data';
import { currentRound, playoffTrackedGames } from '@/lib/live/playoffGames';
import { LiveToday, type LiveTrackedGame } from '@/components/live/LiveToday';
import { MatchupsClient } from '@/components/MatchupsClient';
import { MatchupsDetailProvider } from '@/components/live/LivePanelContext';
import { MatchupsPlayerHost } from '@/components/playerDetail/MatchupsPlayerHost';
import { GlossaryTerm } from '@/components/Glossary';
import { HowToRead } from '@/components/HowToRead';
import { MethodologyLink } from '@/components/MethodologyNotes';
import { DataStamp } from '@/components/DataStamp';
import { DATA_SOURCES, generatedAtOf } from '@/lib/dataStamp';

export const metadata = {
  title: 'Weekly NFL Matchups & Projections',
  description:
    'Game-by-game projected margins, win probabilities, and situational fatigue adjustments for all weekly NFL matchups.',
};

export default function MatchupsPage() {
  const dataset = getMatchupsData();
  const postseason = getPostseason();
  const round = currentRound(postseason);
  const { sigma, accountabilityStartDate } = getLiveParams();
  const eventIds = getLiveEventIds();
  const wpModel = getLiveWpModel();
  const qbRosters = getLiveQbRosters();
  const accountabilityGames = getLiveAccountability();
  const seasonLines = getLiveSeasonLines();
  // This week's and next week's games with an ESPN event id; the panel keeps only today's (ET) in the browser.
  // Finished games stay in: a same-day score refresh marks them completed while they are still on today's slate.
  const liveGames: LiveTrackedGame[] = dataset.matchups
    .filter((m) => (m.week === dataset.active_week || m.week === dataset.active_week + 1) && eventIds[m.game_id])
    .map((m): LiveTrackedGame => ({
      game_id: m.game_id,
      event_id: eventIds[m.game_id],
      game_date: m.gameday,
      home_team: m.home_team,
      away_team: m.away_team,
      predicted_margin: m.projected_margin,
      predicted_home_win_prob: m.home_win_prob,
      predicted_winner: pickFromMargin(m.projected_margin, m.home_team, m.away_team),
      is_completed: m.is_completed === true,
    }))
    // Playoff games join here only; the matchups file stays regular season (NFL_analytics#516).
    .concat(playoffTrackedGames(postseason, eventIds));

  // Local simulator only: pretend "today" is this ET date (YYYY-MM-DD). Never set in a deployed build.
  const simDate = process.env.NEXT_PUBLIC_NFL_LIVE_SIM_TODAY;
  const simToday = simDate && /^\d{4}-\d{2}-\d{2}$/.test(simDate) ? new Date(`${simDate}T17:00:00Z`) : undefined;

  return (
    <div className="max-w-7xl mx-auto px-4 sm:px-6 lg:px-8 py-8 space-y-6">
      {/* Header Banner */}
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <div className="flex items-center gap-2 mb-1">
              <span className="text-xs text-slate-400 font-mono">Weeks 1 – 18 (272 Games) and the playoffs</span>
            </div>
            <h1 className="text-3xl font-black tracking-tight text-white flex items-center gap-3">
              <span><span className="text-emerald-400">NFL</span> Weekly Matchup Projections</span>
            </h1>
            <DataStamp generatedAt={generatedAtOf(dataset)} source={DATA_SOURCES.nflverse} />
            <p className="text-slate-400 text-sm mt-1 max-w-3xl">
              This season&rsquo;s games by week: forecast before, result after.{' '}
              <MethodologyLink href="/matchups/methodology/" />
            </p>
          </div>

          {/* Quick Context Chips */}
          <div className="flex items-center gap-2.5 text-xs font-mono">
            <div className="bg-surface-raised border border-slate-800 rounded-xl px-3 py-2 text-right">
              <span className="text-slate-500 block text-[11px] sm:text-[10px] uppercase">Active Slate</span>
              <span className="text-white font-bold">{round ? round.label : `Week ${dataset.active_week}`}</span>
            </div>
            <div className="bg-surface-raised border border-slate-800 rounded-xl px-3 py-2 text-right">
              <span className="text-slate-500 block text-[11px] sm:text-[10px] uppercase">Schedule Slate</span>
              <span className="text-emerald-400 font-bold">{dataset.total_games} Games</span>
            </div>
          </div>
        </div>
        <div className="absolute bottom-0 left-0 right-0 h-[2px] bg-gradient-to-r from-emerald-400 via-emerald-500/40 to-transparent" />
      </div>

      <HowToRead pageKey="matchups">
        <p>
          <strong>Projected margin</strong> is the model&apos;s expected point differential for the home team, built
          from each team&apos;s <GlossaryTerm term="Elo" className="text-slate-300" /> rating plus rest, short-week,
          and travel-distance adjustments. <strong>Win probability</strong> converts that margin into a calibrated home victory probability using the
          league&apos;s <GlossaryTerm term="Margin σ (Sigma)" className="text-slate-300" />, so a 3-point favorite
          is not nearly as safe as a 14-point favorite even though both are favorites.
        </p>
      </HowToRead>

      {/* One detail panel for the page: the Live today tiles and the matchup cards both open it,
          and a live game shows its live tabs there (front-office#283). The provider adds no
          DOM, so the space-y-6 spacing is unchanged. */}
      <MatchupsDetailProvider>
        {/* The player panel shares the provider's useDetailQuery() (front-office#285). */}
        <MatchupsPlayerHost>
          <LiveToday
            games={liveGames}
            sigma={sigma}
            wpModel={wpModel}
            qbRosters={qbRosters}
            seasonLines={seasonLines}
            accountabilityGames={accountabilityGames}
            accountabilityStartDate={accountabilityStartDate}
            now={simToday}
          />

          {/* Main Interactive Client */}
          <Suspense fallback={<div className="p-8 text-center text-slate-500 font-mono">Loading matchups...</div>}>
            <MatchupsClient dataset={dataset} eventIds={eventIds} postseason={postseason} />
          </Suspense>
        </MatchupsPlayerHost>
      </MatchupsDetailProvider>
    </div>
  );
}
