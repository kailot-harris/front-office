'use client';
/**
 * League summary grid on /rotations (NBA_analytics#294, Phase 2).
 * Renders a 3x3 grid below the 30 team tiles: 8 Impact cells with direction cues
 * and a centered "Style shifters" diverging chart for the 3 Style stats.
 *
 * Reads league_estimates.json passed from the server page at build time.
 * Shares `?min=` URL state via history.replaceState, preserving basePath,
 * other query params, and hash.
 */
import React, { useEffect, useId, useMemo, useState } from 'react';
import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import type {
  RotationLeagueEstimateRow,
  RotationLeagueEstimatesFile,
  RotationLeagueStatBucket,
  RotationStatKey,
} from '@/lib/types';
import { ROTATION_STAT_META } from '@/lib/rotationsConfig';
import { axisPercent, estimatesAxis } from '@/lib/rotationEstimates';
import {
  LEAGUE_GRID_CELLS,
  LEAGUE_GRID_DEFAULT_VISIBLE,
  LEAGUE_STYLE_STATS,
  ROTATION_LEAGUE_ESTIMATES_MISSING_MESSAGE,
  buildLeaguePlayerShortNames,
  capitaliseStatName,
  formatShortPlayerName,
  impactDirection,
  leagueBucketRows,
  leagueClearCountMessage,
  leagueGridQuery,
  leagueOption,
  leagueRowHref,
  leagueTeamColor,
  parseLeagueMin,
  symmetricStyleAxis,
} from '@/lib/rotationLeagueGrid';
import { formatSigned } from '@/components/rotations/RotationCards';
import { TeamLogo } from '@/components/TeamLogo';

export interface RotationLeagueGridProps {
  /** Built rotations/league_estimates.json, or null when not published yet. */
  leagueEstimates: RotationLeagueEstimatesFile | null;
}

const selectClass =
  'rounded-md border border-slate-700 bg-surface px-2 py-1 text-sm text-slate-100 focus:outline-none focus:ring-2 focus:ring-accent-400';
const linkClass = 'font-medium text-indigo-400 hover:underline';
const drawerToggleClass =
  'flex w-full min-h-[28px] items-center justify-center rounded-md border border-slate-800 bg-surface/50 px-2 py-1 text-xs font-medium text-slate-300 hover:bg-slate-800/60 hover:text-slate-100 focus:outline-none focus:ring-2 focus:ring-accent-400 transition-colors';
const formatCount = (v: number): string => Math.round(v).toLocaleString('en-US');

const STYLE_TAB_LABELS: Partial<Record<RotationStatKey, string>> = {
  ast_rate: 'Assist rate',
  shot_mix: 'Shot mix',
  usage: 'Usage',
};

const resolvePlayerName = (
  shortNames: ReadonlyMap<string, string>,
  id: string,
  fullName: string,
): string => shortNames.get(id) ?? formatShortPlayerName(fullName);

export function RotationLeagueGridFallback() {
  return <p className="text-sm text-slate-400">Loading league summary.</p>;
}

export function RotationLeagueGrid({ leagueEstimates }: RotationLeagueGridProps) {
  if (!leagueEstimates) {
    return (
      <section
        aria-label="League summary"
        className="rounded-xl border border-slate-800 bg-surface-raised/60 p-4 space-y-2"
        data-testid="rotation-league-grid-missing"
      >
        <h2 className="text-lg font-semibold text-slate-100">League summary</h2>
        <p className="text-sm text-slate-400">{ROTATION_LEAGUE_ESTIMATES_MISSING_MESSAGE}</p>
      </section>
    );
  }
  return <LeagueGridBody file={leagueEstimates} />;
}

function LeagueGridBody({ file }: { file: RotationLeagueEstimatesFile }) {
  const searchParams = useSearchParams();
  const paramsKey = searchParams?.toString() ?? '';
  const [min, setMin] = useState<number>(() => parseLeagueMin(searchParams, file));
  const ids = useId();

  useEffect(() => {
    const next = parseLeagueMin(new URLSearchParams(paramsKey), file);
    setMin((cur) => (cur === next ? cur : next));
  }, [paramsKey, file]);

  const updateMin = (nextMin: number) => {
    setMin(nextMin);
    if (typeof window !== 'undefined') {
      const q = leagueGridQuery(window.location.search, nextMin, file);
      // window.location.pathname keeps the deployed basePath (/front-office/nba).
      const path = window.location.pathname;
      window.history.replaceState(
        window.history.state,
        '',
        `${path}${q ? `?${q}` : ''}${window.location.hash}`,
      );
    }
  };

  const option = leagueOption(file, min);
  const shortNames = useMemo(() => buildLeaguePlayerShortNames(file), [file]);

  return (
    <section aria-labelledby={`${ids}-heading`} className="space-y-4" data-testid="rotation-league-grid">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div className="space-y-1">
          <h2 id={`${ids}-heading`} className="text-xl font-bold text-slate-100">
            League summary
          </h2>
          <p className="text-sm text-slate-300">
            {`${file.season} season · Top ${file.top_n} pairings clear of zero per stat, ranked by effect size.`}
          </p>
        </div>

        <label className="flex flex-col gap-1 text-xs text-slate-400" htmlFor={`${ids}-min`}>
          Minutes together
          <select
            id={`${ids}-min`}
            className={selectClass}
            value={String(min)}
            onChange={(e) => updateMin(Number(e.target.value))}
            data-testid="league-grid-min"
          >
            {file.minutes_options.map((m, i) => (
              <option key={m} value={String(m)}>
                {i === file.minutes_options.length - 1 ? `${m}+` : `${m}`}
              </option>
            ))}
          </select>
        </label>
      </div>

      {file.missing_teams.length > 0 && (
        <p className="text-xs text-slate-400" data-testid="league-grid-missing-teams">
          {`Missing teams (not yet in this rollup): ${file.missing_teams.join(', ')}.`}
        </p>
      )}

      <div className="grid grid-cols-1 gap-4 lg:grid-cols-3 lg:items-start" data-testid="league-grid">
        {LEAGUE_GRID_CELLS.map((cell) =>
          cell.kind === 'impact' ? (
            <ImpactCell
              key={cell.stat}
              stat={cell.stat}
              bucket={option?.stats[cell.stat]}
              topN={file.top_n}
              min={min}
              orderClass={cell.orderClass}
              shortNames={shortNames}
            />
          ) : (
            <StyleShiftersCell
              key={cell.stat}
              statsMap={option?.stats}
              topN={file.top_n}
              min={min}
              orderClass={cell.orderClass}
              shortNames={shortNames}
            />
          ),
        )}
      </div>

      <p className="text-xs text-slate-400" data-testid="league-grid-footer">
        {`Only pairings whose bootstrap interval is clear of zero at ${formatCount(min)} minutes together are listed; ranking is by estimated effect size rather than certainty, and Strong marks findings that also clear the multiple-test bar. `}
        <Link href="/rotations/methodology#ranked" className={linkClass}>
          How the ranked list works
        </Link>
      </p>
    </section>
  );
}

function ImpactCell({
  stat,
  bucket,
  topN,
  min,
  orderClass,
  shortNames,
}: {
  stat: RotationStatKey;
  bucket: RotationLeagueStatBucket | undefined;
  topN: number;
  min: number;
  orderClass: string;
  shortNames: ReadonlyMap<string, string>;
}) {
  const headingId = useId();
  const listId = useId();
  const [expanded, setExpanded] = useState(false);

  useEffect(() => {
    setExpanded(false);
  }, [min]);

  const meta = ROTATION_STAT_META[stat];
  const rows = leagueBucketRows(bucket, topN);
  const visibleRows = expanded ? rows : rows.slice(0, LEAGUE_GRID_DEFAULT_VISIBLE);
  const hiddenCount = Math.max(0, rows.length - LEAGUE_GRID_DEFAULT_VISIBLE);
  const totalClear = bucket?.total_clear ?? 0;
  const statusMsg = leagueClearCountMessage(totalClear, topN, min);
  const axis = estimatesAxis(rows);
  const zero = axisPercent(0, axis);

  return (
    <section
      aria-labelledby={headingId}
      className={`rounded-xl border border-slate-800 bg-surface-raised/60 p-4 space-y-3 ${orderClass}`}
      data-testid={`league-cell-${stat}`}
      data-stat={stat}
    >
      <header className="space-y-0.5">
        <h3 id={headingId} className="text-base font-semibold text-slate-100">
          {capitaliseStatName(stat)}
        </h3>
        <p className="text-xs text-slate-400">
          {`${meta.better === 'lower' ? 'Lower is better' : 'Higher is better'} · ${meta.unit}`}
        </p>
      </header>

      {statusMsg && (
        <p className="text-xs text-slate-400" data-testid={`league-cell-status-${stat}`}>
          {statusMsg}
        </p>
      )}

      {visibleRows.length > 0 && (
        <ul id={listId} className="space-y-2">
          {visibleRows.map((row) => (
            <ImpactRow
              key={`${row.team}-${row.player_a_id}-${row.player_b_id}`}
              row={row}
              stat={stat}
              min={min}
              axis={axis}
              zero={zero}
              shortNames={shortNames}
            />
          ))}
        </ul>
      )}

      {hiddenCount > 0 && (
        <button
          type="button"
          onClick={() => setExpanded((v) => !v)}
          aria-expanded={expanded}
          aria-controls={listId}
          className={drawerToggleClass}
          data-testid={`league-cell-toggle-${stat}`}
        >
          {expanded ? 'Show fewer' : `Show ${hiddenCount} more`}
        </button>
      )}
    </section>
  );
}

function ImpactRow({
  row,
  stat,
  min,
  axis,
  zero,
  shortNames,
}: {
  row: RotationLeagueEstimateRow;
  stat: RotationStatKey;
  min: number;
  axis: { lo: number; hi: number };
  zero: number;
  shortNames: ReadonlyMap<string, string>;
}) {
  const dir = impactDirection(stat, row.adjusted);
  const beneficial = dir === 'beneficial';
  const textCue = beneficial ? 'text-emerald-400' : 'text-red-400';
  const barBg = beneficial ? 'bg-emerald-400/75' : 'bg-red-400/75';
  const dotBg = beneficial ? 'bg-emerald-300' : 'bg-red-300';
  const symbol = beneficial ? '▲' : '▼';
  const cueLabel = beneficial ? 'beneficial' : 'detrimental';

  const left = axisPercent(row.interval_low, axis);
  const right = axisPercent(row.interval_high, axis);
  const dot = axisPercent(row.adjusted, axis);

  const playerA = resolvePlayerName(shortNames, row.player_a_id, row.player_a_name);
  const playerB = resolvePlayerName(shortNames, row.player_b_id, row.player_b_name);

  return (
    <li>
      <Link
        href={leagueRowHref(row.team, stat, min)}
        className="block rounded-lg border border-slate-800/80 bg-surface/40 p-2 hover:bg-slate-800/60 transition-colors space-y-1.5"
        data-testid="league-impact-row"
        data-team={row.team}
        data-direction={dir}
      >
        <div className="flex items-start justify-between gap-2">
          <span className="flex items-start gap-2 min-w-0">
            <span className="flex items-center gap-1.5 pt-0.5 shrink-0">
              <TeamLogo team={row.team} size="sm" />
              <span className="font-mono text-xs font-semibold text-slate-200">{row.team}</span>
            </span>
            <span
              className="flex flex-col text-xs font-medium leading-tight text-slate-100 min-w-0"
              title={`${row.player_a_name} and ${row.player_b_name}`}
              data-testid="league-pair-names"
            >
              <span className="truncate">{playerA}</span>
              <span className="truncate">{playerB}</span>
            </span>
          </span>
          <span className="flex items-center gap-1.5 pt-0.5 shrink-0">
            <span className={`text-xs font-semibold ${textCue}`} data-testid="league-direction-cue" aria-label={cueLabel}>
              {symbol}
              <span className="sr-only">{` ${cueLabel}`}</span>
            </span>
            {row.strong && (
              <span
                className="rounded border border-emerald-500/60 px-1.5 py-0.5 text-[10px] font-semibold text-emerald-300"
                data-testid="league-row-strong"
              >
                Strong
              </span>
            )}
          </span>
        </div>

        <div className="flex items-center justify-between gap-2 text-xs">
          <span className="font-mono tabular-nums text-slate-200" data-testid="league-impact-effect">
            {`${formatSigned(row.adjusted)} (${formatSigned(row.interval_low)} to ${formatSigned(row.interval_high)})`}
          </span>
          <span className="tabular-nums text-slate-400 shrink-0">{`${formatCount(row.minutes)} min`}</span>
        </div>

        <div className="relative h-3 w-full" aria-hidden="true" data-testid="league-impact-bar">
          <div
            className="absolute top-0 bottom-0 w-px bg-slate-400"
            style={{ left: `${zero}%` }}
            data-testid="league-impact-zero"
          />
          <div
            className={`absolute top-1 h-1 rounded ${barBg}`}
            style={{ left: `${left}%`, width: `${Math.max(right - left, 1)}%` }}
          />
          <div
            className={`absolute top-0.5 h-2 w-1 -ml-0.5 rounded ${dotBg}`}
            style={{ left: `${dot}%` }}
          />
        </div>
      </Link>
    </li>
  );
}

function StyleShiftersCell({
  statsMap,
  topN,
  min,
  orderClass,
  shortNames,
}: {
  statsMap: Record<RotationStatKey, RotationLeagueStatBucket> | undefined;
  topN: number;
  min: number;
  orderClass: string;
  shortNames: ReadonlyMap<string, string>;
}) {
  const headingId = useId();
  const tabBaseId = useId();
  const [activeStat, setActiveStat] = useState<RotationStatKey>(LEAGUE_STYLE_STATS[0]);

  return (
    <section
      aria-labelledby={headingId}
      className={`rounded-xl border border-slate-800 bg-surface-raised/60 p-4 space-y-3 ${orderClass}`}
      data-testid="league-cell-style"
      data-stat="style"
    >
      <header className="space-y-0.5">
        <h3 id={headingId} className="text-base font-semibold text-slate-100">
          Style shifters
        </h3>
        <p className="text-xs text-slate-400">
          How the team plays differently with a pair together (neither direction is better).
        </p>
      </header>

      <div
        role="tablist"
        aria-label="Style shifter stats"
        className="grid grid-cols-3 gap-1"
        data-testid="league-style-tabs"
      >
        {LEAGUE_STYLE_STATS.map((stat) => {
          const selected = activeStat === stat;
          return (
            <button
              key={stat}
              id={`${tabBaseId}-tab-${stat}`}
              type="button"
              role="tab"
              aria-selected={selected}
              aria-controls={`${tabBaseId}-panel-${stat}`}
              onClick={() => setActiveStat(stat)}
              className={`min-h-[28px] rounded-md border px-2 py-1 text-xs font-medium transition-colors focus:outline-none focus:ring-2 focus:ring-accent-400 ${
                selected
                  ? 'border-slate-600 bg-slate-800 text-slate-100'
                  : 'border-slate-800 bg-surface/40 text-slate-400 hover:bg-slate-800/40 hover:text-slate-200'
              }`}
              data-testid={`league-style-tab-${stat}`}
            >
              {STYLE_TAB_LABELS[stat] ?? capitaliseStatName(stat)}
            </button>
          );
        })}
      </div>

      <div
        id={`${tabBaseId}-panel-${activeStat}`}
        role="tabpanel"
        aria-labelledby={`${tabBaseId}-tab-${activeStat}`}
      >
        <StyleStatBand
          key={activeStat}
          stat={activeStat}
          bucket={statsMap?.[activeStat]}
          topN={topN}
          min={min}
          shortNames={shortNames}
        />
      </div>
    </section>
  );
}

function StyleStatBand({
  stat,
  bucket,
  topN,
  min,
  shortNames,
}: {
  stat: RotationStatKey;
  bucket: RotationLeagueStatBucket | undefined;
  topN: number;
  min: number;
  shortNames: ReadonlyMap<string, string>;
}) {
  const listId = useId();
  const [expanded, setExpanded] = useState(false);

  useEffect(() => {
    setExpanded(false);
  }, [min]);

  const rows = leagueBucketRows(bucket, topN);
  const visibleRows = expanded ? rows : rows.slice(0, LEAGUE_GRID_DEFAULT_VISIBLE);
  const hiddenCount = Math.max(0, rows.length - LEAGUE_GRID_DEFAULT_VISIBLE);
  const totalClear = bucket?.total_clear ?? 0;
  const statusMsg = leagueClearCountMessage(totalClear, topN, min);
  const axis = symmetricStyleAxis(rows);
  const zero = axisPercent(0, axis);

  return (
    <div className="space-y-2" data-testid={`league-style-stat-${stat}`}>
      <div className="flex items-baseline justify-between gap-2">
        <h4 className="text-xs font-semibold text-slate-200">{capitaliseStatName(stat)}</h4>
        <span className="text-[11px] text-slate-400">{ROTATION_STAT_META[stat].unit}</span>
      </div>

      {statusMsg && (
        <p className="text-xs text-slate-400" data-testid={`league-style-status-${stat}`}>
          {statusMsg}
        </p>
      )}

      {visibleRows.length > 0 && (
        <>
          <div
            className="relative rounded border border-slate-800/70 bg-surface/40 px-1 py-1.5 space-y-1"
            aria-hidden="true"
            data-testid={`league-style-chart-${stat}`}
          >
            <div
              className="absolute top-0 bottom-0 w-px bg-slate-400"
              style={{ left: `${zero}%` }}
              data-testid="league-style-zero"
            />
            {visibleRows.map((row) => {
              const color = leagueTeamColor(row.team);
              const left = axisPercent(row.interval_low, axis);
              const right = axisPercent(row.interval_high, axis);
              const dot = axisPercent(row.adjusted, axis);
              return (
                <div key={`${row.team}-${row.player_a_id}-${row.player_b_id}`} className="relative h-2.5 w-full">
                  <div
                    className="absolute top-1 h-0.5 rounded"
                    style={{
                      left: `${left}%`,
                      width: `${Math.max(right - left, 1)}%`,
                      backgroundColor: color,
                      opacity: 0.75,
                    }}
                  />
                  <div
                    className="absolute top-0.5 h-1.5 w-1.5 -ml-[3px] rounded-full"
                    style={{ left: `${dot}%`, backgroundColor: color }}
                    data-testid="league-style-dot"
                    data-team={row.team}
                    data-color={color}
                  />
                </div>
              );
            })}
          </div>

          <ul id={listId} className="space-y-1.5">
            {visibleRows.map((row) => {
              const color = leagueTeamColor(row.team);
              const playerA = resolvePlayerName(shortNames, row.player_a_id, row.player_a_name);
              const playerB = resolvePlayerName(shortNames, row.player_b_id, row.player_b_name);
              return (
                <li key={`${row.team}-${row.player_a_id}-${row.player_b_id}`}>
                  <Link
                    href={leagueRowHref(row.team, stat, min)}
                    className="flex items-start justify-between gap-2 rounded px-1.5 py-1 text-xs text-slate-200 hover:bg-slate-800/60 transition-colors"
                    data-testid="league-style-row"
                    data-team={row.team}
                    data-stat={stat}
                  >
                    <span className="flex items-start gap-1.5 min-w-0">
                      <span className="flex items-center gap-1.5 pt-0.5 shrink-0">
                        <span
                          className="inline-block h-2 w-2 rounded-full shrink-0"
                          style={{ backgroundColor: color }}
                          aria-hidden="true"
                        />
                        <span className="font-mono font-semibold text-slate-200">{row.team}</span>
                      </span>
                      <span
                        className="flex flex-col leading-tight text-slate-200 min-w-0"
                        title={`${row.player_a_name} and ${row.player_b_name}`}
                        data-testid="league-pair-names"
                      >
                        <span className="truncate">{playerA}</span>
                        <span className="truncate">{playerB}</span>
                      </span>
                    </span>
                    <span className="flex flex-col items-end leading-tight font-mono tabular-nums shrink-0">
                      <span className="text-slate-200">
                        {`${formatSigned(row.adjusted)} (${formatSigned(row.interval_low)} to ${formatSigned(row.interval_high)})`}
                      </span>
                      <span className="text-[11px] text-slate-400">{`${formatCount(row.minutes)}m`}</span>
                    </span>
                  </Link>
                </li>
              );
            })}
          </ul>

          {hiddenCount > 0 && (
            <button
              type="button"
              onClick={() => setExpanded((v) => !v)}
              aria-expanded={expanded}
              aria-controls={listId}
              className={drawerToggleClass}
              data-testid={`league-style-toggle-${stat}`}
            >
              {expanded ? 'Show fewer' : `Show ${hiddenCount} more`}
            </button>
          )}
        </>
      )}
    </div>
  );
}
