import React, { Suspense } from 'react';
import { Swords } from 'lucide-react';
import { getLiveParams, getMatchupsData, getSeasonPlayerLines } from '@/lib/data';
import { LiveTonight, type LiveTrackedGame } from '@/components/live/LiveTonight';
import { MatchupsClient } from '@/components/MatchupsClient';
import { SeasonSourceBadge } from '@/components/SeasonSourceBadge';
import { formatSeasonLabel, SEASON_SOURCES } from '@/lib/season';
import { HowToReadDisclosure } from '@/components/HowToReadDisclosure';

export const metadata = {
  title: 'Matchups: Weekly Slates, Projections & Graded Results | NBA Quantitative Analytics',
  description:
    'Per-game NBA matchup slates for the whole season: live model projections for the current week, final scores with graded prediction results for past weeks, and pending projections for upcoming weeks.',
};

const SEASON_LINES_WINDOW_DAYS = 3;

export default function MatchupsPage() {
  const dataset = getMatchupsData();
  const activeSlate = dataset.slates.find((s) => s.slate === dataset.active_slate) ?? null;
  const seasonLabel =
    formatSeasonLabel(dataset.season_label) ?? dataset.season_label;
  const liveParams = getLiveParams();
  // Only games not yet graded are candidates for the live panel; the client keeps those dated today (ET).
  const liveGames: LiveTrackedGame[] = dataset.matchups
    .filter((g) => !g.is_completed && g.has_projection)
    .map((g) => ({
      game_id: g.game_id,
      game_date: g.game_date,
      home_team: g.home_team,
      away_team: g.away_team,
      predicted_margin: g.predicted_margin,
      predicted_home_win_prob: g.predicted_home_win_prob,
    }));
  // Season lines for the "Hot & cold" tab: only teams playing within a few days of this build, so the
  // page does not carry every roster. A stale build shows "no season data" rather than wrong numbers.
  const buildDay = Date.now();
  const nearBuild = (d: string) => Math.abs(Date.parse(`${d}T12:00:00Z`) - buildDay) <= SEASON_LINES_WINDOW_DAYS * 86_400_000;
  const liveSeason = getSeasonPlayerLines([
    ...new Set(liveGames.filter((g) => nearBuild(g.game_date)).flatMap((g) => [g.home_team, g.away_team])),
  ]);

  return (
    <div className="container mx-auto px-4 py-8 max-w-7xl space-y-6">
      <div className="relative pb-6">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <div className="flex items-center gap-2 mb-1">
              <span className="text-xs font-bold uppercase tracking-wider px-2.5 py-0.5 rounded-full bg-accent-500/10 text-accent-400 border border-accent-500/20 font-mono flex items-center gap-1.5">
                <Swords className="w-3.5 h-3.5" />
                <span>Per-Game Projection Engine</span>
              </span>
              <span className="text-xs text-slate-400 font-mono">
                {seasonLabel} season · {dataset.available_slates.length} weekly slates ·{' '}
                {dataset.total_games} games
              </span>
              <SeasonSourceBadge
                season={seasonLabel}
                kind="projection"
                label="Season"
                title={SEASON_SOURCES.matchups.note}
              />
            </div>
            <h1 className="text-3xl font-black tracking-tight text-white"><span className="text-orange-400">NBA</span> Matchups</h1>
            <p className="text-slate-400 text-sm mt-1 max-w-3xl">
              Every game of the {seasonLabel} season — and only that season — bucketed into
              weekly slates. Past weeks show the real final score next to the model&apos;s pre-game
              forecast and whether it graded out correct; the active week shows live projections; upcoming
              weeks show the pending projection with no score or result.
            </p>
            {/*
              Two different models produce the projections on this page. Saying so
              here, and labelling every card and table row with its basis, is what
              keeps the page from implying the two numbers are comparable.
            */}
            <p className="text-slate-400 text-xs mt-2 max-w-3xl font-mono">
              Projection basis: {dataset.games_logged_basis} game
              {dataset.games_logged_basis === 1 ? '' : 's'} carry the logged slate model&apos;s own
              pre-game projection — the only basis that is graded for accuracy —
              and {dataset.games_ensemble_basis ?? dataset.games_ratings_basis} are projected from
              the primary 4-model ensemble ({dataset.ratings_source}). The two come from unrelated
              inputs, are never averaged, and every game is labelled with the one that produced it.
            </p>
          </div>

          <div className="flex items-center gap-2.5 text-xs font-mono">
            <div className="bg-surface-raised border border-slate-800 rounded-xl px-3 py-2 text-right">
              <span className="text-slate-500 block text-[11px] sm:text-[10px] uppercase">Active Slate</span>
              <span className="text-white font-bold">Week {dataset.active_slate}</span>
            </div>
            {/* With nothing graded yet, say so instead of printing a bare "0 /". */}
            <div className="bg-surface-raised border border-slate-800 rounded-xl px-3 py-2 text-right">
              <span className="text-slate-500 block text-[11px] sm:text-[10px] uppercase">
                {dataset.graded_games_available ? 'Graded / Pending' : 'Grading'}
              </span>
              <span className="text-accent-400 font-bold">
                {dataset.graded_games_available
                  ? `${dataset.completed_games} / ${dataset.pending_games}`
                  : 'Not yet graded'}
              </span>
            </div>
            {activeSlate && (
              <div className="bg-surface-raised border border-slate-800 rounded-xl px-3 py-2 text-right">
                <span className="text-slate-500 block text-[11px] sm:text-[10px] uppercase">Window</span>
                <span className="text-white font-bold">{activeSlate.start_date}</span>
              </div>
            )}
          </div>
        </div>
        <div className="w-full h-[2px] bg-gradient-to-r from-orange-400 via-orange-500/40 to-transparent mt-4" />
      </div>

      <HowToReadDisclosure pageKey="matchups">
        Past weeks show the real final score next to the model&rsquo;s pre-game forecast, graded as
        correct or not. The active week&rsquo;s projections are generated right before tip-off and
        are the only numbers on this page scored for accuracy; upcoming weeks show a pending
        projection with no result yet. The projection basis note above tells you whether a given
        game&rsquo;s number came from the logged slate model or the separate 4-model ensemble —
        the two are never averaged together.
      </HowToReadDisclosure>

      <LiveTonight
        games={liveGames}
        sigma={liveParams.sigma}
        possession={liveParams.possession}
        playerValues={liveParams.playerValues}
        accountabilityGames={dataset.matchups}
        accountabilityStartDate={liveParams.accountabilityStartDate}
        season={liveSeason}
      />

      <Suspense fallback={null}>
        <MatchupsClient dataset={dataset} />
      </Suspense>
    </div>
  );
}
