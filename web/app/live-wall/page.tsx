import React from 'react';
import { getLiveParams, getMatchupsData } from '@/lib/data';
import { LiveWall } from '@/components/live/LiveWall';
import type { LiveTrackedGame } from '@/components/live/LiveTonight';

/**
 * Live wall (#395). Statically exported like every other route, so the HTML is always
 * built and the page is always reachable — in season, out of season, three games on or
 * none. The "3 or more games" threshold governs promotion only (the banner on /matchups
 * and the nav count badge) and is decided client-side after the live feed responds;
 * nothing here is gated on it.
 *
 * The server supplies the same two things /matchups gives its live panel: the tracked
 * games with a logged pre-game projection, and margin_sigma. Tiles are score-only, so no
 * possession parameters, player values or season lines are needed.
 */
export const metadata = {
  title: 'Live wall: every game in progress, ranked | NBA Quantitative Analytics',
  description:
    'Every NBA game currently in progress in one view, ranked by how close the live win probability is, how little time is left and whether the game is in clutch time.',
};

export default function LiveWallPage() {
  const dataset = getMatchupsData();
  const liveParams = getLiveParams();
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

  // Games the published data has as final within a few days of this build: their
  // browser-kept win-probability history is dropped (front-office#353).
  const buildDay = Date.now();
  const publishedFinals = dataset.matchups
    .filter((g) => g.is_completed && Math.abs(Date.parse(`${g.game_date}T12:00:00Z`) - buildDay) <= 3 * 86_400_000)
    .map((g) => ({ game_id: g.game_id, home_team: g.home_team, away_team: g.away_team, is_completed: true }));

  return (
    <div className="container mx-auto px-4 py-8 max-w-7xl">
      <LiveWall games={liveGames} sigma={liveParams.sigma} published={publishedFinals} />
    </div>
  );
}
