'use client';

/**
 * Coverage defender figures for one corner or safety (front-office#341, NF-3), for the player
 * panel: deterrence (targets per 100 estimated pass snaps) and contest (completion rate and
 * yards per target allowed), each against the norm for his position.
 *
 * Never colour alone: a shown difference carries a signed number and a ▲/▼ glyph. Early reads
 * are greyed with a dashed border and labelled "Early read" with the sample; withheld figures
 * are greyed with a dotted border, labelled "Withheld" with the sample, and show only the norm.
 * The percentile is shown for ranked figures; the z-score only in the tooltip.
 */
import React from 'react';
import {
  COVERAGE_KIND,
  COVERAGE_LABEL,
  COVERAGE_STATS,
  GROUP_LABEL,
  allWithheld,
  coverageSentence,
  coverageTierLabel,
  coverageTooltip,
  directionGlyph,
  formatCoverageDifference,
  formatCoverageValue,
  ordinal,
  withheldReason,
  type CoverageFile,
  type CoverageStat,
} from '@/lib/coverageDefenders';

const TIER_BOX: Record<string, string> = {
  ranked: 'border-solid border-slate-600',
  early_read: 'border-dashed border-slate-600 opacity-90',
  hidden: 'border-dotted border-slate-600',
};

function FigureRow({ file, stat }: { file: CoverageFile; stat: CoverageStat }) {
  const f = file.figures[stat];
  const shown = f.tier !== 'hidden' && f.value !== null && f.difference !== null;
  return (
    <li
      className={`rounded-lg border p-2.5 ${TIER_BOX[f.tier]}`}
      data-testid="coverage-figure"
      data-stat={stat}
      data-tier={f.tier}
      title={coverageTooltip(stat, f, file.position)}
    >
      <div className="flex items-baseline justify-between gap-2">
        <span className="text-xs text-slate-300">
          <span className="block text-[11px] uppercase tracking-wider text-slate-400">{COVERAGE_KIND[stat]}</span>
          {COVERAGE_LABEL[stat]}
        </span>
        {shown ? (
          <span className={`text-right font-mono ${f.tier === 'early_read' ? 'text-slate-300' : 'text-slate-100'}`}>
            <span className="block text-sm font-bold">{formatCoverageValue(f.value as number, stat)}</span>
            <span className="block text-[11px]">
              <span aria-hidden="true">{directionGlyph(f.difference)} </span>
              {formatCoverageDifference(f.difference as number, stat)} vs norm
            </span>
          </span>
        ) : (
          <span className="text-right text-xs text-slate-400">Withheld</span>
        )}
      </div>
      <div className="mt-1 flex flex-wrap justify-between gap-x-3 text-[11px] text-slate-400">
        <span data-testid="coverage-tier-label">{coverageTierLabel(f)}</span>
        <span>
          {GROUP_LABEL[file.position].many} norm {f.norm !== null ? formatCoverageValue(f.norm, stat) : '—'}
        </span>
        {f.tier === 'ranked' && f.percentile !== null ? <span>{ordinal(f.percentile)} pct.</span> : null}
      </div>
      {!shown ? <p className="mt-1 text-[11px] text-slate-400">{withheldReason(f)}.</p> : null}
      <p className="sr-only">{coverageSentence(stat, f, file.position)}</p>
    </li>
  );
}

export interface CoveragePanelProps {
  file: CoverageFile;
}

export function CoveragePanel({ file }: CoveragePanelProps) {
  const group = GROUP_LABEL[file.position];
  return (
    <div className="space-y-3" data-testid="coverage-panel" data-player={file.player_id}>
      <p className="text-xs text-slate-400" data-testid="coverage-sample">
        {file.season} season through week {file.through_week}: {file.games} games, {file.defense_snaps} defensive snaps (about{' '}
        {file.pass_snaps_estimated} on pass plays), {file.targets} targets. Compared with every {group.one} this season.
      </p>
      {allWithheld(file) ? (
        <p className="rounded-md border border-dotted border-slate-600 p-2 text-xs text-slate-300" data-testid="coverage-withheld-note">
          {COVERAGE_STATS.every((s) => file.figures[s].min_early_read === null)
            ? 'None of these measures is reliable enough to show this season: the split-half check did not reach 0.5 agreement at any sample size, so his values are withheld'
            : 'His samples are below the reliability minimums, so his values are withheld'}
          ; only the {group.many}&apos; norms are shown.
        </p>
      ) : null}
      <ul className="space-y-2">
        {COVERAGE_STATS.map((s) => (
          <FigureRow key={s} file={file} stat={s} />
        ))}
      </ul>
      <div className="text-xs text-slate-400" data-testid="coverage-legend">
        <p>
          <span aria-hidden="true">▲ </span>above the {group.one} norm · <span aria-hidden="true">▼ </span>below · dashed border:
          early read, unranked · dotted border: withheld.
        </p>
        <ul className="mt-2 list-disc space-y-0.5 pl-4" data-testid="coverage-limits">
          {file.limits.map((l) => (
            <li key={l}>{l}</li>
          ))}
        </ul>
      </div>
    </div>
  );
}

export default CoveragePanel;
