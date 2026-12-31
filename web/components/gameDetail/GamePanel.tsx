'use client';

/**
 * An NFL game in the shared detail panel (front-office#283, spec decisions 6 and 7).
 * It replaces the old full-screen game modal: DetailPanel owns the chrome (dialog,
 * close button, Esc, focus trap, return focus, the ?game= history entry and Back);
 * GameDetailContent renders everything the modal showed (header with team links, scores,
 * projection, the preliminary box note, loading and missing-data states, and the
 * Overview, Team Comparison, Player Box Score, Game flow and Model Attribution tabs).
 *
 * The panel is 480px wide on desktop, so the content is one column whatever the
 * viewport. The tab bodies use sm:/lg: grid classes sized for full-width pages;
 * PANEL_REFLOW_CSS folds them back to one column inside the panel only.
 *
 * Live games (front-office#283, decision 6): when LiveToday has a live view for the open
 * game (see components/live/LivePanelContext.tsx for the rule), the panel shows the live
 * tabs (Game flow, Box score, Team stats, Drives, Key moments, Hot & cold) from
 * live/GameDetail.tsx instead of the archived tabs. Nothing renders the live view inline.
 */
import React from 'react';
import type { MatchupGame } from '@/lib/types';
import { DetailPanel } from '@/components/fo-shared/DetailPanel';
import { GameDetailContent } from './GameDetailContent';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import { pickFromMargin } from '@/lib/live/cardState';
import { GameDetail, type GameDetailProps } from '@/components/live/GameDetail';

const ONE_COL = 'grid-template-columns:repeat(1,minmax(0,1fr))';
export const PANEL_REFLOW_CSS = `
.fo-game-panel .sm\:grid-cols-2,.fo-game-panel .sm\:grid-cols-3,.fo-game-panel .md\:grid-cols-2,
.fo-game-panel .lg\:grid-cols-2,.fo-game-panel .lg\:grid-cols-3,.fo-game-panel .lg\:grid-cols-4,
.fo-game-panel .xl\:grid-cols-2{${ONE_COL}}
.fo-game-panel .sm\:col-span-2{grid-column:auto}
`;

/** "Away @ Home": the panel's title and accessible name. */
export function gamePanelTitle(matchup: MatchupGame): string {
  return `${matchup.away_team_name} @ ${matchup.home_team_name}`;
}

export interface GamePanelProps {
  matchup: MatchupGame;
  /** nflverse game_id -> ESPN event id (nfl_team_crosswalk.json); the Game flow tab loads flow/<event id>.json. */
  eventIds?: Record<string, string>;
  /** Live view props for this game (from LiveToday); when set, the panel shows the live tabs. */
  live?: GameDetailProps | null;
}

/** The live view applies only when it is for this panel's game. */
export function liveDetailFor(matchup: MatchupGame | null, live: GameDetailProps | null | undefined): GameDetailProps | null {
  return matchup && live && live.gameId === matchup.game_id ? live : null;
}

/** The panel body for one game: content only, no chrome. */
export const GamePanel: React.FC<GamePanelProps> = ({ matchup, eventIds, live }) => {
  const liveView = liveDetailFor(matchup, live);
  return (
    <div className="fo-game-panel" data-testid="game-panel" data-live={liveView ? '' : undefined}>
      <style>{PANEL_REFLOW_CSS}</style>
      {liveView ? (
        <GameDetail key={`live-${liveView.gameId}`} {...liveView} variant="panel" />
      ) : (
        <>
          {/* ESPN's live score, or its final before the published data has it (front-office#351). */}
          {!matchup.is_completed && eventIds?.[matchup.game_id] && (
            <LiveResultStrip
              testId="game-panel-live"
              games={[
                {
                  game_id: matchup.game_id,
                  event_id: eventIds[matchup.game_id],
                  game_date: matchup.gameday,
                  home_team: matchup.home_team,
                  away_team: matchup.away_team,
                  predicted_winner: pickFromMargin(matchup.projected_margin, matchup.home_team, matchup.away_team),
                },
              ]}
            />
          )}
          <GameDetailContent matchup={matchup} eventIds={eventIds} />
        </>
      )}
    </div>
  );
};

export interface GameDetailPanelProps {
  /** null means closed. */
  matchup: MatchupGame | null;
  /** Must remove ?game= (useDetailQuery().close). */
  onClose: () => void;
  returnFocusTo?: HTMLElement | null;
  eventIds?: Record<string, string>;
  live?: GameDetailProps | null;
}

/** A game in the shared detail panel: DetailPanel chrome around GamePanel content. */
export const GameDetailPanel: React.FC<GameDetailPanelProps> = ({ matchup, onClose, returnFocusTo, eventIds, live }) => (
  <DetailPanel
    target={matchup ? { kind: 'game', id: matchup.game_id } : null}
    title={matchup ? gamePanelTitle(matchup) : ''}
    onClose={onClose}
    returnFocusTo={returnFocusTo}
  >
    {matchup && <GamePanel key={matchup.game_id} matchup={matchup} eventIds={eventIds} live={live} />}
  </DetailPanel>
);
