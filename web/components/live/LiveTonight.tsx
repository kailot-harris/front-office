'use client';

/**
 * "Live tonight" panel: the in-game companion (NBA_analytics#353 + #352, beta).
 * Renders only when one of the page's games is scheduled for today (ET).
 */
import React, { useEffect, useMemo, useRef, useState } from 'react';
import Link from 'next/link';
import { Activity, AlertTriangle, Flame, LayoutGrid, Radio } from 'lucide-react';
import { scoreboardDates, type LiveGame } from '@/lib/live/espnAdapter';
import {
  elapsedFraction,
  isClutch,
  liveHomeWp,
  modelVsReality,
  pregameMargin,
  REGULATION_SEC,
  upsetStatus,
  type LivePlayerValues,
} from '@/lib/live/liveWp';
import { computeExcitementIndex } from '@/lib/live/excitement';
import { computeAccountability, type AccountabilityGameInput } from '@/lib/live/accountability';
import { gameSecondsAt } from '@/lib/live/liveClock';
import type { SeasonLine } from '@/lib/live/hotCold';
import { useLiveScoreboard } from './useLiveFeed';
import { LIVE_SCORES_UNAVAILABLE } from '@/lib/live/scoreboardFetch';
import { WALL_PROMOTION_MIN } from '@/lib/live/wallRank';
import { GameDetail } from './GameDetail';
import { consumeLiveParam } from '@/lib/live/liveDeepLink';
import type { PossessionParams } from '@/lib/live/possession';

export interface LiveTrackedGame {
  game_id: string;
  game_date: string;
  home_team: string;
  away_team: string;
  predicted_margin: number | null;
  predicted_home_win_prob: number | null;
}

export interface LiveTonightProps {
  games: LiveTrackedGame[];
  sigma: number;
  /** Possession term inputs (live_params.json); the game detail panel uses them, the cards stay score-only. */
  possession?: PossessionParams;
  /** R-exported player value model for late scratches & official ruled-out injuries (#352). */
  playerValues?: LivePlayerValues | null;
  /** Logged completed games for the public model accountability bar (#353). */
  accountabilityGames?: readonly AccountabilityGameInput[];
  /** Start date for logged accountability (config.R LIVE_ACCOUNTABILITY_START_DATE via live_params.json). */
  accountabilityStartDate?: string;
  /** Season totals by ESPN athlete id, for the "Hot & cold" tab. */
  season?: Readonly<Record<string, SeasonLine>>;
  /** Test hook: the clock used to decide which games are "today". */
  now?: Date;
}

const pct = (p: number) => `${Math.round(p * 100)}%`;
const signed = (x: number) => (x > 0 ? `+${x.toFixed(1)}` : x.toFixed(1));

function WpCurve({ points, label }: { points: { x: number; y: number }[]; label: string }) {
  if (points.length < 2) return null;
  const maxX = Math.max(REGULATION_SEC, ...points.map((p) => p.x));
  const W = 300;
  const H = 60;
  const d = points.map((p, i) => `${i === 0 ? 'M' : 'L'}${((p.x / maxX) * W).toFixed(1)},${((1 - p.y) * H).toFixed(1)}`).join(' ');
  return (
    <svg viewBox={`0 0 ${W} ${H}`} className="w-full h-16" role="img" aria-label={label}>
      <line x1={0} x2={W} y1={H / 2} y2={H / 2} stroke="currentColor" className="text-slate-700" strokeDasharray="3 3" />
      <path d={d} fill="none" stroke="currentColor" className="text-orange-400" strokeWidth={1.5} />
    </svg>
  );
}

interface CardProps {
  tracked: LiveTrackedGame;
  live: LiveGame | undefined;
  invalid: boolean;
  feedDown: boolean;
  sigma: number;
  open: boolean;
  onToggle: () => void;
  history: { x: number; y: number }[];
}

function LiveCard({ tracked, live, invalid, feedDown, sigma, open, onToggle, history }: CardProps) {
  const pm = pregameMargin(tracked, sigma);
  const pregameProb = tracked.predicted_home_win_prob;
  if (!live || invalid || !pm) {
    return (
      <div className="bg-surface-raised border border-slate-800 rounded-xl p-4 text-sm" data-testid={`live-card-${tracked.game_id}`}>
        <div className="font-bold text-white">
          {tracked.away_team} @ {tracked.home_team}
        </div>
        <div className="text-slate-400 text-xs mt-1 flex items-center gap-1.5">
          <AlertTriangle className="w-3.5 h-3.5" />
          {invalid || feedDown ? 'Live data unavailable' : !pm ? 'No pre-game projection to start from' : 'Waiting for the live feed'}
        </div>
      </div>
    );
  }

  const lead = live.home.score - live.away.score;
  const wp = liveHomeWp({ state: live.state, lead, period: live.period, clockSec: live.clockSec, margin: pm.margin, sigma });
  const upset = upsetStatus(pregameProb, live.state, wp, lead);
  const clutch = isClutch(live.state, live.period, live.clockSec, lead);
  const mvr = live.state === 'in' ? modelVsReality(lead, pm.margin, sigma, elapsedFraction(live.period, live.clockSec)) : null;
  const excitement = computeExcitementIndex(history);
  const underdogAbbr = upset.underdog === 'home' ? tracked.home_team : upset.underdog === 'away' ? tracked.away_team : null;


  return (
    <div className="bg-surface-raised border border-slate-800 rounded-xl p-4 text-sm space-y-2" data-testid={`live-card-${tracked.game_id}`}>
      <div className="flex items-center justify-between">
        <div className="font-mono text-white">
          <span className="font-bold">{tracked.away_team}</span> {live.away.score} <span className="text-slate-500">@</span>{' '}
          <span className="font-bold">{tracked.home_team}</span> {live.home.score}
        </div>
        <span className="text-xs text-slate-400 font-mono">{live.detail}</span>
      </div>

      <div>
        <div className="flex justify-between text-xs font-mono text-slate-400">
          <span>
            {tracked.away_team} {pct(1 - wp)}
          </span>
          <span>Live win probability</span>
          <span>
            {tracked.home_team} {pct(wp)}
          </span>
        </div>
        <div className="h-2 rounded-full bg-slate-700 overflow-hidden flex mt-1" aria-label={`${tracked.home_team} win probability ${pct(wp)}`}>
          <div className="bg-slate-400" style={{ width: `${(1 - wp) * 100}%` }} />
          <div className="bg-orange-400" style={{ width: `${wp * 100}%` }} />
        </div>
        {pregameProb != null && (
          <div className="text-[11px] text-slate-500 font-mono mt-1">
            Pre-game: {tracked.home_team} {pct(pregameProb)} (projected margin {signed(pm.margin)})
          </div>
        )}
      </div>

      <div className="flex flex-wrap gap-1.5 text-[11px] font-mono">
        {upset.final && underdogAbbr && (
          <span className="px-2 py-0.5 rounded-full bg-rose-500/10 text-rose-300 border border-rose-500/30">
            Upset: {underdogAbbr} won at {pct(upset.underdogPregameProb ?? 0)} pre-game
          </span>
        )}
        {upset.inProgress && underdogAbbr && (
          <span className="px-2 py-0.5 rounded-full bg-amber-500/10 text-amber-300 border border-amber-500/30">
            Upset watch: {underdogAbbr} now favored
          </span>
        )}
        {clutch && (
          <span className="px-2 py-0.5 rounded-full bg-orange-500/10 text-orange-300 border border-orange-500/30 flex items-center gap-1">
            <Flame className="w-3 h-3" /> Clutch time
          </span>
        )}
        {mvr && (
          <span
            className="px-2 py-0.5 rounded-full bg-slate-500/10 text-slate-300 border border-slate-600"
            title={`Expected lead by now ${signed(mvr.expectedLead)}, actual ${signed(mvr.actualLead)}, tolerance ±${mvr.threshold.toFixed(1)}`}
          >
            {mvr.status === 'on_script'
              ? 'Model vs. reality: on script'
              : `Model vs. reality: ${mvr.status === 'home_ahead' ? tracked.home_team : tracked.away_team} ahead of the projection`}
          </span>
        )}
        {excitement && (
          <span
            data-testid={`live-card-excitement-${tracked.game_id}`}
            className="px-2 py-0.5 rounded-full bg-indigo-500/10 text-indigo-300 border border-indigo-500/30"
          >
            Excitement {excitement.score.toFixed(1)}/10 · {excitement.tier}
          </span>
        )}
      </div>

      <WpCurve points={history} label={`${tracked.home_team} win probability since this page opened`} />

      {live.state !== 'pre' && (
        <button type="button" onClick={onToggle} className="text-xs text-accent-400 hover:underline font-mono" aria-expanded={open}>
          {open ? 'Hide game detail' : 'Follow this game'}
        </button>
      )}
    </div>
  );
}

const NO_SEASON: Readonly<Record<string, SeasonLine>> = {};
const NO_ACCOUNTABILITY: readonly AccountabilityGameInput[] = [];

export function LiveTonight({
  games,
  sigma,
  possession,
  playerValues = null,
  accountabilityGames = NO_ACCOUNTABILITY,
  accountabilityStartDate = '2026-12-04',
  season = NO_SEASON,
  now,
}: LiveTonightProps) {
  // "Today" is decided in the browser after mount: the page is prerendered on the build date,
  // so deciding it during render would mismatch on hydration whenever the reader's date differs.
  const [clientNow, setClientNow] = useState<Date | null>(now ?? null);
  useEffect(() => {
    if (!now) setClientNow(new Date());
  }, [now]);
  const today = useMemo(() => {
    if (!clientNow) return [];
    const dates = new Set(scoreboardDates(clientNow).map((d) => `${d.slice(0, 4)}-${d.slice(4, 6)}-${d.slice(6)}`));
    return games.filter((g) => dates.has(g.game_date));
  }, [games, clientNow]);
  const ids = useMemo(() => today.map((g) => g.game_id), [today]);
  const feed = useLiveScoreboard(ids);
  const [openId, setOpenId] = useState<string | null>(null);

  // ?live=<game_id> (the landing page's "Game flow" link for a game in progress) opens that
  // game's detail once it is on today's list, then scrolls to its card. Read once at mount.
  const pendingLiveRef = useRef<string | null | undefined>(undefined);
  useEffect(() => {
    if (pendingLiveRef.current === undefined) pendingLiveRef.current = consumeLiveParam();
    const want = pendingLiveRef.current;
    if (!want || !today.some((g) => g.game_id === want)) return;
    pendingLiveRef.current = null;
    setOpenId(want);
    requestAnimationFrame(() =>
      document.querySelector(`[data-testid="live-card-${want}"]`)?.scrollIntoView({ block: 'start', behavior: 'smooth' }),
    );
  }, [today]);

  const accountability = useMemo(
    () => computeAccountability(accountabilityGames, accountabilityStartDate),
    [accountabilityGames, accountabilityStartDate],
  );

  // In-memory WP history per game for the small curve (since the page opened).
  const historyRef = useRef<Record<string, { x: number; y: number }[]>>({});
  for (const g of today) {
    const live = feed.games[g.game_id];
    const pm = pregameMargin(g, sigma);
    if (!live || !pm || live.state === 'pre') continue;
    const x = gameSecondsAt(live.period, live.clockSec);
    const y = liveHomeWp({ state: live.state, lead: live.home.score - live.away.score, period: live.period, clockSec: live.clockSec, margin: pm.margin, sigma });
    const h = (historyRef.current[g.game_id] ??= []);
    const last = h[h.length - 1];
    if (!last || last.x !== x || last.y !== y) h.push({ x, y });
  }

  if (today.length === 0) return null;
  const anyLive = Object.values(feed.games).some((g) => g.state === 'in');
  // Promotion only (#395): on a heavy slate, point the reader at the ranked wall. This panel
  // is otherwise unchanged, and nothing here is ever hidden because the wall exists.
  const liveCount = Object.values(feed.games).filter((g) => g.state === 'in').length;
  const openGame = today.find((g) => g.game_id === openId) ?? null;
  const openLive = openGame ? feed.games[openGame.game_id] : undefined;
  const openPm = openGame ? pregameMargin(openGame, sigma) : null;

  return (
    <section className="space-y-3" aria-labelledby="live-tonight-heading">
      <div className="flex flex-wrap items-center gap-2">
        <h2 id="live-tonight-heading" className="text-lg font-black text-white flex items-center gap-2">
          {anyLive ? <Radio className="w-4 h-4 text-rose-400" /> : <Activity className="w-4 h-4 text-orange-400" />}
          Live tonight
        </h2>
        {feed.stalled && (
          <span
            data-testid="live-feed-stalled"
            className="text-[11px] font-mono px-2 py-0.5 rounded-full bg-amber-500/10 text-amber-300 border border-amber-500/30"
          >
            Live feed stalled — retrying
          </span>
        )}
        {!feed.stalled && feed.status === 'unavailable' && (
          <span data-testid="live-scores-unavailable" className="text-xs text-slate-400 font-mono">{LIVE_SCORES_UNAVAILABLE}</span>
        )}
      </div>
      <p className="text-xs text-slate-400 max-w-3xl">
        Live chances update with the score, possession and clock.
      </p>
      {liveCount >= WALL_PROMOTION_MIN && (
        <Link
          href="/live-wall"
          data-testid="live-wall-promotion"
          className="flex items-center gap-2 rounded-xl border border-accent-500/30 bg-accent-500/10 px-3.5 py-2 text-xs font-mono text-accent-300 hover:border-accent-400 hover:text-accent-200 transition-colors"
        >
          <LayoutGrid className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
          <span>
            {liveCount} games in progress — see them all ranked on the Live wall →
          </span>
        </Link>
      )}
      {accountability.graded > 0 && (
        <div
          data-testid="live-accountability-bar"
          className="flex flex-wrap items-center gap-x-4 gap-y-1 rounded-xl border border-slate-800 bg-surface-raised/60 px-3.5 py-2 text-xs font-mono text-slate-300"
        >
          <span className="text-slate-400 uppercase tracking-wide text-[11px]">
            Model accountability (logged since {accountability.sinceDate})
          </span>
          <span>
            <strong className="text-white">
              {accountability.correct}/{accountability.graded}
            </strong>{' '}
            ({accountability.accuracyPct?.toFixed(1)}%)
          </span>
          {accountability.brierScore != null && (
            <span>
              Brier <strong className="text-white">{accountability.brierScore.toFixed(3)}</strong>
            </span>
          )}
          <span>
            Upsets <strong className="text-white">{accountability.upsetCount}</strong>
            {accountability.biggestUpset && (
              <span className="text-slate-400">
                {' '}
                (biggest: {accountability.biggestUpset.winner} over {accountability.biggestUpset.loser} at{' '}
                {pct(accountability.biggestUpset.winnerPregameProb)})
              </span>
            )}
          </span>
        </div>
      )}
      <div className="grid gap-3 md:grid-cols-2">
        {today.map((g) => (
          <LiveCard
            key={g.game_id}
            tracked={g}
            live={feed.games[g.game_id]}
            invalid={feed.invalid.includes(g.game_id)}
            feedDown={feed.status === 'unavailable'}
            sigma={sigma}
            open={openId === g.game_id}
            onToggle={() => setOpenId((o) => (o === g.game_id ? null : g.game_id))}
            history={historyRef.current[g.game_id] ?? []}
          />
        ))}
      </div>
      {openGame && openLive && openPm && openLive.state !== 'pre' && (
        <GameDetail
          key={openGame.game_id}
          gameId={openGame.game_id}
          live={openLive}
          homeAbbr={openGame.home_team}
          awayAbbr={openGame.away_team}
          margin={openPm.margin}
          sigma={sigma}
          possession={possession}
          playerValues={playerValues}
          season={season}
        />
      )}
    </section>
  );
}
