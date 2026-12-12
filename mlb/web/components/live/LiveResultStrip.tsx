'use client';

/**
 * Live and not-yet-published finals for today's MLB games (front-office#351), for the Matchups
 * page's Today strip, the game panel and the team page schedule. One ESPN scoreboard poll on the
 * shared budget covers every game passed in. Ported from WNBA_analytics#337; MLB has no live
 * model, so the cards are scoreboard-only (no win probability).
 *
 * Callers pass only games the committed data has not finished: once matchups/week-NN.json has
 * the result the game drops out and the published final takes over completely. Scheduled games
 * show nothing unless `showScheduled` is set (the Today strip), and then only the published
 * matchup. Never shows a number that is not from ESPN or the committed files, and never touches
 * season totals: those change only through the published data.
 */
import React, { useEffect, useMemo, useState } from 'react';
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
}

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

function Row({ g, live, state, testId }: { g: LiveResultGame; live: LiveGame | null; state: CardState; testId: string }) {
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
          <Row key={g.game_id} g={g} live={live} state={state} testId={testId} />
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
