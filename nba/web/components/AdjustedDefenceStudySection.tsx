/**
 * Defense methodology section: the adjusted defence study (front-office#338
 * DS-2, study only). Every number is read from lib/adjustedDefenceStudy.json,
 * which tools/adjusted_defence_study.R writes next to the full results file;
 * nothing is computed or typed in. No page shows an adjusted value.
 */
import React from 'react';
import study from '@/lib/adjustedDefenceStudy.json';

interface Best {
  max_r: number;
  at_n: number;
  n_players: number;
  r_sb?: number;
}
interface Measure {
  key: string;
  label: string;
  family: string;
  zone: string;
  lambda: number;
  current_best: Best | null;
  last_full_best: Best | null;
  current_prior_best: Best | null;
  last_full_prior_best: Best | null;
  x05: {
    current: number | null;
    last_full_season: number | null;
    current_prior_informed: number | null;
    last_full_season_prior_informed: number | null;
  };
  reaches_0_5_any: boolean;
  reaches_0_7_any: boolean;
}
interface Pair {
  team: string | null;
  a: string | null;
  b: string | null;
  share: number;
}
export interface AdjustedDefenceStudy {
  issue: string;
  run: string;
  run_date: string;
  results_file: string;
  current_season_label: string;
  last_full_season_label: string;
  shots_used: { current: number; last_full: number };
  games: { current: number; last_full: number };
  n_boot_games: number;
  verdict: {
    one_season_reaches_0_5: boolean;
    one_season_reaches_0_7: boolean;
    prior_informed_reaches_0_5: boolean;
    prior_informed_reaches_0_7: boolean;
    ship_adjusted_view: boolean;
  };
  measures: Measure[];
  inseparable: { n_pairs: number; n_groups: number; pairs: Pair[] };
}

const data = study as unknown as AdjustedDefenceStudy;

const tableWrap = 'relative overflow-x-auto rounded-lg border border-slate-800';
const th = 'px-3 py-2 font-semibold text-left';
const td = 'px-3 py-2';
const mono = 'font-mono tabular-nums';
const n0 = (n: number) => n.toLocaleString('en-US');

function bestText(b: Best | null, x05: number | null): string {
  if (!b) return 'too few defenders';
  const best = `best ${b.max_r.toFixed(2)} (≥${n0(b.at_n)} shots per half, ${b.n_players} defenders)`;
  return x05 === null ? `${best}; 0.5 not reached` : `${best}; 0.5 from ${n0(x05)} per half`;
}

function tierText(m: Measure): string {
  if (m.reaches_0_7_any) return 'Reaches 0.7 (ranked tier)';
  if (m.reaches_0_5_any) return 'Early read only (0.5 to 0.7), not ranked';
  return 'Below 0.5: would be hidden';
}

export function AdjustedDefenceStudySection({ s = data }: { s?: AdjustedDefenceStudy }) {
  const v = s.verdict;
  const passes = v.ship_adjusted_view;
  const early = s.measures.filter((m) => m.reaches_0_5_any && !m.reaches_0_7_any);
  return (
    <div className="space-y-3" data-testid="adjusted-defence-study">
      <p>
        Raw on/off numbers credit a defender with his teammates&rsquo; work. This study fits an adjusted model in the
        style of regularised adjusted plus-minus: for every opponent shot, the five defenders and the five offensive
        players on the floor are inputs, and a ridge penalty shrinks every player toward zero. One model per zone
        says how the share of opponent shots from that zone shifts while a defender is on the floor (deterrence); one
        model per zone on that zone&rsquo;s shots says how opponent accuracy there shifts (contest). These describe what
        happened against this defense while he was on the floor, not what he caused.
      </p>
      <p data-testid="adjusted-defence-verdict">
        <strong className="text-slate-100">Finding: </strong>
        {passes ? (
          <>at least one adjusted measure reaches the 0.7 split-half bar; see the table.</>
        ) : (
          <>
            no adjusted measure reaches the 0.7 split-half bar needed to be ranked, in{' '}
            {`${s.current_season_label} (${n0(s.games.current)} games so far)`} or in the full{' '}
            {`${s.last_full_season_label} season (${n0(s.games.last_full)} games)`}, with or without a starting
            estimate from the previous season.{' '}
            {early.length > 0 ? (
              <>
                {early.length} of {s.measures.length} reach the 0.5 &ldquo;early read&rdquo; bar somewhere in the table
                {`(${early.map((m) => m.label.replace(/, adjusted, player/, '')).join('; ')})`}; the rest stay below
                0.5.
              </>
            ) : (
              <>None reaches 0.5.</>
            )}{' '}
            No adjusted value is shown or ranked anywhere on the site. Contest in the mid-range and both 3-point zones
            stays near zero agreement in every column: in this data, opponent accuracy there barely differs with who is
            on the floor.
          </>
        )}
      </p>
      <ul className="list-disc pl-5 space-y-1.5">
        <li>
          <strong className="text-slate-100">Agreement:</strong> each season&rsquo;s games are split by schedule order
          into odd and even games, the model is refitted on each half, and the two halves&rsquo; estimates are
          correlated among defenders with at least a given number of on-floor opponent shots in each half (the method
          of the existing reliability study).
        </li>
        <li>
          <strong className="text-slate-100">Starting estimate from the previous season:</strong> tested because one
          season falls short. The penalty pulls each player toward his previous-season estimate instead of zero, and
          the estimate from one half is compared with the plain estimate from the other half, which the previous
          season never touches. Earlier seasons would only ever enter the calculation; a displayed number would still
          be for the current season.
        </li>
        <li>
          <strong className="text-slate-100">Intervals:</strong> every defender&rsquo;s estimate has a 95% interval from{' '}
          {n0(s.n_boot_games)} resamples of the season&rsquo;s games, in the results file.
        </li>
      </ul>

      <div className={tableWrap} role="region" aria-label="Adjusted defense split-half agreement">
        <table className="w-full text-xs" data-testid="adjusted-defence-table">
          <caption className="px-3 py-2 text-left text-slate-400">
            Highest split-half agreement on the grid (with the minimum on-floor opponent shots per half where it
            occurs), and the smallest such minimum at which agreement first reaches 0.5. Bars: 0.7 ranked, 0.5 early
            read, below 0.5 hidden. Previous-season-start columns compare one half with the other half&rsquo;s plain
            estimate.
          </caption>
          <thead className="bg-slate-900/80 text-slate-400">
            <tr>
              <th scope="col" className={th}>Measure</th>
              <th scope="col" className={th}>{s.current_season_label}</th>
              <th scope="col" className={th}>{s.last_full_season_label}</th>
              <th scope="col" className={th}>{s.current_season_label} with previous-season start</th>
              <th scope="col" className={th}>{s.last_full_season_label} with previous-season start</th>
              <th scope="col" className={th}>Result</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-800/70">
            {s.measures.map((m) => (
              <tr key={m.key} data-testid={`adjusted-row-${m.key}`}>
                <td className={`${td} font-medium text-slate-100`}>{m.label}</td>
                <td className={`${td} ${mono}`}>{bestText(m.current_best, m.x05.current)}</td>
                <td className={`${td} ${mono}`}>{bestText(m.last_full_best, m.x05.last_full_season)}</td>
                <td className={`${td} ${mono}`}>{bestText(m.current_prior_best, m.x05.current_prior_informed)}</td>
                <td className={`${td} ${mono}`}>
                  {bestText(m.last_full_prior_best, m.x05.last_full_season_prior_informed)}
                </td>
                <td className={td}>{tierText(m)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <div className="space-y-1" data-testid="adjusted-defence-inseparable">
        <h3 className="text-sm font-bold text-slate-100">Players the model cannot separate</h3>
        <p>
          {n0(s.inseparable.n_pairs)} pairs of teammates ({n0(s.inseparable.n_groups)} groups) shared the floor in at
          least 90% of the smaller player&rsquo;s {s.current_season_label} possessions. For them the model cannot tell
          one player&rsquo;s share from the other&rsquo;s.
        </p>
        {s.inseparable.pairs.length > 0 && (
          <ul className="list-disc pl-5 space-y-0.5 text-xs">
            {s.inseparable.pairs.map((p) => (
              <li key={`${p.a}-${p.b}`}>
                {p.team ?? 'team unknown'}: {p.a ?? 'unnamed'} and {p.b ?? 'unnamed'},{' '}
                {(p.share * 100).toFixed(0)}% together
              </li>
            ))}
          </ul>
        )}
      </div>
      <p className="text-xs text-slate-400">
        Source: <code>{s.results_file}</code> &middot; {s.run} run {s.run_date} ({s.issue}). Study only: no adjusted
        value is ranked or shown.
      </p>
    </div>
  );
}
