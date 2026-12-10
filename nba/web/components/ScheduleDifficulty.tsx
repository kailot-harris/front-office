'use client';

/**
 * Look-ahead schedule difficulty on two axes (front-office#328, MB-4): a view on the
 * Momentum Board. Reads momentum_board.json's `schedule_difficulty` block as published;
 * nothing is computed here except display formatting, the row order and chart scales.
 *
 * Rules from the issue, enforced here and in the contract test:
 *  - every figure is per game, and scheduled_games_counted (with home and road games)
 *    is always shown, so a team missing provisional games never looks lighter;
 *  - expected margin is the sum of four terms; expected wins is a separate figure;
 *  - the scatter has opponent quality on x, schedule drag (home court + travel and
 *    rest) on y, quadrant labels and a window selector; followed teams use the shared
 *    My Teams highlight (#312), by size and ring as well as colour, and every point
 *    carries its team code as text.
 */
import React, { useId, useState } from 'react';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { InfoTip } from '@/components/InfoTip';
import { signed } from '@/components/MomentumCharts';
import { FollowedMark, FollowedStyles, followedPoint, followedRowProps, useMyTeams } from '@/components/fo-shared';
import type {
  ScheduleDifficultyBlock,
  ScheduleDifficultyMethods,
  ScheduleDifficultyRow,
  ScheduleDifficultyWindowKey,
} from '@/lib/momentumTypes';

export const SD_QUADRANTS = {
  easiest: 'Weaker opponents, kinder conditions',
  hardest: 'Stronger opponents, harder conditions',
  toughOpp: 'Stronger opponents, kinder conditions',
  toughDrag: 'Weaker opponents, harder conditions',
} as const;

const SHORT_LABEL: Record<ScheduleDifficultyWindowKey, string> = {
  next_slate: 'Next week',
  month: 'Month',
  rest_of_season: 'Rest of season',
};

/** Button text for a window: the month window names its month(s). */
export const windowButtonLabel = (block: ScheduleDifficultyBlock, k: ScheduleDifficultyWindowKey): string => {
  if (k !== 'month') return SHORT_LABEL[k];
  const w = block.by_window.month;
  const name = (ym?: string) =>
    ym ? new Date(`${ym}-15T12:00:00Z`).toLocaleString('en-US', { month: 'long', timeZone: 'UTC' }) : 'Month';
  if (!w.teams_on_next_month) return `Rest of ${name(w.current_month)}`;
  if (w.teams_on_next_month === w.team_count) return name(w.next_month);
  return `Rest of ${name(w.current_month)} / ${name(w.next_month)}`;
};

/** Schedule effect without the team's own rating: opponent quality + schedule drag. */
export const scheduleEffect = (r: ScheduleDifficultyRow): number | null =>
  r.opponent_quality_pts === null || r.schedule_drag_pts === null ? null : r.opponent_quality_pts + r.schedule_drag_pts;

/** Row order: hardest schedule first (most negative opponent quality + drag); teams with no games last. */
export const sortScheduleRows = (rows: ScheduleDifficultyRow[]): ScheduleDifficultyRow[] =>
  [...rows].sort((a, b) => {
    const ea = scheduleEffect(a);
    const eb = scheduleEffect(b);
    if (ea === null && eb === null) return a.team.localeCompare(b.team);
    if (ea === null) return 1;
    if (eb === null) return -1;
    return ea - eb || a.team.localeCompare(b.team);
  });

const fmt = (v: number | null | undefined, d = 2) => (v === null || v === undefined ? '–' : signed(v, d));

/** Nice tick step for a range. */
const tickStep = (span: number) => {
  const raw = span / 5;
  const p = Math.pow(10, Math.floor(Math.log10(raw)));
  const m = raw / p;
  return (m < 1.5 ? 1 : m < 3.5 ? 2 : m < 7.5 ? 5 : 10) * p;
};

interface ScatterProps {
  rows: ScheduleDifficultyRow[];
  midX: number;
  midY: number;
  isFollowed: (team: string) => boolean;
  caption: string;
}

/** Opponent quality (x) against schedule drag (y), with quadrant labels. */
export const ScheduleScatter: React.FC<ScatterProps> = ({ rows, midX, midY, isFollowed, caption }) => {
  const pts = rows.filter((r) => r.opponent_quality_pts !== null && r.schedule_drag_pts !== null);
  const W = 720;
  const H = 440;
  const pad = { top: 34, right: 24, bottom: 52, left: 62 };
  const iw = W - pad.left - pad.right;
  const ih = H - pad.top - pad.bottom;
  const xs = pts.map((r) => r.opponent_quality_pts as number).concat(midX);
  const ys = pts.map((r) => r.schedule_drag_pts as number).concat(midY);
  const ext = (v: number[]) => {
    const lo = Math.min(...v);
    const hi = Math.max(...v);
    const span = Math.max(hi - lo, 1);
    return [lo - span * 0.08, hi + span * 0.08] as const;
  };
  const [x0, x1] = ext(xs);
  const [y0, y1] = ext(ys);
  const sx = (v: number) => ((v - x0) / (x1 - x0)) * iw;
  const sy = (v: number) => ih - ((v - y0) / (y1 - y0)) * ih;
  const ticks = (lo: number, hi: number) => {
    const st = tickStep(hi - lo);
    const out: number[] = [];
    for (let t = Math.ceil(lo / st) * st; t <= hi + 1e-9; t += st) out.push(Math.round(t * 1000) / 1000);
    return out;
  };
  const R = 4.5;
  const mx = sx(midX);
  const my = sy(midY);
  return (
    <figure className="m-0" data-testid="sd-scatter">
      <svg
        viewBox={`0 0 ${W} ${H}`}
        className="h-auto w-full max-w-[720px] text-slate-300"
        role="img"
        aria-label={caption}
      >
        <g transform={`translate(${pad.left},${pad.top})`}>
          <rect x={0} y={0} width={iw} height={ih} fill="none" stroke="currentColor" strokeOpacity={0.25} />
          {ticks(x0, x1).map((t) => (
            <g key={`x${t}`}>
              <line x1={sx(t)} x2={sx(t)} y1={ih} y2={ih + 4} stroke="currentColor" />
              <text x={sx(t)} y={ih + 16} textAnchor="middle" fontSize={11} fill="currentColor">
                {signed(t, 1)}
              </text>
            </g>
          ))}
          {ticks(y0, y1).map((t) => (
            <g key={`y${t}`}>
              <line x1={-4} x2={0} y1={sy(t)} y2={sy(t)} stroke="currentColor" />
              <text x={-8} y={sy(t) + 4} textAnchor="end" fontSize={11} fill="currentColor">
                {signed(t, 1)}
              </text>
            </g>
          ))}
          <line x1={mx} x2={mx} y1={0} y2={ih} stroke="currentColor" strokeDasharray="4 4" strokeOpacity={0.6} />
          <line x1={0} x2={iw} y1={my} y2={my} stroke="currentColor" strokeDasharray="4 4" strokeOpacity={0.6} />
          <g fontSize={11} fontWeight={600} fill="currentColor" data-testid="sd-quadrant-labels">
            <text x={iw - 6} y={14} textAnchor="end">{SD_QUADRANTS.easiest}</text>
            <text x={6} y={14} textAnchor="start">{SD_QUADRANTS.toughOpp}</text>
            <text x={6} y={ih - 8} textAnchor="start">{SD_QUADRANTS.hardest}</text>
            <text x={iw - 6} y={ih - 8} textAnchor="end">{SD_QUADRANTS.toughDrag}</text>
          </g>
          {pts.map((r) => {
            const f = isFollowed(r.team);
            const st = followedPoint(f);
            const cx = sx(r.opponent_quality_pts as number);
            const cy = sy(r.schedule_drag_pts as number);
            return (
              <g key={r.team} data-team={r.team} data-followed={f ? 'true' : undefined} data-testid="sd-point">
                <circle
                  cx={cx}
                  cy={cy}
                  r={R * st.radiusScale}
                  fill="var(--fo-accent)"
                  fillOpacity={0.85}
                  stroke={st.stroke ?? 'currentColor'}
                  strokeWidth={st.strokeWidth ?? 0.75}
                />
                <text x={cx + R * st.radiusScale + 3} y={cy + 4} fontSize={10} fontWeight={f ? 700 : 400} fill="currentColor">
                  {r.team}
                  {f ? ' ★' : ''}
                </text>
              </g>
            );
          })}
          <text x={iw / 2} y={ih + 38} textAnchor="middle" fontSize={12} fill="currentColor">
            Opponent quality, points per game (left = stronger opponents)
          </text>
          <text
            transform={`translate(${-46},${ih / 2}) rotate(-90)`}
            textAnchor="middle"
            fontSize={12}
            fill="currentColor"
          >
            Schedule drag: home court + travel and rest (down = harder)
          </text>
        </g>
      </svg>
      <figcaption className="mt-1 text-xs text-slate-300">
        Dashed lines: league means over the same window ({signed(midX, 2)} opponent quality, {signed(midY, 2)} drag).
        Followed teams are drawn larger with a ring and a star.
      </figcaption>
    </figure>
  );
};

const Head: React.FC<{ label: string; help: string }> = ({ label, help }) => (
  <th scope="col" className="px-3 py-2 text-left font-semibold whitespace-nowrap">
    <span className="inline-flex items-center gap-0.5">
      {label}
      <InfoTip label={label}>{help}</InfoTip>
    </span>
  </th>
);

const HELP = {
  games:
    'Games counted in this window (home and road). Provisional games and games that do not count in the standings are left out and listed under the table.',
  opp: 'Minus the mean model rating of the opponents, points per game. Negative = stronger opponents.',
  home: 'Home advantage times (home games minus road games) divided by games.',
  travel: "Opponent's fatigue drag minus the team's own: rest, back-to-backs, miles, time-zone shift and altitude.",
  own: "The team's own model rating.",
  margin: 'The sum of the four terms: the mean margin the model expects in these games.',
  wins: 'A separate figure: the sum of the model’s win probabilities over these games. The point terms do not add up to it.',
};

const BTN =
  'min-h-8 rounded-md px-3 py-1 text-xs font-semibold transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent';
const btnState = (on: boolean) =>
  on ? 'bg-accent-600 text-white shadow-sm' : 'bg-slate-800/80 text-slate-300 hover:text-slate-100 hover:bg-slate-800';

/** The Momentum Board view: every team, one look-ahead window at a time. */
export const ScheduleDifficultyView: React.FC<{
  block: ScheduleDifficultyBlock;
  methods?: ScheduleDifficultyMethods;
}> = ({ block, methods }) => {
  const [win, setWin] = useState<ScheduleDifficultyWindowKey>(block.default_window);
  const gid = useId();
  const { isFollowed } = useMyTeams();
  const followed = (team: string) => isFollowed('nba', team);
  const w = block.by_window[win] ?? block.by_window[block.windows[0]];
  const rows = sortScheduleRows(w.rows);
  const isRos = w.window === 'rest_of_season';
  const noGames = w.rows.filter((r) => r.scheduled_games_counted === 0);
  return (
    <section className="space-y-4" aria-labelledby={`${gid}-h`} data-testid="schedule-difficulty-view">
      <FollowedStyles />
      <div className="space-y-1">
        <h2 id={`${gid}-h`} className="text-lg font-semibold text-slate-100">
          Schedule difficulty ahead
        </h2>
        <p className="max-w-3xl text-sm text-slate-400">
          Who each team plays and how, in points of margin per game from the model&apos;s own game pricing. Opponent
          quality, home court, travel and rest, and the team&apos;s own rating add up to the margin the model expects.
          Expected wins are shown beside them as a separate figure. Every number is per game, and the number of games
          counted is always shown.
        </p>
      </div>
      <div>
        <div id={`${gid}-win`} className="mb-1 text-xs font-semibold text-slate-300">
          Look-ahead window
        </div>
        <div role="group" aria-labelledby={`${gid}-win`} className="inline-flex flex-wrap gap-1.5" data-testid="sd-window-switch">
          {block.windows.map((k) => (
            <button
              key={k}
              type="button"
              aria-pressed={w.window === k}
              onClick={() => setWin(k)}
              className={`${BTN} ${btnState(w.window === k)}`}
            >
              {windowButtonLabel(block, k)}
            </button>
          ))}
        </div>
      </div>
      <div className="max-w-3xl rounded-md border border-slate-800 px-3 py-2 text-xs text-slate-300" data-testid="sd-window-note">
        <p className="font-semibold text-slate-200" data-testid="sd-window-label">
          {w.label}
        </p>
        <p className="mt-0.5">{w.rule}</p>
        {w.window === 'next_slate' && typeof w.games_already_played === 'number' && w.games_already_played > 0 && (
          <p className="mt-0.5">{w.games_already_played} game(s) this week are already played and not counted.</p>
        )}
        <p className="mt-0.5" data-testid="sd-excluded">
          Left out: {w.provisional_games_excluded} provisional game(s), {w.not_standings_games_excluded} game(s) that do
          not count in the standings.
        </p>
      </div>
      <ScheduleScatter
        rows={w.rows}
        midX={w.league_mean.opponent_quality_pts ?? 0}
        midY={w.league_mean.schedule_drag_pts ?? 0}
        isFollowed={followed}
        caption={`Scatter of ${w.teams_with_games} teams, ${w.label}: opponent quality across, schedule drag up and down. Hardest schedules are bottom left. The table below lists every value.`}
      />
      {noGames.length > 0 && (
        <p className="text-xs text-slate-300" data-testid="sd-no-games">
          Not plotted (no counted games in this window): {noGames.map((r) => r.team_name).join(', ')}.
        </p>
      )}
      <div className="relative overflow-x-auto rounded-xl border border-slate-800">
        <table className="w-full min-w-[64rem] text-sm">
          <caption className="sr-only">Schedule difficulty by team, {w.label}, hardest schedule first</caption>
          <thead className="bg-surface-raised/80 text-xs text-slate-300">
            <tr>
              <th scope="col" className="sticky left-0 z-10 bg-surface-raised px-3 py-2 text-left font-semibold">
                Team
              </th>
              <Head label="Games (home / road)" help={HELP.games} />
              <Head label="Opponent quality" help={HELP.opp} />
              <Head label="Home court" help={HELP.home} />
              <Head label="Travel and rest" help={HELP.travel} />
              <Head label="Own rating" help={HELP.own} />
              <Head label="Expected margin" help={HELP.margin} />
              <Head label="Expected wins" help={HELP.wins} />
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => {
              const f = followed(r.team);
              const fr = followedRowProps(f);
              return (
                <tr
                  key={r.team}
                  data-team={r.team}
                  {...fr}
                  className={`border-t border-slate-800/70 text-slate-200 ${fr.className ?? ''}`}
                >
                  <td className="sticky left-0 z-10 bg-surface px-3 py-2">
                    <span className="flex items-center gap-2">
                      <TeamLogo team={r.team} size="sm" />
                      <TeamLink team={r.team} className="font-semibold text-slate-100">
                        {r.team_name}
                      </TeamLink>
                      {f ? <FollowedMark /> : null}
                    </span>
                    {w.window === 'month' && r.month_fallback && (
                      <span className="block text-[11px] text-slate-300" data-testid="sd-month-fallback">
                        {r.window_label}
                      </span>
                    )}
                  </td>
                  <td className="px-3 py-2 whitespace-nowrap" data-testid="sd-games">
                    <span className="font-mono tabular-nums">{r.scheduled_games_counted}</span>{' '}
                    <span className="text-xs text-slate-300">
                      ({r.home_games} home / {r.road_games} road)
                    </span>
                    {r.provisional_games_excluded > 0 && (
                      <span className="block text-[11px] text-slate-300">
                        {r.provisional_games_excluded} provisional not counted
                      </span>
                    )}
                  </td>
                  {r.expected_margin_pts === null ? (
                    <td colSpan={6} className="px-3 py-2 text-xs text-slate-300" data-testid="sd-null">
                      {r.null_reason ?? 'not available'}
                    </td>
                  ) : (
                    <>
                      <td className="px-3 py-2 font-mono tabular-nums" data-testid="sd-opp">{fmt(r.opponent_quality_pts)}</td>
                      <td className="px-3 py-2 font-mono tabular-nums" data-testid="sd-home">{fmt(r.home_court_pts)}</td>
                      <td className="px-3 py-2 font-mono tabular-nums" data-testid="sd-travel">{fmt(r.travel_rest_pts)}</td>
                      <td className="px-3 py-2 font-mono tabular-nums" data-testid="sd-own">{fmt(r.own_rating_pts)}</td>
                      <td className="px-3 py-2 font-mono font-semibold tabular-nums" data-testid="sd-margin">
                        {fmt(r.expected_margin_pts)}
                      </td>
                      <td className="px-3 py-2 whitespace-nowrap" data-testid="sd-wins">
                        <span className="font-mono tabular-nums">{r.expected_wins?.toFixed(1) ?? '–'}</span>
                        <span className="text-xs text-slate-300"> of {r.scheduled_games_counted}</span>
                        {isRos && typeof r.season_projected_wins === 'number' && (
                          <span className="block text-[11px] text-slate-300">
                            season projection {r.season_projected_wins.toFixed(1)} wins
                          </span>
                        )}
                      </td>
                    </>
                  )}
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
      <div className="max-w-3xl space-y-1 text-xs text-slate-300" data-testid="schedule-difficulty-notes">
        <p>
          Opponent quality + home court + travel and rest + own rating = expected margin, per game. Expected wins are a
          separate figure: win probability is not linear in margin, so the points do not add up to wins.
        </p>
        {methods && <p>{methods.counted_games}</p>}
      </div>
    </section>
  );
};
