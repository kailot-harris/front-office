/**
 * Methodology: percentiles, z-scores and outliers on the Players hub (front-office#384,
 * WNBA port of NBA_analytics#475's LeaderMethodology section 9; convention
 * docs/zscore-convention.md).
 *
 * WNBA has no separate leaders methodology page, so the section sits on /methodology
 * (#standard-scores), next to the Players notes. The table rows come from the published
 * standard_scores blocks, read at build time; no figure is typed in.
 */
import React from 'react';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import type { LeaderCard } from '@/lib/playerLeadersTypes';
import { HIDDEN_BY_DECISION_TEXT, standardScoreMethodRows, type StandardScoreOwnerDecision } from '@/lib/standardScoreDisplay';

/** The published ZS-1 blocks the section reads (same name as NBA's LeaderMethodology type). */
export interface StandardScoresMethodologyData {
  leaders: { cards: Pick<LeaderCard, 'key' | 'label' | 'unit_label'>[]; block: StandardScoresBlock | null } | null;
  projections: StandardScoresBlock | null;
  clutch?: StandardScoresBlock | null;
  defense?: StandardScoresBlock | null;
  /** Stats shown more strictly than their study allows, from the owner decisions file. */
  decisions?: StandardScoreOwnerDecision[];
}

const th = 'px-3 py-2 text-left font-semibold';
const td = 'px-3 py-2 text-slate-300';
const mono = 'font-mono tabular-nums';

export function StandardScoresMethodology({ data }: { data: StandardScoresMethodologyData }) {
  const rows = standardScoreMethodRows(data.leaders, data.projections, {
    clutch: data.clutch ?? null,
    defense: data.defense ?? null,
    decisions: data.decisions,
  });
  const threshold = data.leaders?.block?.outlier_abs_z ?? data.projections?.outlier_abs_z ?? 2;
  const projectionRows = rows.filter((r) => r.source === 'projections');
  const decidedRows = rows.filter((r) => r.statusText === HIDDEN_BY_DECISION_TEXT);
  const pendingRows = rows.filter((r) => r.status === 'pending_335');
  return (
    <>
      <ul className="list-disc pl-5 space-y-2">
        <li>
          <strong className="text-slate-100">Percentile (mid-rank):</strong> 100 &times; (players below the value + half
          of the players tied with it) / players in the group, counting the player. It is never exactly 0 or 100 and is
          shown as a whole-number ordinal (&ldquo;92nd&rdquo;). It follows the raw value: for stats where lower is
          better (turnovers) the figure is not flipped, and the tooltip says so in words.
        </li>
        <li>
          <strong className="text-slate-100">z-score, five types:</strong> <em>standard</em> is (value &minus; group
          mean) / group standard deviation, for stats that are roughly bell-shaped (RAPM, shooting efficiency);{' '}
          <em>square-root scale</em> does the same on the square root of the value, for counts and per-game counts;{' '}
          <em>log-odds scale</em> uses the log-odds of a rate, built from the player&rsquo;s own attempts, for rates near
          0% or 100%; <em>log scale</em> uses the natural log; <em>rank-based</em> turns the percentile into a normal
          score, for skewed indices with no natural scale.
        </li>
        <li>
          <strong className="text-slate-100">Peer groups:</strong> every ranked stat is compared with all qualified
          players this season (the league line) and with qualified players at the same position, guards, forwards or
          centers (the headline). A group with fewer than 10 qualified players publishes no percentile or z-score;
          positions are never merged to make up the number.
        </li>
        <li>
          <strong className="text-slate-100">Minimums from the reliability study:</strong> a stat is ranked once its
          split-half agreement reaches 0.7 at the player&rsquo;s sample; the minimum is the first sample size in the
          study where it does. Between 0.5 and 0.7 it is an <em>early read</em>: the value is shown greyed with the
          words &ldquo;early read&rdquo; and no percentile. Below 0.5 it is hidden: no percentile at all (a leader card
          still shows its raw values).
        </li>
        <li>
          <strong className="text-slate-100">Outlier:</strong> |z| &ge; {threshold}, on the z-score rounded to 2
          decimals, in the player&rsquo;s position group, for ranked stats only. In the percentile and z-score views it
          is marked with a diamond outline, an arrow for the direction and the word &ldquo;Outlier&rdquo;, never colour
          alone. An outlier is a rare value, not a verdict on the player. The raw view keeps the earlier rule and
          badge: projected points, rebounds or assists with |z| &gt; 2.0 against all players.
        </li>
        <li data-testid="standard-scores-switcher">
          <strong className="text-slate-100">Raw, Percentile or z-score:</strong> the Players hub has a Raw /
          Percentile / z-score switcher that defaults to raw values, and the choice is remembered in this browser.
        </li>
        {projectionRows.length > 0 && (
          <li data-testid="standard-scores-projections">
            <strong className="text-slate-100">Projections:</strong> projected points, rebounds, assists and PRA on the
            Players table are ranked and labelled projected. A projection has no observed sample, so no sample gate
            applies; the percentile compares projections with other players&rsquo; projections.
          </li>
        )}
        {decidedRows.length > 0 && (
          <li data-testid="standard-scores-decided">
            <strong className="text-slate-100">{HIDDEN_BY_DECISION_TEXT}:</strong> the study allowed the stat to be
            shown, but we judged it not steady enough, so it gets no percentile. The methodology page for that stat
            gives the figures.
          </li>
        )}
        {pendingRows.length > 0 && (
          <li data-testid="standard-scores-pending">
            <strong className="text-slate-100">Pending:</strong> a stat with no reliability curve yet publishes no percentile or z-score until its study is done.
          </li>
        )}
      </ul>
      {rows.length > 0 && (
        <div className="relative overflow-x-auto rounded-xl border border-slate-800" role="region" aria-label="Percentile status per stat" tabIndex={0}>
          <table className="w-full text-xs" data-testid="standard-scores-table">
            <thead className="bg-slate-900/80 text-slate-400">
              <tr>
                <th scope="col" className={th}>Stat</th>
                <th scope="col" className={th}>Source</th>
                <th scope="col" className={th}>Status</th>
                <th scope="col" className={th}>z type</th>
                <th scope="col" className={th}>Minimum</th>
                <th scope="col" className={th}>Split-half agreement</th>
                <th scope="col" className={th}>Qualified (league)</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/70">
              {rows.map((r) => (
                <tr key={`${r.source}-${r.key}`} data-testid={`standard-score-row-${r.key}`}>
                  <th scope="row" className={`${td} text-left font-medium text-slate-100`}>{r.label}</th>
                  <td className={td}>{SOURCE_TEXT[r.source]}</td>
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
      )}
      <p className="text-xs text-slate-400">
        A ranked stat with 0 qualified players has no percentile yet: nobody has reached its minimum this season.
      </p>
    </>
  );
}

const SOURCE_TEXT: Record<'leaders' | 'projections' | 'clutch' | 'defense', string> = {
  leaders: 'League leaders',
  projections: 'Projections',
  clutch: 'Clutch',
  defense: 'Defense',
};
