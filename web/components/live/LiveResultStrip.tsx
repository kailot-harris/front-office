'use client';

/**
 * Live and not-yet-published finals for today's MLB games (front-office#351), for the Matchups
 * page's Today strip, the game panel and the team page schedule. One ESPN scoreboard poll on the
 * shared budget covers every game passed in. Ported from WNBA_analytics#337. A live game whose
 * caller passes its committed pre-game probability also shows MLB's own live win probability
 * (front-office#434, lib/live/liveWpModel.ts) and the line the browser collected from its own
 * polls (shared WpSparkline, front-office#353).
 *
 * Callers pass only games the committed data has not finished: once matchups/week-NN.json has
 * the result the game drops out and the published final takes over completely. Scheduled games
 * show nothing unless `showScheduled` is set (the Today strip), and then only the published
 * matchup. Never shows a number that is not from ESPN or the committed files, and never touches
 * season totals: those change only through the published data.
 */
import React, { useEffect, useMemo, useRef, useState } from 'react';
import { WpSparkline } from '@/components/fo-shared/WpSparkline';
import { appendPoint, dropGame, readHistory } from '@/components/fo-shared/live/wpHistory';
import { cardHomeWp, LIVE_WP_MISSING, useLiveWpModel, type MlbWpModel } from '@/lib/live/liveWpModel';
import { basesLabel, inningLabel, isoDate, outsLabel, scoreboardDates, type LiveGame } from '@/lib/live/espnAdapter';
import { cardState, FINAL_UNPUBLISHED_LABEL, gradeText, isVoidStatus, type CardState } from '@/lib/live/cardState';
import { LIVE_CREDIT, LIVE_DATA_UNAVAILABLE } from '@/lib/live/scoreboardFetch';
import { useLiveScoreboard } from './useLiveScoreboard';

export interface LiveResultGame {
  /** game_pk, as a string. */
  game_id: string;
  game_date: string;
  home_team: string;
  away_team: string;
  /** The committed pick to grade, from committedPick(); null = no mark. */
  predicted_winner: string | null;
  /** Raw MLB status from the committed row; a postponed or cancelled game is not tracked. */
  status_detail?: string | null;
  /**
   * Committed pre-game home probability for the live win probability (front-office#434);
   * null shows "not available", undefined shows no win probability at all.
   */
  pregame_home_wp?: number | null;
  /** Postseason game: extra innings start with the bases empty. */
  postseason?: boolean;
}

/** sessionStorage key prefix for the sparkline points (shared wpHistory). */
export const WP_HISTORY_SPORT = 'mlb';
const pct = (p: number) => `${Math.round(p * 100)}%`;

export interface LiveResultStripProps {
  games: readonly LiveResultGame[];
  testId?: string;
  /** Also list today's games that have not started (published matchup only). */
  showScheduled?: boolean;
  /** Optional heading shown above the rows. */
  title?: string;
}

/** Inning and half, outs and runners, for a live game; ESPN's own status when it gives no half. */
function liveState(live: LiveGame): string[] {
  const inning = inningLabel(live);
  const parts = [inning ?? live.detail];
  const outs = outsLabel(live.outs);
  if (outs) parts.push(outs);
  const bases = basesLabel(live.bases);
  if (bases) parts.push(bases);
  // A delay or other non-routine status ESPN reports alongside the inning.
  if (inning && live.statusName !== 'STATUS_IN_PROGRESS' && live.statusDescription && live.statusDescription !== 'In Progress') {
    parts.push(live.statusDescription);
  }
  return parts.filter((p) => p.length > 0);
}

function LiveWp({ g, wp, testId }: { g: LiveResultGame; wp: number | null; testId: string }) {
  if (wp == null) {
    return (
      <span className="basis-full text-slate-400 font-sans" data-testid={`${testId}-wp-missing`}>
        {LIVE_WP_MISSING}
      </span>
    );
  }
  return (
    <span className="basis-full flex flex-wrap items-center gap-x-2 gap-y-1" data-testid={`${testId}-wp`}>
      <span className="text-slate-300">
        Live win probability: {g.home_team} {pct(wp)}, {g.away_team} {pct(1 - wp)}
      </span>
      <WpSparkline points={readHistory(WP_HISTORY_SPORT, g.game_id)} teamLabel={g.home_team} />
    </span>
  );
}

function Row({ g, live, state, testId, wp }: { g: LiveResultGame; live: LiveGame | null; state: CardState; testId: string; wp?: number | null }) {
  const mark = gradeText(state.grade);
  const showScore = live && (state.phase === 'live' || state.phase === 'final-unpublished');
  return (
    <li
      data-testid={`${testId}-game`}
      data-game-id={g.game_id}
      data-card-phase={state.phase}
      className="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs font-mono text-slate-200"
    >
      {!showScore ? (
        <>
          <span>
            {g.away_team} @ {g.home_team}
          </span>
          <span className="text-slate-400 font-sans">Scheduled</span>
        </>
      ) : (
        <>
          <span className="font-bold text-white">
            {g.away_team} {live.away.score} @ {g.home_team} {live.home.score}
          </span>
          {state.phase === 'live' ? (
            <span className="text-slate-400" data-testid={`${testId}-state`}>
              {liveState(live).join(' · ')}
            </span>
          ) : (
            <span className="text-slate-400">{live.detail || 'Final'}</span>
          )}
        </>
      )}
      {state.phase === 'live' && wp !== undefined && <LiveWp g={g} wp={wp} testId={testId} />}
      {state.phase === 'live' && live?.lastPlay && (
        <span className="basis-full text-slate-400 font-sans" data-testid={`${testId}-last-play`}>
          Last play: {live.lastPlay}
        </span>
      )}
      {state.phase === 'final-unpublished' && (
        <>
          {mark && (
            <span
              data-testid={`${testId}-grade`}
              className={state.grade === 'correct' ? 'text-emerald-400 font-bold' : 'text-amber-400 font-bold'}
            >
              <span aria-hidden="true">{state.grade === 'correct' ? '✓' : '✗'}</span> {mark} (picked {g.predicted_winner})
            </span>
          )}
          <span data-testid={`${testId}-unpublished`} className="text-slate-400 font-sans">
            {FINAL_UNPUBLISHED_LABEL}
          </span>
        </>
      )}
    </li>
  );
}

export function LiveResultStrip({ games, testId = 'live-result-strip', showScheduled = false, title }: LiveResultStripProps) {
  // Today is decided after mount (the page is prerendered on the build date).
  const [now, setNow] = useState<Date | null>(null);
  useEffect(() => setNow(new Date()), []);
  const today = useMemo(() => {
    if (!now) return [];
    const dates = new Set(scoreboardDates(now).map(isoDate));
    return games.filter((g) => dates.has(g.game_date) && !isVoidStatus(g.status_detail));
  }, [games, now]);
  const feed = useLiveScoreboard(today, today.length > 0);
  const anyLiveWithPregame =
    feed.status === 'ok' && today.some((g) => g.pregame_home_wp !== undefined && feed.games[g.game_id]?.state === 'in');
  const wpModel = useLiveWpModel(anyLiveWithPregame);
  const model: MlbWpModel | null = wpModel.status === 'ready' ? wpModel.model : null;
  const wpFor = (g: LiveResultGame, live: LiveGame | null, phase: CardState['phase']): number | null | undefined => {
    if (g.pregame_home_wp === undefined || phase !== 'live' || !live) return undefined;
    if (wpModel.status === 'unavailable') return null;
    if (!model) return undefined;
    return cardHomeWp(model, live, g.pregame_home_wp, g.postseason ?? false);
  };

  // Sparkline points: one per scoreboard poll, the number the card shows (front-office#353).
  const [, setHistoryVersion] = useState(0);
  const wpForRef = useRef(wpFor);
  wpForRef.current = wpFor;
  const todayRef = useRef(today);
  todayRef.current = today;
  useEffect(() => {
    if (feed.status !== 'ok' || feed.updatedAt == null) return;
    let added = false;
    for (const g of todayRef.current) {
      const live = feed.games[g.game_id] ?? null;
      const phase = cardState({ ...g, is_completed: false }, live).phase;
      if (phase !== 'live') {
        if (phase === 'final-unpublished') dropGame(WP_HISTORY_SPORT, g.game_id);
        continue;
      }
      const wp = wpForRef.current(g, live, phase);
      if (wp == null) continue;
      appendPoint(WP_HISTORY_SPORT, g.game_id, { t: feed.updatedAt, wp });
      added = true;
    }
    if (added) setHistoryVersion((v) => v + 1);
  }, [feed, model]);

  if (today.length === 0) return null;
  if (feed.status === 'unavailable') {
    return (
      <p className="text-xs text-slate-400" data-testid={`${testId}-unavailable`}>
        {LIVE_DATA_UNAVAILABLE}
      </p>
    );
  }
  const rows = today
    .map((g) => {
      const live = feed.games[g.game_id] ?? null;
      return { g, live, state: cardState({ ...g, is_completed: false }, live) };
    })
    .filter((r) => showScheduled || r.state.phase !== 'scheduled');
  if (rows.length === 0) return null;
  const anyLive = rows.some((r) => r.live && r.state.phase !== 'scheduled');

  return (
    <section
      className="space-y-1.5 bg-surface-raised/70 border border-slate-800 rounded-xl px-4 py-3"
      data-testid={testId}
      aria-label={title ?? 'Live scores'}
    >
      {title ? <h2 className="text-xs font-semibold uppercase tracking-wide text-slate-400">{title}</h2> : null}
      <ul className="space-y-1.5" aria-live="polite">
        {rows.map(({ g, live, state }) => (
          <Row key={g.game_id} g={g} live={live} state={state} testId={testId} wp={wpFor(g, live, state.phase)} />
        ))}
      </ul>
      {anyLive ? (
        <p className="text-[11px] text-slate-400" data-testid="live-credit">
          {LIVE_CREDIT}
        </p>
      ) : null}
    </section>
  );
}
