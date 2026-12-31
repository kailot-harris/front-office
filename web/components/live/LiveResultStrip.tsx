'use client';

/**
 * Live and not-yet-published finals for games the committed data has not graded yet
 * (front-office#351), for the team page and the game panel. One ESPN scoreboard poll on the
 * shared budget covers every game passed in. Scheduled games show nothing here (the published
 * row already says it all); once the committed data has the result the caller stops passing the
 * game, so the published final takes over completely. Never shows a number that is not from ESPN.
 */
import React, { useEffect, useMemo, useState } from 'react';
import { scoreboardDates } from '@/lib/live/espnAdapter';
import { cardState, FINAL_UNPUBLISHED_LABEL, gradeText } from '@/lib/live/cardState';
import { LIVE_CREDIT, LIVE_SCORES_UNAVAILABLE } from '@/lib/live/scoreboardFetch';
import { useLiveScoreboard } from './useLiveFeed';

export interface LiveResultGame {
  game_id: string;
  /** ESPN event id (schedule crosswalk); the live feed is keyed by it. */
  event_id: string;
  game_date: string;
  home_team: string;
  away_team: string;
  predicted_winner: string | null;
  /** Replaces the default "not yet in season totals" wording (playoff games, NFL_analytics#516). */
  final_label?: string;
}

export function LiveResultStrip({ games, testId = 'live-result-strip' }: { games: readonly LiveResultGame[]; testId?: string }) {
  // Today is decided after mount (the page is prerendered on the build date).
  const [now, setNow] = useState<Date | null>(null);
  useEffect(() => setNow(new Date()), []);
  const today = useMemo(() => {
    if (!now) return [];
    const dates = new Set(scoreboardDates(now).map((d) => `${d.slice(0, 4)}-${d.slice(4, 6)}-${d.slice(6)}`));
    return games.filter((g) => dates.has(g.game_date));
  }, [games, now]);
  const ids = useMemo(() => today.map((g) => g.event_id), [today]);
  const feed = useLiveScoreboard(ids, ids.length > 0);

  if (today.length === 0) return null;
  const rows = today
    .map((g) => ({ g, live: feed.games[g.event_id], state: cardState({ ...g, is_completed: false }, feed.games[g.event_id]) }))
    .filter((r) => r.state.phase === 'live' || r.state.phase === 'final-unpublished');

  if (feed.status === 'unavailable') {
    return (
      <p className="text-xs text-slate-400" data-testid={`${testId}-unavailable`}>
        {LIVE_SCORES_UNAVAILABLE}
      </p>
    );
  }
  if (rows.length === 0) return null;

  return (
    <div className="space-y-1.5" data-testid={testId} aria-live="polite">
      <ul className="space-y-1">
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
              <span>
                {g.away_team} {live.away.score} @ {g.home_team} {live.home.score}
              </span>
              <span className="text-slate-400">{live.detail}</span>
              {state.phase === 'final-unpublished' && (
                <>
                  {mark && (
                    <span
                      data-testid={`${testId}-grade`}
                      className={state.grade === 'correct' ? 'text-emerald-300' : 'text-rose-300'}
                    >
                      {state.grade === 'correct' ? '✓' : '✗'} {mark} (picked {g.predicted_winner})
                    </span>
                  )}
                  <span className="text-slate-400 font-sans">{g.final_label ?? FINAL_UNPUBLISHED_LABEL}</span>
                </>
              )}
            </li>
          );
        })}
      </ul>
      <p className="text-[11px] text-slate-500" data-testid="live-credit">
        {LIVE_CREDIT}
      </p>
    </div>
  );
}
