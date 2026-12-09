/**
 * Look-ahead schedule difficulty method (front-office#328, MB-4) on /momentum/methodology.
 * Read from momentum_board.json's methods.schedule_difficulty (the board's own producer),
 * so the commit-pinned momentum_methodology.json study file is not touched.
 */
import React from 'react';
import type { ScheduleDifficultyBlock, ScheduleDifficultyMethods } from '@/lib/momentumTypes';

export const ScheduleDifficultyMethodology: React.FC<{
  methods: ScheduleDifficultyMethods;
  block: ScheduleDifficultyBlock;
}> = ({ methods, block }) => (
  <section
    aria-labelledby="schedule-difficulty-method"
    data-testid="schedule-difficulty-methodology"
    className="space-y-3 rounded-xl border border-slate-800 bg-surface-raised/60 p-4 text-sm leading-relaxed text-slate-300"
  >
    <h2 id="schedule-difficulty-method" className="text-lg font-semibold text-slate-100">
      Schedule difficulty ahead
    </h2>
    <p>{methods.definition}</p>
    <h3 className="font-semibold text-slate-100">The four terms (points per game, team side)</h3>
    <ul className="list-disc space-y-1 pl-5" data-testid="schedule-difficulty-terms">
      <li>Opponent quality: {methods.terms.opponent_quality_pts}</li>
      <li>Home court: {methods.terms.home_court_pts}</li>
      <li>Travel and rest: {methods.terms.travel_rest_pts}</li>
      <li>Own rating: {methods.terms.own_rating_pts}</li>
    </ul>
    <p>Expected margin: {methods.terms.expected_margin_pts}</p>
    <p>{methods.schedule_drag}</p>
    <h3 className="font-semibold text-slate-100">Expected wins</h3>
    <p>{methods.expected_wins}</p>
    <h3 className="font-semibold text-slate-100">Windows</h3>
    <ul className="list-disc space-y-1 pl-5">
      <li>Next week: {methods.windows.next_slate}</li>
      <li>Month: {methods.windows.month}</li>
      <li>Rest of season: {methods.windows.rest_of_season}</li>
    </ul>
    <h3 className="font-semibold text-slate-100">Games counted</h3>
    <p>{methods.counted_games}</p>
    <p data-testid="schedule-difficulty-counts">
      As of {block.as_of ?? 'the latest build'}: {block.counts.counted_games} games counted,{' '}
      {block.counts.provisional_games_excluded} provisional and {block.counts.not_standings_games_excluded}{' '}
      non-standings game(s) left out.
    </p>
    <p>{methods.nulls}</p>
  </section>
);
