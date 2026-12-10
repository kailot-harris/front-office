'use client';

/**
 * The real NBA postseason (front-office#288). Reads postseason.json only: the play-in games
 * and the best-of-7 series the NBA has scheduled, each series' state, the model's prediction
 * recorded before Game 1 and, once the series is over, that prediction graded against the
 * result. Games tipping off today also poll the ESPN scoreboard in the browser so a live
 * score shows between daily data refreshes; live scores are never graded.
 */
import Link from 'next/link';
import { useEffect, useState, type ReactNode } from 'react';
import { CheckCircle2, XCircle, Radio } from 'lucide-react';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { useLiveScoreboard } from '@/components/live/useLiveFeed';
import type { LiveGame } from '@/lib/live/espnAdapter';
import type { PlayInGame, PostseasonDataset, PostseasonSeries, PostseasonTeam } from '@/lib/postseason/types';
import {
  byConference,
  currentSeriesGame,
  formatTipoff,
  liveTrackedIds,
  nextUnsetRound,
  pct,
  playInPick,
  playedRoundsNewestFirst,
  seriesPick,
  seriesScoreline,
} from '@/lib/postseason/view';

export interface PostseasonClientProps {
  data: PostseasonDataset | null;
}

function TeamRow({ side, right, strong }: { side: PostseasonTeam; right: ReactNode; strong: boolean }) {
  return (
    <div className="flex items-center gap-3 min-w-0">
      <TeamLogo team={side.team} size="sm" />
      <div className="min-w-0 flex-1">
        <span className={`block truncate text-sm ${strong ? 'font-bold text-white' : 'text-slate-300'}`}>
          <TeamLink team={side.team}>{side.name}</TeamLink>
        </span>
        {side.record && <span className="block text-xs font-mono text-slate-400">{side.record}</span>}
      </div>
      {right}
    </div>
  );
}

function GradeLine({ correct, pickTeam, winner }: { correct: boolean | null; pickTeam: string; winner: string | null }) {
  if (correct == null) return null;
  return (
    <p className={`flex items-center gap-1 text-xs font-semibold ${correct ? 'text-fo-accent' : 'text-slate-300'}`}>
      {correct ? <CheckCircle2 className="h-3.5 w-3.5" aria-hidden="true" /> : <XCircle className="h-3.5 w-3.5" aria-hidden="true" />}
      {correct ? `Called it: ${pickTeam} won` : `Missed: ${winner} won`}
    </p>
  );
}

function ProbabilityBar({ left, right, leftP }: { left: string; right: string; leftP: number }) {
  return (
    <div
      className="flex h-1.5 overflow-hidden rounded-full bg-slate-800"
      role="img"
      aria-label={`${left} ${pct(leftP)}, ${right} ${pct(1 - leftP)}`}
    >
      <span className="bg-fo-accent" style={{ width: `${leftP * 100}%` }} />
      <span className="bg-slate-500" style={{ width: `${(1 - leftP) * 100}%` }} />
    </div>
  );
}

function LiveBadge({ live }: { live: LiveGame | undefined }) {
  if (!live || live.state !== 'in') return null;
  return (
    <span className="inline-flex items-center gap-1 text-xs font-mono font-bold text-fo-accent">
      <Radio className="h-3 w-3" aria-hidden="true" /> Live · {live.detail}
    </span>
  );
}

function SeriesCard({ s, live }: { s: PostseasonSeries; live: (id: string) => LiveGame | undefined }) {
  const pick = seriesPick(s);
  const current = currentSeriesGame(s);
  const liveGame = current ? live(current.game_id) : undefined;
  const winsClass = (won: boolean) => `font-mono text-lg tabular-nums ${won ? 'font-bold text-white' : 'text-slate-400'}`;
  return (
    <li data-testid="postseason-series" data-state={s.state} className="rounded-xl border border-slate-800 bg-surface-raised/80 p-4 space-y-3">
      <div className="flex items-center justify-between gap-2">
        <span className="text-xs font-mono font-bold text-slate-300">{seriesScoreline(s)}</span>
        <LiveBadge live={liveGame} />
      </div>
      <div className="grid gap-4 sm:grid-cols-2">
        <div className="space-y-2" data-testid="series-result">
          <h4 className="text-xs font-mono font-bold uppercase text-slate-400">Series</h4>
          <TeamRow side={s.team_a} strong={s.winner === s.team_a.team} right={<span className={winsClass(s.winner === s.team_a.team)}>{s.wins_a}</span>} />
          <TeamRow side={s.team_b} strong={s.winner === s.team_b.team} right={<span className={winsClass(s.winner === s.team_b.team)}>{s.wins_b}</span>} />
          <p className="text-xs text-slate-400">
            {s.team_a.team} has home court.
            {current && !liveGame && ` Game ${current.game_number}: ${formatTipoff(current.tipoff, current.game_date)}.`}
            {liveGame && liveGame.state === 'in' && ` Game ${current!.game_number}: ${liveGame.away.abbr} ${liveGame.away.score}, ${liveGame.home.abbr} ${liveGame.home.score}.`}
          </p>
        </div>
        <div className="space-y-2" data-testid="series-prediction">
          <h4 className="text-xs font-mono font-bold uppercase text-slate-400">Model before Game 1</h4>
          {pick && s.prediction ? (
            <>
              <p className="text-sm font-mono text-slate-200">
                {pick.team} in the series, {pct(pick.probability)}
              </p>
              <ProbabilityBar left={s.team_a.team} right={s.team_b.team} leftP={s.prediction.team_a_win_probability} />
              {s.prediction.expected_games != null && (
                <p className="text-xs text-slate-400">Expected length {s.prediction.expected_games.toFixed(1)} games</p>
              )}
              <GradeLine correct={s.prediction_correct} pickTeam={pick.team} winner={s.winner} />
            </>
          ) : (
            <p className="text-xs text-slate-400">
              {s.state === 'scheduled'
                ? 'Not recorded yet. It is recorded before Game 1 tips off.'
                : 'No prediction was recorded before Game 1, so this series is not graded.'}
            </p>
          )}
        </div>
      </div>
    </li>
  );
}

function PlayInCard({ g, live }: { g: PlayInGame; live: LiveGame | undefined }) {
  const pick = playInPick(g);
  const liveScores = live && live.state !== 'pre' && g.state !== 'final';
  const score = (side: 'home' | 'away') => {
    const v = g.state === 'final' ? g[`${side}_score`] : liveScores ? live![side].score : null;
    return v == null ? null : <span className={`font-mono text-lg tabular-nums ${g.winner === g[side].team ? 'font-bold text-white' : 'text-slate-400'}`}>{v}</span>;
  };
  return (
    <li data-testid="postseason-play-in" data-state={g.state} className="rounded-xl border border-slate-800 bg-surface-raised/80 p-4 space-y-3">
      <div className="flex items-center justify-between gap-2">
        {g.state === 'final' ? (
          <span className="text-xs font-mono font-bold text-slate-300">Final</span>
        ) : live && live.state === 'in' ? (
          <LiveBadge live={live} />
        ) : (
          <span className="text-xs font-mono text-slate-400">{formatTipoff(g.tipoff, g.game_date)}</span>
        )}
      </div>
      <TeamRow side={g.away} strong={g.winner === g.away.team} right={score('away')} />
      <TeamRow side={g.home} strong={g.winner === g.home.team} right={score('home')} />
      <div className="border-t border-slate-800 pt-3 space-y-1.5">
        {pick && g.forecast ? (
          <>
            <div className="flex items-center justify-between gap-2 text-xs">
              <span className="text-slate-400">Pre-game forecast</span>
              <span className="font-mono text-slate-200">
                {pick.team} {pct(pick.probability)}
              </span>
            </div>
            <ProbabilityBar left={g.home.team} right={g.away.team} leftP={g.forecast.home_win_probability} />
            <GradeLine correct={g.forecast_correct} pickTeam={pick.team} winner={g.winner} />
          </>
        ) : (
          <p className="text-xs text-slate-400">
            {g.state === 'final' ? 'No pre-game forecast was recorded for this game, so it is not graded.' : 'No pre-game forecast recorded yet.'}
          </p>
        )}
      </div>
    </li>
  );
}

function useNow(): number | null {
  // Null during the static render, so the server HTML never depends on build time.
  const [now, setNow] = useState<number | null>(null);
  useEffect(() => {
    setNow(Date.now());
    const t = setInterval(() => setNow(Date.now()), 5 * 60_000);
    return () => clearInterval(t);
  }, []);
  return now;
}

export function PostseasonClient({ data }: PostseasonClientProps) {
  const now = useNow();
  const tracked = data && now != null ? liveTrackedIds(data, now) : [];
  const feed = useLiveScoreboard(tracked, tracked.length > 0);
  const live = (id: string) => feed.games[id];

  if (!data || data.status === 'not_set') {
    return (
      <section data-testid="postseason-empty" className="rounded-xl border border-slate-800 bg-surface-raised/80 p-6 space-y-2">
        <h2 className="text-lg font-bold text-white">The {data?.season_label ?? ''} bracket is not set yet</h2>
        <p className="text-sm text-slate-300 max-w-2xl">
          The NBA sets the play-in and playoff field after the last regular-season games in April. Once those games are on
          the schedule, this page shows every play-in game and series, the model&apos;s prediction for each series recorded
          before Game 1 and, when a series ends, whether that prediction was right.
        </p>
        <p className="text-sm text-slate-300">
          For simulated series between any two teams today, see the{' '}
          <Link href="/playoffs" className="font-semibold text-fo-accent underline underline-offset-2">
            Playoff Simulator
          </Link>
          .
        </p>
      </section>
    );
  }

  const rounds = playedRoundsNewestFirst(data);
  const next = nextUnsetRound(data);
  const { summary } = data;

  return (
    <div className="space-y-8">
      <dl className="grid grid-cols-2 sm:grid-cols-3 gap-3 max-w-2xl" data-testid="postseason-summary">
        <div className="rounded-xl border border-slate-800 bg-surface-raised/80 px-4 py-3">
          <dt className="text-xs text-slate-400">Series decided</dt>
          <dd className="font-mono text-lg font-bold text-white">
            {summary.series_complete} of {summary.series_total}
          </dd>
        </div>
        <div className="rounded-xl border border-slate-800 bg-surface-raised/80 px-4 py-3">
          <dt className="text-xs text-slate-400">Series predictions right</dt>
          <dd className="font-mono text-lg font-bold text-white">
            {summary.series_graded ? `${summary.series_correct} of ${summary.series_graded}` : 'None graded yet'}
          </dd>
        </div>
        <div className="rounded-xl border border-slate-800 bg-surface-raised/80 px-4 py-3">
          <dt className="text-xs text-slate-400">Play-in forecasts right</dt>
          <dd className="font-mono text-lg font-bold text-white">
            {summary.play_in_graded ? `${summary.play_in_correct} of ${summary.play_in_graded}` : 'None graded yet'}
          </dd>
        </div>
      </dl>

      {next && (
        <p className="text-sm text-slate-300" data-testid="postseason-next">
          <span className="font-semibold text-white">{next.label}:</span> matchups are set when the round before it ends.
        </p>
      )}

      {rounds.map((round) => (
        <section key={round.code} aria-labelledby={`round-${round.key}`} className="space-y-4">
          <h2 id={`round-${round.key}`} className="text-xl font-black tracking-tight text-white">
            {round.label}
          </h2>
          {byConference(round.series).map((group) => (
            <div key={group.label ?? 'none'} className="space-y-2">
              {group.label && <h3 className="text-xs font-mono font-bold uppercase text-slate-400">{group.label}</h3>}
              <ul className="grid gap-3 lg:grid-cols-2">
                {group.items.map((s) => (
                  <SeriesCard key={s.series_id} s={s} live={live} />
                ))}
              </ul>
            </div>
          ))}
        </section>
      ))}

      {data.play_in.games.length > 0 && (
        <section aria-labelledby="round-play-in" className="space-y-4">
          <h2 id="round-play-in" className="text-xl font-black tracking-tight text-white">
            Play-In Tournament
          </h2>
          {byConference(data.play_in.games).map((group) => (
            <div key={group.label ?? 'none'} className="space-y-2">
              {group.label && <h3 className="text-xs font-mono font-bold uppercase text-slate-400">{group.label}</h3>}
              <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
                {group.items.map((g) => (
                  <PlayInCard key={g.game_id} g={g} live={live(g.game_id)} />
                ))}
              </ul>
            </div>
          ))}
        </section>
      )}
    </div>
  );
}
