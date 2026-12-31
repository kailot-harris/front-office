'use client';

/**
 * A playoff game in the shared detail panel (NFL_analytics#516). Playoff games are not in
 * matchups_current_week.json, so the regular-season tabs have nothing to read; this shows what
 * postseason.json has (round, kickoff or score, forecast), the live tabs while the game is on
 * today's slate, and the play-by-play replay once it is archived.
 */
import React from 'react';
import { DetailPanel } from '@/components/fo-shared/DetailPanel';
import { NflGameFlowTab } from '@/components/flow/NflGameFlowTab';
import { GameDetail, type GameDetailProps } from '@/components/live/GameDetail';
import { LiveResultStrip } from '@/components/live/LiveResultStrip';
import { ForecastLine } from '@/components/postseason/PostseasonGameCard';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { isNeutralSite, NEUTRAL_SITE_LABEL, PLAYOFF_FINAL_UNPUBLISHED_LABEL } from '@/lib/live/playoffGames';
import type { PostseasonGame, PostseasonRound } from '@/lib/postseason/types';
import { forecastPick, formatKickoff } from '@/lib/postseason/view';
import { PANEL_REFLOW_CSS } from './GamePanel';

export interface PlayoffGamePanelProps {
  /** null means closed. */
  game: PostseasonGame | null;
  round: PostseasonRound | null;
  onClose: () => void;
  returnFocusTo?: HTMLElement | null;
  /** nflverse game_id -> ESPN event id. */
  eventIds: Record<string, string>;
  /** Live view props (from LiveToday); used when they are for this game. */
  live?: GameDetailProps | null;
}

function PlayoffGameBody({ game, round, eventId, live }: { game: PostseasonGame; round: PostseasonRound; eventId: string | null; live: GameDetailProps | null }) {
  if (live) return <GameDetail key={`live-${live.gameId}`} {...live} variant="panel" />;
  const final = game.state === 'final';
  return (
    <div className="space-y-4">
      <div className="space-y-0.5 text-xs text-slate-400">
        <div className="font-mono font-semibold text-slate-300">
          {round.label}
          {isNeutralSite(game, round.code) && <span className="font-normal"> · {NEUTRAL_SITE_LABEL}</span>}
        </div>
        <div>{formatKickoff(game.kickoff, game.gameday)}</div>
        {final && <div className="font-semibold text-slate-300">Final</div>}
      </div>
      <div className="space-y-1">
        {([[game.away, game.away_score], [game.home, game.home_score]] as const).map(([side, score]) => (
          <div key={side.team} className="flex items-center justify-between gap-3 text-sm">
            <TeamLink team={side.team} className={game.winner === side.team ? 'font-bold text-white' : 'text-slate-300'}>
              {side.name}
            </TeamLink>
            {score != null && <span className="font-mono text-lg tabular-nums text-white">{score}</span>}
          </div>
        ))}
      </div>
      {!final && eventId && (
        <LiveResultStrip
          testId="playoff-panel-live"
          games={[
            {
              game_id: game.game_id,
              event_id: eventId,
              game_date: game.gameday,
              home_team: game.home.team,
              away_team: game.away.team,
              predicted_winner: game.forecast?.kind === 'pregame' ? (forecastPick(game)?.team ?? null) : null,
              final_label: PLAYOFF_FINAL_UNPUBLISHED_LABEL,
            },
          ]}
        />
      )}
      <ForecastLine game={game} />
      {final && <NflGameFlowTab espnEventId={eventId} playoff />}
    </div>
  );
}

export function PlayoffGamePanel({ game, round, onClose, returnFocusTo, eventIds, live }: PlayoffGamePanelProps) {
  return (
    <DetailPanel
      target={game && round ? { kind: 'game', id: game.game_id } : null}
      title={game ? `${game.away.name} @ ${game.home.name}` : ''}
      onClose={onClose}
      returnFocusTo={returnFocusTo}
    >
      {game && round && (
        <div className="fo-game-panel" data-testid="playoff-game-panel">
          <style>{PANEL_REFLOW_CSS}</style>
          <PlayoffGameBody
            key={game.game_id}
            game={game}
            round={round}
            eventId={eventIds[game.game_id] ?? null}
            live={live && live.gameId === game.game_id ? live : null}
          />
        </div>
      )}
    </DetailPanel>
  );
}
