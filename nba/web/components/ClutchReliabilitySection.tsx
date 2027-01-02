/**
 * How soon each clutch or matchup measure settles (front-office#383), for the Clutch and
 * Defense methodology pages. Every number is read from leader_methodology.json `clutch`;
 * nothing is computed or typed in.
 */
import React from 'react';
import { promises as fs } from 'fs';
import path from 'path';
import { MethodologySection } from '@/components/MethodologyNotes';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import type { ClutchOwnerDecision, ClutchReliabilityStudy, LeaderCrossing } from '@/lib/leaderMethodologyTypes';

/** The study block of leader_methodology.json, or null when missing or unreadable. */
export async function readClutchReliability(): Promise<ClutchReliabilityStudy | null> {
  try {
    const file = path.join(process.cwd(), 'public', 'data', 'leader_methodology.json');
    return (JSON.parse(await fs.readFile(file, 'utf8')).clutch as ClutchReliabilityStudy | undefined) ?? null;
  } catch {
    return null;
  }
}

const th = 'px-3 py-2 font-semibold text-left';
const td = 'px-3 py-2';
const mono = 'font-mono tabular-nums';
const fmtN = (n: number | null) => (n === null ? 'beyond grid' : n.toLocaleString('en-US'));

function crossingText(list: LeaderCrossing[], bar: number): string {
  const cx = list.find((c) => Math.abs(c.bar - bar) < 1e-9);
  return !cx || cx.point === null ? 'not reached' : `${fmtN(cx.point)} [${fmtN(cx.lo)}, ${fmtN(cx.hi)}]`;
}

const isoDay = (d: string) =>
  new Date(`${d}T00:00:00Z`).toLocaleDateString('en-US', { timeZone: 'UTC', year: 'numeric', month: 'long', day: 'numeric' });

/**
 * "is ranked from 7 clutch games, not 6", or, while the published file does not carry that
 * status yet, "will be ranked from 100 matchup events, not 60, once player sample counts are published".
 */
function decisionText(d: ClutchOwnerDecision, unit: string, live: boolean): string {
  if (d.status === 'hidden') return 'is hidden';
  const status = d.status === 'ranked' ? 'ranked' : 'an early read';
  const was = d.status === d.study_status ? `, not ${fmtN(d.study_minimum)}` : '';
  const rule = `${status} from ${fmtN(d.minimum)} ${unit}${was}`;
  return live ? `is ${rule}` : `will be ${rule}${was && ','} once player sample counts are published`;
}

export function ClutchReliabilitySection({
  study,
  group,
  block,
  note,
}: {
  study: ClutchReliabilityStudy | null;
  group: 'Clutch' | 'Defense';
  /** The page's published score block: says whether a decided status is on the site yet. */
  block: StandardScoresBlock | null;
  note?: React.ReactNode;
}) {
  if (!study) return null;
  const rows = Object.entries(study.stats).filter(([, s]) => s.group === group);
  const decisions = study.owner_decisions.filter((d) => study.stats[d.key]?.group === group);
  return (
    <MethodologySection id="reliability-study" title="Reliability study: how soon each stat settles">
      <p>
        Each player&rsquo;s games were split into odd and even ones by date, and the two halves compared across{' '}
        {study.settings.seasons.length} completed seasons ({study.settings.seasons.join(', ')}; a season is named by the year
        it ended). Agreement is the correlation between the halves. A stat is ranked from the sample where agreement
        reaches 0.7, shown as an early read from 0.5, and gets no percentile or z-score below that. Every point needs at least{' '}
        {study.settings.min_players_per_point} player-seasons. Brackets are 95% intervals from{' '}
        {study.n_boot.toLocaleString('en-US')} bootstrap resamples.
      </p>
      {note}
      <div className="relative overflow-x-auto rounded-lg border border-slate-800" role="region" aria-label={`${group} reliability study results`}>
        <table className="w-full text-xs" data-testid="clutch-reliability-table">
          <thead className="bg-slate-900/80 text-slate-400">
            <tr>
              <th scope="col" className={th}>Stat</th>
              <th scope="col" className={th}>Sample per half</th>
              <th scope="col" className={th}>Reaches 0.5 at</th>
              <th scope="col" className={th}>Reaches 0.7 at</th>
              <th scope="col" className={th}>Highest agreement</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-800">
            {rows.map(([key, s]) => (
              <tr key={key} data-testid={`clutch-reliability-${key}`}>
                <th scope="row" className={`${td} text-left font-medium text-slate-200`}>{s.label}</th>
                <td className={td}>{s.unit_label}</td>
                <td className={`${td} ${mono}`}>{crossingText(s.crossings.split_half, 0.5)}</td>
                <td className={`${td} ${mono}`}>{crossingText(s.crossings.split_half, 0.7)}</td>
                <td className={`${td} ${mono}`}>
                  {s.max_r === null ? 'not measured' : `${s.max_r.toFixed(2)} at ${fmtN(s.max_r_n)}`}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {decisions.map((d) => (
        <p key={d.key} data-testid={`clutch-decision-${d.key}`}>
          <strong>Stricter on this site:</strong> {d.figure}{' '}
          {decisionText(d, study.stats[d.key].unit_label, block?.stats?.[d.key]?.status === d.status)}. {d.reason}{' '}
          Decided {isoDay(d.date)}; the table above shows the study&rsquo;s own results.
        </p>
      ))}
    </MethodologySection>
  );
}
