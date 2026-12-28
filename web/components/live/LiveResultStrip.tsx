'use client';

/**
 * Live and not-yet-published finals for today's games (front-office#351), for the matchups page,
 * the game panel and the team page schedule. One ESPN scoreboard poll on the shared budget covers
 * every game passed in.
 *
 * Callers pass only games the committed data has not finished: once matchups_slates.json has the
 * result the game drops out and the published final takes over completely. Scheduled games show
 * nothing unless `showScheduled` is set (the matchups page's Today strip), and then only the
 * published matchup. Never shows a number that is not from ESPN or the committed files, and never
 * touches season totals: those change only through the published data.
 */
import React, { useEffect, useMemo, useState } from 'react';
import { scoreboardDates } from '@/lib/live/espnAdapter';
import { cardState, FINAL_UNPUBLISHED_LABEL, gradeText } from '@/lib/live/cardState';
import { LIVE_CREDIT, LIVE_SCORES_UNAVAILABLE } from '@/lib/live/scoreboardFetch';
import { useLiveScoreboard } from './useLiveScoreboard';

export interface LiveResultGame {
  /** ESPN event id (matchups_slates.json game_id). */
  game_id: string;
  game_date: string;
  home_team: string;
  away_team: string;
  /** The committed pick to grade, from committedPick(); null = no mark. */
  predicted_winner: string | null;
}

export interface LiveResultStripProps {
  games: readonly LiveResultGame[];
  testId?: string;
  /** Also list today's games that have not started (published matchup only). */
  showScheduled?: boolean;
  /** Optional heading shown above the rows. */
  title?: string;
}

const isoDate = (yyyymmdd: string) => `${yyyymmdd.slice(0, 4)}-${yyyymmdd.slice(4, 6)}-${yyyymmdd.slice(6)}`;

export function LiveResultStrip({ games, testId = 'live-result-strip', showScheduled = false, title }: LiveResultStripProps) {
  // Today is decided after mount (the page is prerendered on the build date).
  const [now, setNow] = useState<Date | null>(null);
  useEffect(() => setNow(new Date()), []);
  const today = useMemo(() => {
    if (!now) return [];
    const dates = new Set(scoreboardDates(now).map(isoDate));
    return games.filter((g) => dates.has(g.game_date));
  }, [games, now]);
  const ids = useMemo(() => today.map((g) => g.game_id), [today]);
  const feed = useLiveScoreboard(ids, ids.length > 0);

  if (today.length === 0) return null;
  if (feed.status === 'unavailable') {
    return (
      <p className="text-xs text-slate-400" data-testid={`${testId}-unavailable`}>
        {LIVE_SCORES_UNAVAILABLE}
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
    <section className="space-y-1.5" data-testid={testId} aria-label={title ?? 'Live scores'}>
      {title ? <h2 className="text-xs font-semibold uppercase tracking-wide text-slate-400">{title}</h2> : null}
      <ul className="space-y-1" aria-live="polite">
        {rows.map(({ g, live, state }) => {
          const mark = gradeText(state.grade);
          return (
            <li
              key={g.game_id}
              data-testid={`${testId}-game`}
              data-game-id={g.game_id}
              data-card-phase={state.phase}
              className="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs font-mono text-slate-200"
            >
              {state.phase === 'scheduled' || !live ? (
                <>
                  <span>
                    {g.away_team} @ {g.home_team}
                  </span>
                  <span className="text-slate-400 font-sans">Scheduled</span>
                </>
              ) : (
                <>
                  <span>
                    {g.away_team} {live.away.score} @ {g.home_team} {live.home.score}
                  </span>
                  <span className="text-slate-400">{live.detail}</span>
                </>
              )}
              {state.phase === 'final-unpublished' && (
                <>
                  {mark && (
                    <span
                      data-testid={`${testId}-grade`}
                      className={state.grade === 'correct' ? 'text-emerald-300' : 'text-rose-300'}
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
        })}
      </ul>
      {anyLive ? (
        <p className="text-[0.6875rem] text-slate-400" data-testid="live-credit">
          {LIVE_CREDIT}
        </p>
      ) : null}
    </section>
  );
}
