/**
 * "Percentiles and z-scores" section for the Clutch and Defense methodology pages
 * (front-office#383). The rows come from the page's published standard_scores block; no
 * figure is typed in. The full method (mid-rank, the five z types, peer groups, the
 * reliability rule) is on the Players methodology page, linked here.
 */
import React from 'react';
import Link from 'next/link';
import { promises as fs } from 'fs';
import path from 'path';
import { MethodologySection } from '@/components/MethodologyNotes';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import type { ClutchReliabilityStudy } from '@/lib/leaderMethodologyTypes';
import { pageStandardScoreMethodRows, type PageScoreStat } from '@/lib/standardScoreDisplay';

/** The standard_scores block of a file under public/data, or null when missing or unreadable. */
export async function readStandardScoresBlock(file: string): Promise<StandardScoresBlock | null> {
  try {
    const raw = JSON.parse(await fs.readFile(path.join(process.cwd(), 'public', 'data', file), 'utf8'));
    const b = raw?.standard_scores;
    return b && typeof b === 'object' && b.stats ? (b as StandardScoresBlock) : null;
  } catch {
    return null;
  }
}

const th = 'px-3 py-2 font-semibold text-left';
const td = 'px-3 py-2';
const mono = 'font-mono tabular-nums';

export function PageStandardScoresSection({
  stats,
  block,
  study,
  pageName,
}: {
  stats: PageScoreStat[];
  block: StandardScoresBlock | null;
  /** The page's reliability study: names the minimum of a stat still waiting for its sample counts. */
  study?: ClutchReliabilityStudy | null;
  pageName: string;
}) {
  const rows = pageStandardScoreMethodRows(stats, block, study);
  const threshold = block?.outlier_abs_z ?? 2;
  return (
    <MethodologySection id="standard-scores" title={`Percentiles and z-scores${block?.season ? ` (${block.season})` : ''}`}>
      <p>
        The {pageName} page has a Raw / Percentile / z-score switcher. Raw is the default and shows the page as
        before. The other two views add, for each ranked stat, the player&rsquo;s percentile or z-score among
        qualified players at the same position (guards, forwards or centers), with the league-wide figure in the
        tooltip, and an outlier marker at |z| &ge; {threshold}. The raw view has no outlier markers on this page.
        A stat is ranked only once the reliability study sets its minimum sample and each player&rsquo;s sample is
        published; until then every view shows its raw value. How percentiles, z types and minimums work:{' '}
        <Link href="/players/leaders/methodology/#standard-scores" className="text-indigo-400 underline underline-offset-2">
          Players methodology
        </Link>
        .
      </p>
      {rows.length > 0 ? (
        <div className="relative overflow-x-auto rounded-lg border border-slate-800" role="region" aria-label={`${pageName} percentile status per stat`}>
          <table className="w-full text-xs" data-testid="page-standard-scores-table">
            <thead className="bg-slate-900/80 text-slate-400">
              <tr>
                <th scope="col" className={th}>Stat</th>
                <th scope="col" className={th}>Status</th>
                <th scope="col" className={th}>z type</th>
                <th scope="col" className={th}>Minimum</th>
                <th scope="col" className={th}>Split-half agreement</th>
                <th scope="col" className={th}>Qualified (league)</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/70">
              {rows.map((r) => (
                <tr key={r.key} data-testid={`page-standard-score-row-${r.key}`}>
                  <th scope="row" className={`${td} text-left font-medium text-slate-100`}>{r.label}</th>
                  <td className={td}>{r.statusText}</td>
                  <td className={td}>{r.zType}</td>
                  <td className={`${td} ${mono}`}>{r.minimumText}</td>
                  <td className={`${td} ${mono}`}>{r.splitHalf}</td>
                  <td className={`${td} ${mono}`}>{r.leagueCount === null ? '—' : r.leagueCount.toLocaleString('en-US')}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : (
        <p>The published file has no percentile block yet.</p>
      )}
    </MethodologySection>
  );
}
