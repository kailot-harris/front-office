'use client';

/**
 * "Live tonight" panel: the in-game companion (NBA_analytics#353 + #352, beta).
 * Renders only when one of the page's games is scheduled for today (ET).
 */
import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import Link from 'next/link';
import { Activity, AlertTriangle, Flame, LayoutGrid, Radio } from 'lucide-react';
import { scoreboardDates, type LiveGame } from '@/lib/live/espnAdapter';
import {
  elapsedFraction,
  isClutch,
  modelVsReality,
  pregameMargin,
  upsetStatus,
  type LivePlayerValues,
} from '@/components/fo-shared/live/wp/nbaLiveWp';
import { WpSparkline } from '@/components/fo-shared/WpSparkline';
import type { WpPoint } from '@/components/fo-shared/live/wpHistory';
import {
  cardHomeWp,
  dropPublishedFinals,
  excitementInput,
  recordPoll,
  wpHistoryFor,
  type PublishedGame,
} from '@/lib/live/wpSpark';
import { LiveWpMethodLink } from './LiveWpMethodLink';
import { computeExcitementIndex } from '@/lib/live/excitement';
import { computeAccountability, type AccountabilityGameInput } from '@/lib/live/accountability';
import type { SeasonLine } from '@/lib/live/hotCold';
import { useLiveScoreboard, type ScoreboardResultHandler } from './useLiveFeed';
import { LIVE_CREDIT, LIVE_SCORES_UNAVAILABLE } from '@/lib/live/scoreboardFetch';
import { WALL_PROMOTION_MIN } from '@/lib/live/wallRank';
import { GameDetail } from './GameDetail';
import { consumeLiveParam } from '@/lib/live/liveDeepLink';
import { cardState, FINAL_UNPUBLISHED_LABEL, gradeText } from '@/lib/live/cardState';
import type { PossessionParams } from '@/lib/live/possession';

export interface LiveTrackedGame {
  game_id: string;
  game_date: string;
  home_team: string;
  away_team: string;
  predicted_margin: number | null;
  predicted_home_win_prob: number | null;
  /** Committed pick, graded on screen once ESPN has the final (front-office#351). */
  predicted_winner?: string | null;
}

export interface LiveTonightProps {
  games: LiveTrackedGame[];
  sigma: number;
  /**
   * Today's games the published data already has as final. Their browser-collected win
   * probability history is dropped (front-office#353); they get no card here.
   */
  published?: readonly PublishedGame[];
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

interface CardProps {
  tracked: LiveTrackedGame;
  live: LiveGame | undefined;
  invalid: boolean;
  feedDown: boolean;
  sigma: number;
  open: boolean;
  onToggle: () => void;
  /** This game's collected win-probability points (the shared sessionStorage store). */
  history: readonly WpPoint[];
}

/** State 3 of front-office#351: ESPN has the final, the published data does not have it yet. */
function FinalUnpublishedCard({
  tracked,
  live,
  open,
  onToggle,
}: {
  tracked: LiveTrackedGame;
  live: LiveGame;
  open: boolean;
  onToggle: () => void;
}) {
  const { grade } = cardState(tracked, live);
  const mark = gradeText(grade);
  return (
    <div
      className="bg-surface-raised border border-slate-800 rounded-xl p-4 text-sm space-y-2"
      data-testid={`live-card-${tracked.game_id}`}
      data-card-phase="final-unpublished"
    >
      <div className="flex items-center justify-between">
        <div className="font-mono text-white">
          <span className="font-bold">{tracked.away_team}</span> {live.away.score} <span className="text-slate-500">@</span>{' '}
          <span className="font-bold">{tracked.home_team}</span> {live.home.score}
        </div>
        <span className="text-xs text-slate-400 font-mono">{live.detail}</span>
      </div>
      <div className="flex flex-wrap items-center gap-1.5 text-[11px] font-mono">
        {mark && (
          <span
            data-testid={`live-card-grade-${tracked.game_id}`}
            className={
              grade === 'correct'
                ? 'px-2 py-0.5 rounded-full bg-emerald-500/10 text-emerald-300 border border-emerald-500/30'
                : 'px-2 py-0.5 rounded-full bg-rose-500/10 text-rose-300 border border-rose-500/30'
            }
          >
            {grade === 'correct' ? '✓' : '✗'} {mark}
            {tracked.predicted_winner ? ` (picked ${tracked.predicted_winner})` : ''}
          </span>
        )}
        <span data-testid={`live-card-unpublished-${tracked.game_id}`} className="text-slate-400">
          {FINAL_UNPUBLISHED_LABEL}
        </span>
      </div>
      {/* The game's detail (box score, flow) stays one click away after the final. */}
      <button type="button" onClick={onToggle} className="text-xs text-accent-400 hover:underline font-mono" aria-expanded={open}>
        {open ? 'Hide game detail' : 'Follow this game'}
      </button>
    </div>
  );
}

function LiveCard({ tracked, live, invalid, feedDown, sigma, open, onToggle, history }: CardProps) {
  const pm = pregameMargin(tracked, sigma);
  const pregameProb = tracked.predicted_home_win_prob;
  if (live && !invalid && cardState(tracked, live).phase === 'final-unpublished') {
    return <FinalUnpublishedCard tracked={tracked} live={live} open={open} onToggle={onToggle} />;
  }
  if (!live || invalid) {
    return (
      <div className="bg-surface-raised border border-slate-800 rounded-xl p-4 text-sm" data-testid={`live-card-${tracked.game_id}`}>
        <div className="font-bold text-white">
          {tracked.away_team} @ {tracked.home_team}
        </div>
        <div className="text-slate-400 text-xs mt-1 flex items-center gap-1.5">
          <AlertTriangle className="w-3.5 h-3.5" />
          {invalid || feedDown ? 'Live data unavailable' : 'Waiting for the live feed'}
        </div>
      </div>
    );
  }

  const lead = live.home.score - live.away.score;
  // The shared model's number, or null when an input is missing: then no figure at all.
  const wp = cardHomeWp(tracked, live, sigma);
  const upset = upsetStatus(pregameProb, live.state, wp, lead);
  const clutch = isClutch(live.state, live.period, live.clockSec, lead);
  const mvr = live.state === 'in' ? modelVsReality(lead, pm ? pm.margin : null, sigma, elapsedFraction(live.period, live.clockSec)) : null;
  const excitement = wp != null ? computeExcitementIndex(excitementInput(history)) : null;
  const underdogAbbr = upset.underdog === 'home' ? tracked.home_team : upset.underdog === 'away' ? tracked.away_team : null;

  return (
    <div
      className="bg-surface-raised border border-slate-800 rounded-xl p-4 text-sm space-y-2"
      data-testid={`live-card-${tracked.game_id}`}
      data-card-phase={live.state === 'in' ? 'live' : 'scheduled'}
    >
      <div className="flex items-center justify-between">
        <div className="font-mono text-white">
          <span className="font-bold">{tracked.away_team}</span> {live.away.score} <span className="text-slate-500">@</span>{' '}
          <span className="font-bold">{tracked.home_team}</span> {live.home.score}
        </div>
        <span className="text-xs text-slate-400 font-mono">{live.detail}</span>
      </div>

      {wp == null ? (
        <div data-testid={`live-card-no-wp-${tracked.game_id}`} className="text-slate-400 text-xs flex items-center gap-1.5">
          <AlertTriangle className="w-3.5 h-3.5" aria-hidden="true" />
          {pm ? 'No live win probability for this game right now' : 'No pre-game projection to start from'}
        </div>
      ) : (
        <div data-testid={`live-card-wp-${tracked.game_id}`}>
          <div className="flex justify-between text-xs font-mono text-slate-400">
            <span>
              {tracked.away_team} {pct(1 - wp)}
            </span>
            <span>Live win probability</span>
            <span>
              {tracked.home_team} {pct(wp)}
            </span>
          </div>
          <div className="h-2 rounded-full bg-slate-700 overflow-hidden flex mt-1" role="img" aria-label={`${tracked.home_team} win probability ${pct(wp)}`}>
            <div className="bg-slate-400" style={{ width: `${(1 - wp) * 100}%` }} />
            <div className="bg-orange-400" style={{ width: `${wp * 100}%` }} />
          </div>
          <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 mt-1">
            {pregameProb != null && pm ? (
              <span className="text-[11px] text-slate-500 font-mono">
                Pre-game: {tracked.home_team} {pct(pregameProb)} (projected margin {signed(pm.margin)})
              </span>
            ) : (
              <span />
            )}
            <LiveWpMethodLink testId={`live-card-wp-method-${tracked.game_id}`} />
          </div>
          {live.state === 'in' && (
            <div className="mt-1.5" data-testid={`live-card-spark-${tracked.game_id}`}>
              <WpSparkline points={history} teamLabel={tracked.home_team} />
            </div>
          )}
        </div>
      )}

      <div className="flex flex-wrap gap-1.5 text-[11px] font-mono">
        {upset.final && underdogAbbr && upset.underdogPregameProb != null && (
          <span className="px-2 py-0.5 rounded-full bg-rose-500/10 text-rose-300 border border-rose-500/30">
            Upset: {underdogAbbr} won at {pct(upset.underdogPregameProb)} pre-game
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
const NO_PUBLISHED: readonly PublishedGame[] = [];

export function LiveTonight({
  games,
  sigma,
  published = NO_PUBLISHED,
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
  // One sparkline point per poll result, the same number the card shows (front-office#353).
  const todayRef = useRef(today);
  todayRef.current = today;
  const onPoll = useCallback<ScoreboardResultHandler>(
    (polled, at) => {
      for (const g of todayRef.current) {
        const live = polled[g.game_id];
        if (live && live.state === 'in') recordPoll(g.game_id, cardHomeWp(g, live, sigma), at);
      }
    },
    [sigma],
  );
  const feed = useLiveScoreboard(ids, true, 'card', onPoll);
  // A game the published data has as final keeps no history.
  useEffect(() => dropPublishedFinals(published, feed.games), [published, feed.games]);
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

  if (today.length === 0) return null;
  const anyLive = Object.values(feed.games).some((g) => g.state === 'in');
  // Promotion only (#395): on a heavy slate, point the reader at the ranked wall. This panel
  // is otherwise unchanged, and nothing here is ever hidden because the wall exists.
  const liveCount = Object.values(feed.games).filter((g) => g.state === 'in').length;
  const openGame = today.find((g) => g.game_id === openId) ?? null;
  const openLive = openGame ? feed.games[openGame.game_id] : undefined;
  const openPm = openGame ? pregameMargin(openGame, sigma) : null;
  const historyFor = (id: string): readonly WpPoint[] => (clientNow ? wpHistoryFor(id) : []);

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
        <span data-testid="live-credit" className="text-[11px] text-slate-500">{LIVE_CREDIT}</span>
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
            history={historyFor(g.game_id)}
          />
        ))}
      </div>
      {openGame && openLive && openLive.state !== 'pre' && (
        <GameDetail
          key={openGame.game_id}
          gameId={openGame.game_id}
          live={openLive}
          homeAbbr={openGame.home_team}
          awayAbbr={openGame.away_team}
          margin={openPm ? openPm.margin : null}
          sigma={sigma}
          possession={possession}
          playerValues={playerValues}
          season={season}
        />
      )}
    </section>
  );
}
