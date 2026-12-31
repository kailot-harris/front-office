'use client';

/**
 * "Live today" panel: the NFL in-game companion (beta).
 * Renders only when one of the page's games is scheduled for today (ET).
 * Cards are keyed by the model's game_id; the ESPN feed is read by event_id.
 *
 * A game's live detail (Game flow, Box score, Team stats, Drives, Key moments, Hot & cold)
 * opens in the shared detail panel, never inline (front-office#283, decision 6). On
 * /matchups the page's MatchupsDetailProvider owns the panel: this component opens games
 * through it and publishes the open game's live view, which MatchupsClient shows in the
 * panel. Rendered on its own (no provider) it opens its own panel with the live view.
 */
import { MethodologyLink } from '@/components/MethodologyNotes';
import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Activity, AlertTriangle, Flame, Radio } from 'lucide-react';
import { scoreboardDates, type LiveGame } from '@/lib/live/espnAdapter';
import { elapsedFraction, isClutch, modelVsReality, pregameMargin, upsetStatus } from '@/components/fo-shared/live/wp/nflLiveWp';
import { situationHomeWp, type LiveWpModel } from '@/components/fo-shared/live/wp/nflSituationWp';
import { appendPoint, dropGame, readHistory } from '@/components/fo-shared/live/wpHistory';
import { WpSparkline } from '@/components/fo-shared/WpSparkline';
import { HowComputedLink } from './HowComputedLink';
import { activeShiftPts, adjustPregameMargin, type LiveQbRosters } from '@/lib/live/qbChange';
import { useLiveScoreboard } from './useLiveFeed';
import { LIVE_CREDIT, LIVE_SCORES_UNAVAILABLE } from '@/lib/live/scoreboardFetch';
import { GameDetail, type GameDetailProps } from './GameDetail';
import { DetailPanel, useDetailQuery } from '@/components/fo-shared/DetailPanel';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { useMatchupsDetail, useNormaliseLiveParam } from './LivePanelContext';
import type { SeasonLine } from '@/lib/live/hotCold';
import { computeAccountability, type AccountabilityGameInput } from '@/lib/live/accountability';
import { LiveWallBanner } from './LiveWallPromo';
import { cardState, FINAL_UNPUBLISHED_LABEL, gradeText } from '@/lib/live/cardState';
import {
  hidesLiveNumber,
  NEUTRAL_SITE_LABEL,
  PLAYOFF_FINAL_UNPUBLISHED_LABEL,
  PLAYOFF_OT_TEXT,
  PLAYOFF_REG_NOTE,
  type PlayoffInfo,
} from '@/lib/live/playoffGames';

export interface LiveTrackedGame {
  game_id: string;
  /** ESPN event id, from the schedule crosswalk. */
  event_id: string;
  game_date: string;
  home_team: string;
  away_team: string;
  predicted_margin: number | null;
  predicted_home_win_prob: number | null;
  /** Committed pick (from the committed projected_margin), graded on screen once ESPN has the final (front-office#351). */
  predicted_winner?: string | null;
  /** True once the published data has the result; that data then takes over (front-office#351). */
  is_completed?: boolean;
  /** Set for a playoff game (from postseason.json); regular-season games never carry it (NFL_analytics#516). */
  playoff?: PlayoffInfo;
}

export interface LiveTodayProps {
  games: LiveTrackedGame[];
  sigma: number;
  /** Situation-aware model from live_wp_model.json; used only when its status is "shipped". */
  wpModel?: LiveWpModel | null;
  /** live_qb_rosters.json: QB-change badge in the followed game's detail, and the fitted margin shift for that game. */
  qbRosters?: LiveQbRosters | null;
  /** live_accountability.json: logged, completed games for the public accountability bar (#306). */
  accountabilityGames?: readonly AccountabilityGameInput[];
  /** Start date for logged accountability (config.R LIVE_ACCOUNTABILITY_START_DATE, via live_params.json). */
  accountabilityStartDate?: string;
  /** live_season_lines.json keyed by ESPN athlete id: the season norm the Hot & cold tab compares with (#307). */
  seasonLines?: Readonly<Record<string, SeasonLine>> | null;
  /** Test hook: the clock used to decide which games are "today". */
  now?: Date;
}

/** The sport key the browser-collected sparkline history is stored under (front-office#353). */
export const WP_HISTORY_SPORT = 'nfl';

/**
 * Live home win probability: the situation model when shipped and the feed has the full situation, else the
 * score-and-clock formula (both from the shared model, front-office#352). Null when an input is missing: the
 * card then shows no figure.
 */
function liveWp(live: LiveGame, margin: number, sigma: number, model: LiveWpModel | null): number | null {
  const s = live.situation;
  return situationHomeWp(
    {
      lead: live.home.score - live.away.score,
      period: live.period,
      clockSec: live.clockSec,
      pregameMargin: margin,
      poss: s?.possSide ?? null,
      down: s?.down ?? null,
      ydsToGo: s?.distance ?? null,
      yardline100: s?.yardline100 ?? null,
      homeTimeouts: s?.homeTimeouts ?? null,
      awayTimeouts: s?.awayTimeouts ?? null,
    },
    model,
    { phase: live.state, sigma },
  );
}

const pct = (p: number) => `${Math.round(p * 100)}%`;
const signed = (x: number) => (x > 0 ? `+${x.toFixed(1)}` : x.toFixed(1));

interface CardProps {
  tracked: LiveTrackedGame;
  live: LiveGame | undefined;
  invalid: boolean;
  feedDown: boolean;
  sigma: number;
  model: LiveWpModel | null;
  open: boolean;
  onToggle: () => void;
  /** Active in-game QB change for this game (followed game only) and the shift to apply; null when none. */
  qbShift: QbShift | null;
}

interface QbShift {
  home: boolean;
  away: boolean;
  pts: number;
}

/** Pre-game margin fed to the live number: the projected margin, moved by the fitted QB-change shift when one is active. */
function liveMargin(margin: number, qb: QbShift | null): number {
  return qb && (qb.home || qb.away) ? adjustPregameMargin(margin, qb.home, qb.away, qb.pts) : margin;
}

/** The probability a card shows for one game (null: no figure), the same number its sparkline records. */
function cardWp(tracked: LiveTrackedGame, live: LiveGame, sigma: number, model: LiveWpModel | null, qb: QbShift | null): number | null {
  if (hidesLiveNumber(tracked.playoff, live.period)) return null;
  const pm = pregameMargin(tracked, sigma);
  return pm ? liveWp(live, liveMargin(pm.margin, qb), sigma, model) : null;
}

/** The round a playoff game belongs to; nothing for a regular-season game. */
function RoundLine({ playoff }: { playoff?: PlayoffInfo }) {
  if (!playoff) return null;
  return (
    <div className="font-mono text-[11px] font-semibold text-slate-300">
      {playoff.roundLabel}
      {playoff.neutralSite && <span className="font-normal text-slate-400"> · {NEUTRAL_SITE_LABEL}</span>}
    </div>
  );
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
      <RoundLine playoff={tracked.playoff} />
      <div className="flex items-center justify-between">
        <div className="font-mono text-white">
          <TeamLink team={tracked.away_team} className="font-bold inline-block min-h-6 min-w-6 leading-6 text-center">{tracked.away_team}</TeamLink> {live.away.score}{' '}
          <span className="text-slate-500">@</span>{' '}
          <TeamLink team={tracked.home_team} className="font-bold inline-block min-h-6 min-w-6 leading-6 text-center">{tracked.home_team}</TeamLink> {live.home.score}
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
          {tracked.playoff ? PLAYOFF_FINAL_UNPUBLISHED_LABEL : FINAL_UNPUBLISHED_LABEL}
        </span>
      </div>
      {/* The game's detail (box score, flow) stays one click away after the final. */}
      <button
        type="button"
        onClick={onToggle}
        className="text-xs text-accent-400 hover:underline font-mono"
        aria-haspopup="dialog"
        aria-expanded={open}
        data-testid={`live-follow-${tracked.game_id}`}
      >
        {open ? 'Hide game detail' : 'Follow this game'}
      </button>
    </div>
  );
}

function LiveCard({ tracked, live, invalid, feedDown, sigma, model, open, onToggle, qbShift }: CardProps) {
  const pm = pregameMargin(tracked, sigma);
  const pregameProb = tracked.predicted_home_win_prob;
  if (live && !invalid && cardState(tracked, live).phase === 'final-unpublished') {
    return <FinalUnpublishedCard tracked={tracked} live={live} open={open} onToggle={onToggle} />;
  }
  if (!live || invalid || !pm) {
    return (
      <div className="bg-surface-raised border border-slate-800 rounded-xl p-4 text-sm" data-testid={`live-card-${tracked.game_id}`}>
        <RoundLine playoff={tracked.playoff} />
        <div className="font-bold text-white">
          {/* 24x24 minimum tap size (WCAG 2.5.8) for short codes like "NE"; tests/e2e/mobile.spec.ts */}
          <TeamLink team={tracked.away_team} className="inline-flex min-h-6 min-w-6 items-center justify-center">{tracked.away_team}</TeamLink> @ <TeamLink team={tracked.home_team} className="inline-flex min-h-6 min-w-6 items-center justify-center">{tracked.home_team}</TeamLink>
        </div>
        {/* A playoff game with no forecast still has a score and a clock. */}
        {tracked.playoff && live && !invalid && live.state !== 'pre' && (
          <div className="mt-1 font-mono text-xs text-slate-200">
            {live.away.score} <span className="text-slate-500">@</span> {live.home.score} <span className="text-slate-400">{live.detail}</span>
          </div>
        )}
        <div className="text-slate-400 text-xs mt-1 flex items-center gap-1.5">
          <AlertTriangle className="w-3.5 h-3.5" />
          {invalid || feedDown ? 'Live data unavailable' : !pm ? 'No pre-game projection to start from' : 'Waiting for the live feed'}
        </div>
      </div>
    );
  }

  const lead = live.home.score - live.away.score;
  const wp = cardWp(tracked, live, sigma, model, qbShift);
  const { playoff } = tracked;
  const noOvertimeNumber = hidesLiveNumber(playoff, live.period);
  const phase = cardState(tracked, live).phase;
  const qbNote = !noOvertimeNumber && qbShift && (qbShift.home || qbShift.away) ? [qbShift.away && tracked.away_team, qbShift.home && tracked.home_team].filter(Boolean).join(' and ') : null;
  const upset = upsetStatus(pregameProb, live.state, wp, lead);
  const clutch = isClutch(live.state, live.period, live.clockSec, lead);
  const mvr = live.state === 'in' && !noOvertimeNumber ? modelVsReality(lead, pm.margin, sigma, elapsedFraction(live.period, live.clockSec)) : null;
  const underdogAbbr = upset.underdog === 'home' ? tracked.home_team : upset.underdog === 'away' ? tracked.away_team : null;


  return (
    <div
      className="bg-surface-raised border border-slate-800 rounded-xl p-4 text-sm space-y-2"
      data-testid={`live-card-${tracked.game_id}`}
      data-card-phase={phase}
    >
      <RoundLine playoff={playoff} />
      <div className="flex items-center justify-between">
        <div className="font-mono text-white">
          <TeamLink team={tracked.away_team} className="font-bold inline-block min-h-6 min-w-6 leading-6 text-center">
            {tracked.away_team}
          </TeamLink>{' '}
          {live.away.score} <span className="text-slate-500">@</span>{' '}
          <TeamLink team={tracked.home_team} className="font-bold inline-block min-h-6 min-w-6 leading-6 text-center">
            {tracked.home_team}
          </TeamLink>{' '}
          {live.home.score}
        </div>
        <span className="text-xs text-slate-400 font-mono">{live.detail}</span>
      </div>
      {live.situation && (live.situation.downDistance || live.situation.ballOn) && (
        <div className="text-[11px] text-slate-400 font-mono" data-testid={`live-situation-${tracked.game_id}`}>
          {live.situation.possession === live.home.espnId ? tracked.home_team : live.situation.possession === live.away.espnId ? tracked.away_team : ''}
          {live.situation.downDistance ? ` ${live.situation.downDistance}` : ''}
          {live.situation.ballOn ? ` at ${live.situation.ballOn}` : ''}
          {live.situation.redZone && <span className="ml-1.5 text-rose-300">Red zone</span>}
        </div>
      )}

      <div>
        {noOvertimeNumber ? (
          // The rule, not a missing input. After the final there is no live number to explain.
          live.state === 'in' && (
            <p className="text-xs text-slate-400" data-testid={`live-playoff-ot-${tracked.game_id}`}>
              {PLAYOFF_OT_TEXT}
            </p>
          )
        ) : wp == null ? (
          // No-made-up-numbers rule (front-office#352): an input the model needs is missing, so no figure.
          <div className="text-xs text-slate-400 font-mono flex items-center gap-1.5" data-testid={`live-wp-missing-${tracked.game_id}`}>
            <AlertTriangle className="w-3.5 h-3.5" aria-hidden="true" />
            Live win probability not available: an input the model needs is missing
          </div>
        ) : (
          <div data-testid={`live-wp-${tracked.game_id}`}>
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
              <div className="bg-emerald-400" style={{ width: `${wp * 100}%` }} />
            </div>
            <div className="mt-1 flex flex-wrap items-center justify-between gap-2">
              {/* #353: the line the browser collected from its own polls (one point per poll, last 10 min). */}
              {phase === 'live' && <WpSparkline points={readHistory(WP_HISTORY_SPORT, tracked.game_id)} teamLabel={tracked.home_team} />}
              <HowComputedLink testId={`live-wp-how-${tracked.game_id}`} />
            </div>
          </div>
        )}
        {playoff && live.state === 'in' && wp != null && (
          <p className="text-[11px] text-slate-400 mt-1" data-testid={`live-playoff-note-${tracked.game_id}`}>
            {PLAYOFF_REG_NOTE}
          </p>
        )}
        {pregameProb != null && (
          <div className="text-[11px] text-slate-500 font-mono mt-1">
            Pre-game: {tracked.home_team} {pct(pregameProb)}
            {/* A playoff forecast publishes a probability only; its margin here is derived, so it is not shown. */}
            {!playoff && ` (projected margin ${signed(pm.margin)})`}
          </div>
        )}
        {qbNote && (
          <div className="text-[11px] text-sky-300 font-mono mt-1" data-testid={`qb-shift-${tracked.game_id}`}>
            Live number adjusted for a QB change ({qbNote})
          </div>
        )}
      </div>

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
      </div>

      {live.state !== 'pre' && (
        <button
          type="button"
          onClick={onToggle}
          className="text-xs text-accent-400 hover:underline font-mono"
          aria-haspopup="dialog"
          aria-expanded={open}
          data-testid={`live-follow-${tracked.game_id}`}
        >
          {open ? 'Hide game detail' : 'Follow this game'}
        </button>
      )}
    </div>
  );
}

export function LiveToday({
  games,
  sigma,
  wpModel,
  qbRosters = null,
  seasonLines = null,
  accountabilityGames = [],
  accountabilityStartDate = '',
  now,
}: LiveTodayProps) {
  const model = wpModel && wpModel.status === 'shipped' ? wpModel : null;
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
  const ids = useMemo(() => today.map((g) => g.event_id), [today]);
  // The model's own record since the start date, computed from the logged rows only. It does not
  // depend on the live feed, so it is stable while scores move.
  const accountability = useMemo(
    () => computeAccountability(accountabilityGames, accountabilityStartDate),
    [accountabilityGames, accountabilityStartDate],
  );
  const feed = useLiveScoreboard(ids);

  // The open game is the panel's (?game=<id>). ?live=<id> deep links (the landing page's
  // "Game flow" link, the live wall's tiles) are rewritten to ?game=<id> before the query
  // is read, so they open the same panel. On /matchups the provider does both; on its own
  // this component keeps its own query (the rewrite must be declared before it).
  const shared = useMatchupsDetail();
  useNormaliseLiveParam();
  const ownDetail = useDetailQuery();
  const detail = shared?.detail ?? ownDetail;
  const openId = detail.target?.kind === 'game' ? detail.target.id : null;
  // QB-change flags reported by the followed game's detail (the only game whose plays are read).
  const shiftPts = activeShiftPts(qbRosters);
  const [qbFlags, setQbFlags] = useState<{ gameId: string; home: boolean; away: boolean } | null>(null);
  const onQbChange = useCallback(
    (flags: { home: boolean; away: boolean }) => setQbFlags(openId ? { gameId: openId, ...flags } : null),
    [openId],
  );
  const qbShiftFor = (gameId: string): QbShift | null =>
    shiftPts !== 0 && qbFlags && qbFlags.gameId === gameId && gameId === openId ? { home: qbFlags.home, away: qbFlags.away, pts: shiftPts } : null;

  // Sparkline history (front-office#353): one point per scoreboard poll result, the number the card shows,
  // kept in sessionStorage by the shared store (so it survives moving around the site). No extra requests.
  // A game the published data has finished is dropped. The bump re-renders the cards with the new points.
  const [, setHistoryVersion] = useState(0);
  const pollPoint = useRef<(g: LiveTrackedGame, live: LiveGame) => number | null>(() => null);
  pollPoint.current = (g, live) => cardWp(g, live, sigma, model, qbShiftFor(g.game_id));
  const todayRef = useRef(today);
  todayRef.current = today;
  useEffect(() => {
    for (const g of today) if (cardState(g, null).phase === 'published') dropGame(WP_HISTORY_SPORT, g.game_id);
  }, [today]);
  useEffect(() => {
    if (feed.status !== 'ok' || feed.updatedAt == null) return;
    let added = false;
    for (const g of todayRef.current) {
      const live = feed.games[g.event_id];
      const phase = cardState(g, live).phase;
      if (phase === 'published') {
        dropGame(WP_HISTORY_SPORT, g.game_id);
        continue;
      }
      if (!live || phase !== 'live' || feed.invalid.includes(g.event_id)) continue;
      const wp = pollPoint.current(g, live);
      if (wp == null) continue;
      appendPoint(WP_HISTORY_SPORT, g.game_id, { t: feed.updatedAt, wp });
      added = true;
    }
    if (added) setHistoryVersion((v) => v + 1);
  }, [feed]);

  // The live view of the open game. Rule: the game is on today's slate, the ESPN scoreboard
  // feed has it, it has a pre-game projection, and it has kicked off (in progress, or
  // finished today). Then the panel shows the live tabs; otherwise the archived ones.
  const openGame = today.find((g) => g.game_id === openId) ?? null;
  const openLive = openGame ? feed.games[openGame.event_id] : undefined;
  const openMargin = openGame ? pregameMargin(openGame, sigma)?.margin ?? null : null;
  const liveDetail: GameDetailProps | null = useMemo(
    () =>
      openGame && openLive && openMargin != null && openLive.state !== 'pre'
        ? {
            gameId: openGame.game_id,
            live: openLive,
            homeAbbr: openGame.home_team,
            awayAbbr: openGame.away_team,
            margin: openMargin,
            sigma,
            situationModel: model != null,
            wpModel: model,
            qbRosters,
            seasonLines,
            onQbChange,
            playoff: openGame.playoff,
          }
        : null,
    [openGame, openLive, openMargin, sigma, model, qbRosters, seasonLines, onQbChange],
  );
  const setSharedLive = shared?.setLiveDetail;
  useEffect(() => {
    if (!setSharedLive) return undefined;
    setSharedLive(liveDetail);
    return () => setSharedLive(null);
  }, [setSharedLive, liveDetail]);

  const openFromTile = (gameId: string) => {
    if (openId === gameId) detail.close();
    else detail.open({ kind: 'game', id: gameId });
  };

  // Without the page's provider there is no MatchupsClient panel, so this component shows
  // the live view in a panel of its own.
  const ownPanel = shared ? null : (
    <div className="contents">
      <DetailPanel
        target={liveDetail ? { kind: 'game', id: liveDetail.gameId } : null}
        title={liveDetail ? `${liveDetail.awayAbbr} @ ${liveDetail.homeAbbr}` : ''}
        onClose={detail.close}
      >
        {liveDetail && (
          <div className="fo-game-panel" data-testid="game-panel" data-live="">
            <GameDetail key={liveDetail.gameId} {...liveDetail} variant="panel" />
          </div>
        )}
      </DetailPanel>
    </div>
  );

  if (today.length === 0) return null;
  const liveNow = Object.values(feed.games).filter((g) => g.state === 'in');
  const anyLive = liveNow.length > 0;

  return (
    <section className="space-y-3" aria-labelledby="live-today-heading">
      <div className="flex flex-wrap items-center gap-2">
        <h2 id="live-today-heading" className="text-lg font-black text-white flex items-center gap-2">
          {anyLive ? <Radio className="w-4 h-4 text-rose-400" /> : <Activity className="w-4 h-4 text-emerald-400" />}
          Live today
        </h2>
        <span className="text-[11px] font-mono uppercase px-2 py-0.5 rounded-full bg-amber-500/10 text-amber-300 border border-amber-500/30">
          {model ? 'Beta: situation-aware; in-game injuries not counted' : 'Beta: in-game injuries not counted'}
        </span>
        {feed.status === 'unavailable' && <span data-testid="live-scores-unavailable" className="text-xs text-slate-400 font-mono">{LIVE_SCORES_UNAVAILABLE}</span>}
        <span data-testid="live-credit" className="text-[11px] text-slate-500">{LIVE_CREDIT}</span>
      </div>
      <p className="text-xs text-slate-400 max-w-3xl" data-testid="live-wp-caption">
        {model
          ? 'Live chances update with the score, possession and clock.'
          : 'Live chances update with the score and clock.'}
        {shiftPts !== 0 && ' In the game you follow, when a backup quarterback takes over, the live number also moves by the shift fitted on past quarterback changes.'}{' '}
        <MethodologyLink href="/matchups/methodology/#live" />
      </p>
      {/* #305: promotion for the Live wall, which ranks every game in progress in one grid. */}
      <LiveWallBanner liveCount={liveNow.length} />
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
            live={feed.games[g.event_id]}
            invalid={feed.invalid.includes(g.event_id)}
            feedDown={feed.status === 'unavailable'}
            sigma={sigma}
            model={model}
            open={openId === g.game_id}
            onToggle={() => openFromTile(g.game_id)}
            qbShift={qbShiftFor(g.game_id)}
          />
        ))}
      </div>
      {ownPanel}
    </section>
  );
}
