/**
 * Halftime comebacks section of /methodology (front-office#380). Every number
 * is read from halftime_comebacks.json; nothing is computed or typed in.
 * Team figures are not shown: no measure reaches the reliability rule's 0.5
 * bar, so the rule hides them.
 */
import React from 'react';
import type { HalftimeComebacksPayload, HalftimeDeficitRow, HalftimeMeasure } from '@/lib/halftimeComebacksTypes';

const tableWrap = 'relative overflow-x-auto rounded-lg border border-slate-800';
const th = 'px-3 py-2 font-semibold text-left';
const thNum = 'px-3 py-2 font-semibold text-right';
const td = 'px-3 py-2';
const tdNum = 'px-3 py-2 text-right font-mono tabular-nums';

const pct = (x: number) => `${(100 * x).toFixed(1)}%`;
const signed = (x: number) => `${x > 0 ? '+' : ''}${x.toFixed(1)}`;
const r2 = (x: number | null | undefined) => (x === null || x === undefined ? 'n/a' : x.toFixed(2));

function DeficitTable({ rows, caption, testId }: { rows: HalftimeDeficitRow[]; caption: string; testId: string }) {
  return (
    <div className={tableWrap}>
      <table className="w-full text-sm" data-testid={testId}>
        <caption className="px-3 py-2 text-left text-slate-300">{caption}</caption>
        <thead className="bg-slate-900/60 text-slate-300">
          <tr>
            <th scope="col" className={th}>Halftime deficit (points)</th>
            <th scope="col" className={thNum}>Games</th>
            <th scope="col" className={thNum}>Comeback wins</th>
            <th scope="col" className={thNum}>Win rate</th>
            <th scope="col" className={thNum}>Expected</th>
            <th scope="col" className={thNum}>Second-half margin</th>
            <th scope="col" className={thNum}>Expected</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.deficit} className={`border-t border-slate-800 ${r.deficit === 'all' ? 'font-semibold' : ''}`}>
              <th scope="row" className={td}>{r.deficit === 'all' ? 'All trailing teams' : r.deficit}</th>
              <td className={tdNum}>{r.games.toLocaleString('en-US')}</td>
              <td className={tdNum}>{r.comeback_wins.toLocaleString('en-US')}</td>
              <td className={tdNum}>{pct(r.win_rate)}</td>
              <td className={tdNum}>{pct(r.expected_win_rate)}</td>
              <td className={tdNum}>{signed(r.second_half_margin)}</td>
              <td className={tdNum}>{signed(r.expected_second_half_margin)}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

const tierText: Record<HalftimeMeasure['tier'], string> = {
  ranked: 'Ranked',
  early_read: 'Early read',
  hidden: 'Hidden (below 0.5)',
};

function ReliabilityTable({ measures }: { measures: HalftimeMeasure[] }) {
  const ns = Array.from(new Set(measures.flatMap((m) => m.within_season.map((p) => p.n)))).sort((a, b) => a - b);
  return (
    <div className={tableWrap}>
      <table className="w-full text-sm" data-testid="halftime-reliability">
        <caption className="px-3 py-2 text-left text-slate-300">
          Split-half agreement within a season by games per half [95% interval], and season to season
        </caption>
        <thead className="bg-slate-900/60 text-slate-300">
          <tr>
            <th scope="col" className={th}>Measure</th>
            {ns.map((n) => (
              <th key={n} scope="col" className={thNum}>{n} games</th>
            ))}
            <th scope="col" className={thNum}>Season to season</th>
            <th scope="col" className={th}>Tier</th>
          </tr>
        </thead>
        <tbody>
          {measures.map((m) => (
            <tr key={`${m.state}.${m.measure}`} className="border-t border-slate-800">
              <th scope="row" className={td}>{m.label}</th>
              {ns.map((n) => {
                const p = m.within_season.find((x) => x.n === n);
                return (
                  <td key={n} className={tdNum}>
                    {p ? `${r2(p.r)} [${r2(p.r_lo)}, ${r2(p.r_hi)}]` : 'n/a'}
                  </td>
                );
              })}
              <td className={tdNum}>
                {m.season_to_season
                  ? `${r2(m.season_to_season.r)} [${r2(m.season_to_season.r_lo)}, ${r2(m.season_to_season.r_hi)}]`
                  : 'n/a'}
              </td>
              <td className={td}>{m.state === 'any' ? 'Control' : tierText[m.tier]}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

export function HalftimeComebacksSection({ data }: { data: HalftimeComebacksPayload }) {
  const cal = data.model.calibration;
  return (
    <div className="space-y-3" data-testid="halftime-comebacks">
      <p className="font-semibold text-slate-100" data-testid="halftime-headline">{data.finding.headline}</p>
      <ul className="list-disc pl-5 space-y-1.5">
        {data.finding.points.map((p) => (
          <li key={p}>{p}</li>
        ))}
      </ul>
      <DeficitTable
        rows={data.deficit_table.current}
        caption={`${data.season}, games through ${data.through_date}: teams trailing at halftime`}
        testId="halftime-table-current"
      />
      <p>
        <strong className="text-slate-100">Expected</strong> comes from a model of the chance to win and the
        second-half margin given the {data.model.inputs.join(', ')}. It was fit on {data.model.fit_seasons.length}{' '}
        earlier seasons ({data.model.fit_seasons[0]} to {data.model.fit_seasons[data.model.fit_seasons.length - 1]},
        2019-20 left out). {data.model.why_earlier_seasons} Checked on those seasons, each predicted from the others,
        trailing teams won {pct(cal.past.trailing_win_rate)} against {pct(cal.past.expected_trailing_win_rate)}{' '}
        expected; this season {pct(cal.current.trailing_win_rate)} against {pct(cal.current.expected_trailing_win_rate)}.
        A first look that treated the second half as half a game expected only{' '}
        {pct(cal.first_look_expected_trailing_win_rate)} this season: it missed that trailing teams, on average, win the
        second half.
      </p>
      <DeficitTable
        rows={data.deficit_table.past_seasons}
        caption={`Earlier seasons (${data.model.fit_seasons[0]} to ${data.model.fit_seasons[data.model.fit_seasons.length - 1]}), each season predicted from the others`}
        testId="halftime-table-past"
      />
      <p>
        <strong className="text-slate-100">Reliability.</strong> {data.reliability.method} {data.reliability.rule}{' '}
        The control row uses every game not tied at the half, so it shows how much any agreement comes from general
        second-half play rather than from trailing.
      </p>
      <ReliabilityTable measures={data.reliability.measures} />
      <p className="text-slate-400">
        Descriptive only: these figures describe results against an expectation and do not explain them. Study run{' '}
        {data.study_generated_at.slice(0, 10)} ({data.issue}).
      </p>
    </div>
  );
}
