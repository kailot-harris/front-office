'use client';

/** One playoff game as a card: teams, score, state and forecast. Used on /postseason and, with `onOpen`, on Matchups. */
import { CheckCircle2, XCircle, Radio } from 'lucide-react';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import type { LiveGame } from '@/lib/live/espnAdapter';
import { NEUTRAL_SITE_LABEL } from '@/lib/live/playoffGames';
import type { PostseasonGame, PostseasonTeam } from '@/lib/postseason/types';
import { forecastPick, formatKickoff, pct } from '@/lib/postseason/view';

function TeamRow({ side, score, won, live }: { side: PostseasonTeam; score: number | null; won: boolean; live: boolean }) {
  return (
    <div className="flex items-center gap-3 min-w-0">
      <TeamLogo team={side.team} size="sm" />
      <div className="min-w-0 flex-1">
        <span className={`block truncate text-sm ${won ? 'font-bold text-white' : 'text-slate-300'}`}>
          {side.seed != null && <span className="mr-1.5 font-mono text-xs text-slate-400">{side.seed}</span>}
          <TeamLink team={side.team}>{side.name}</TeamLink>
        </span>
        {side.record && <span className="block text-xs font-mono text-slate-400">{side.record}</span>}
      </div>
      {score != null && (
        <span className={`font-mono text-lg tabular-nums ${won || live ? 'font-bold text-white' : 'text-slate-400'}`}>{score}</span>
      )}
    </div>
  );
}

function StateBadge({ game, live }: { game: PostseasonGame; live: LiveGame | undefined }) {
  if (game.state === 'final') {
    return <span className="text-xs font-mono font-bold text-slate-300">Final</span>;
  }
  if (live && live.state === 'in') {
    return (
      <span className="inline-flex items-center gap-1 text-xs font-mono font-bold text-fo-accent">
        <Radio className="h-3 w-3" aria-hidden="true" /> Live · {live.detail}
      </span>
    );
  }
  if (live && live.state === 'post') {
    return <span className="text-xs font-mono font-bold text-slate-300">Final · result not yet graded</span>;
  }
  if (game.state === 'in_progress') {
    return <span className="text-xs font-mono font-bold text-slate-300">Kicked off</span>;
  }
  return <span className="text-xs font-mono text-slate-400">{formatKickoff(game.kickoff, game.gameday)}</span>;
}

export function ForecastLine({ game }: { game: PostseasonGame }) {
  const pick = forecastPick(game);
  if (!pick || !game.forecast) {
    return (
      <p className="text-xs text-slate-400">
        {game.state === 'final' ? 'No pre-game forecast was recorded for this game, so it is not graded.' : 'No forecast yet.'}
      </p>
    );
  }
  const label = game.forecast.kind === 'pregame' ? 'Pre-game forecast' : 'Current forecast (updates until kickoff)';
  const homeP = game.forecast.home_win_probability;
  return (
    <div className="space-y-1.5">
      <div className="flex items-center justify-between gap-2 text-xs">
        <span className="text-slate-400">{label}</span>
        <span className="font-mono text-slate-200">
          {pick.team} {pct(pick.probability)}
        </span>
      </div>
      <div
        className="flex h-1.5 overflow-hidden rounded-full bg-slate-800"
        role="img"
        aria-label={`${game.away.team} ${pct(1 - homeP)}, ${game.home.team} ${pct(homeP)}`}
      >
        <span className="bg-slate-500" style={{ width: `${(1 - homeP) * 100}%` }} />
        <span className="bg-fo-accent" style={{ width: `${homeP * 100}%` }} />
      </div>
      {game.forecast_correct != null && (
        <p className={`flex items-center gap-1 text-xs font-semibold ${game.forecast_correct ? 'text-fo-accent' : 'text-slate-300'}`}>
          {game.forecast_correct ? (
            <CheckCircle2 className="h-3.5 w-3.5" aria-hidden="true" />
          ) : (
            <XCircle className="h-3.5 w-3.5" aria-hidden="true" />
          )}
          {game.forecast_correct ? `Called it: ${pick.team} won` : `Missed: ${game.winner} won`}
        </p>
      )}
    </div>
  );
}

export interface PostseasonGameCardProps {
  game: PostseasonGame;
  live: LiveGame | undefined;
  neutralSite?: boolean;
  /** When set, the card has a button that opens the game (Matchups). */
  onOpen?: (game: PostseasonGame, trigger: HTMLElement) => void;
}

export function PostseasonGameCard({ game, live, neutralSite = game.neutral_site, onOpen }: PostseasonGameCardProps) {
  const liveScores = live && live.state !== 'pre';
  const awayScore = game.away_score ?? (liveScores ? live!.away.score : null);
  const homeScore = game.home_score ?? (liveScores ? live!.home.score : null);
  return (
    <li
      data-testid="postseason-game"
      data-state={game.state}
      className="rounded-xl border border-slate-800 bg-surface-raised/80 p-4 space-y-3"
    >
      <div className="flex items-center justify-between gap-2">
        <StateBadge game={game} live={live} />
        {neutralSite && <span className="text-xs text-slate-400">{NEUTRAL_SITE_LABEL}</span>}
      </div>
      <TeamRow side={game.away} score={awayScore} won={game.winner === game.away.team} live={!!liveScores} />
      <TeamRow side={game.home} score={homeScore} won={game.winner === game.home.team} live={!!liveScores} />
      <div className="border-t border-slate-800 pt-3">
        <ForecastLine game={game} />
      </div>
      {onOpen && (
        <button
          type="button"
          onClick={(e) => onOpen(game, e.currentTarget)}
          aria-label={`Open ${game.away.team} at ${game.home.team}`}
          className="cursor-pointer text-xs font-semibold text-fo-accent underline underline-offset-2"
        >
          Open game
        </button>
      )}
    </li>
  );
}
