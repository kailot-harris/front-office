'use client';

/**
 * Player content for the shared detail panel (front-office#285, spec decision 9).
 *
 * It replaces the per-page player cards: the Players page's inline shot-chart row,
 * and the selected-player cards on Play Style, Clutch and Defense. Every section is
 * built from a published payload (see playerDetailData.ts) and is left out when the
 * player has no data for it. The panel is 480px wide on desktop, so everything is one
 * column; PANEL_REFLOW_CSS folds the shared components' wide-page grids back.
 */
import React, { useState } from 'react';
import Link from 'next/link';
import { Activity, AlertCircle, BarChart3, Crosshair, Flame, Loader2, Shield, TrendingUp } from 'lucide-react';
import { DetailPanel } from '@/components/fo-shared/DetailPanel';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { SkillFingerprintPolygon } from '@/components/SkillFingerprintPolygon';
import { ClutchShotBreakdownCard } from '@/components/ClutchShotBreakdownCard';
import { ClutchDefensePanel, formatSignedPct } from '@/components/ClutchDefensePanel';
import { MatchupHeatmap } from '@/components/MatchupHeatmap';
import { gatedDefenseValue, type GatedDefenseValue } from '@/lib/defenseTypes';
import { CLUTCH_MIN_FGA, computeClutchCiBounds, type ConfidenceLevel } from '@/lib/clutchTypes';
import { PeerCompCard } from '@/components/PeerCompCard';
import { NBA_TEAMS_METADATA } from '@/lib/teams';
import { PlayerShotsSection } from '@/components/playerDetail/PlayerShotsSection';
import { usePlayerDetailData, type PlayerDetail } from '@/components/playerDetail/playerDetailData';
import { WPA_PART_LABELS, formatWins, wpaGap, wpaGameHref } from '@/lib/wpaTypes';
import { OutlierMarker, percentileHeaderLabel } from '@/components/fo-shared';
import {
  CLUTCH_SCORE_STATS,
  DEFENSE_SCORE_STATS,
  PROJECTION_STATS,
  pageStatScore,
  positionHeaderLabel,
  positionPeerLabel,
  projectionScore,
  rawOutlierMarker,
  type PageScoreStat,
} from '@/lib/standardScoreDisplay';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import { ScoreCell, useScoreView } from '@/components/fo-shared/ScoreViewContext';

const ONE_COL = 'grid-template-columns:repeat(1,minmax(0,1fr))';
const PANEL_REFLOW_CSS = `
.fo-player-panel .md\\:grid-cols-2,.fo-player-panel .md\\:grid-cols-3,.fo-player-panel .md\\:grid-cols-12,
.fo-player-panel .lg\\:grid-cols-12{${ONE_COL}}
.fo-player-panel .lg\\:grid-cols-6{grid-template-columns:repeat(3,minmax(0,1fr))}
.fo-player-panel .lg\\:col-span-4,.fo-player-panel .lg\\:col-span-8{grid-column:auto}
`;

const plain = (v: number | null | undefined) => (v == null ? 'N/A' : `${v}`);

/** True when a clutch profile meets the sample minimum (same rule as the Clutch page). */
const isQualified = (p: { qualified: boolean; clutchFga: number }) =>
  p.qualified === true && p.clutchFga >= CLUTCH_MIN_FGA;

function Section({
  id,
  title,
  icon,
  children,
}: {
  id: string;
  title: string;
  icon?: React.ReactNode;
  children: React.ReactNode;
}) {
  const headingId = `player-section-${id}-title`;
  return (
    <section aria-labelledby={headingId} data-testid={`player-section-${id}`} className="space-y-3">
      <h3 id={headingId} className="text-xs font-semibold uppercase tracking-wider text-zinc-300 flex items-center gap-1.5">
        {icon}
        {title}
      </h3>
      {children}
    </section>
  );
}

function Tile({ label, value, tone, title }: { label: React.ReactNode; value: React.ReactNode; tone?: string; title?: string }) {
  return (
    <div className="px-2.5 py-2 rounded-xl bg-zinc-950/80 border border-zinc-800 text-center min-w-0">
      <div className="text-[11px] text-zinc-400 font-medium" title={title}>
        {label}
      </div>
      <div className={`text-base font-bold ${tone ?? 'text-zinc-100'}`}>{value}</div>
    </div>
  );
}

/**
 * Percentile and z views on the Clutch and Defense pages (front-office#383): one line per
 * stat in the section that is ranked or an early read, with the shared tooltip. Raw view,
 * or no such stat: nothing (the tiles above stay as they are).
 */
function SectionScores({
  stats,
  block,
  row,
  position,
  testId,
}: {
  stats: PageScoreStat[];
  block: StandardScoresBlock | null;
  row: object;
  position: string | null | undefined;
  testId: string;
}) {
  const { view } = useScoreView();
  if (view === 'raw' || !block) return null;
  const shown = stats.filter((s) => {
    const status = block.stats?.[s.key]?.status;
    return status === 'ranked' || status === 'early_read';
  });
  if (shown.length === 0) return null;
  return (
    <div className="p-3 rounded-xl bg-zinc-950/60 border border-zinc-800/80 space-y-1.5" data-testid={testId}>
      <p className="text-[11px] text-zinc-400 font-medium">
        {view === 'z' ? 'z-score' : 'Percentile'} among {positionPeerLabel(position)}
      </p>
      <ul className="space-y-1 text-xs text-zinc-300">
        {shown.map((s) => (
          <li key={s.key} className="flex items-center justify-between gap-2" data-testid={`${testId}-${s.key}`}>
            <span>{s.label}</span>
            <ScoreCell {...pageStatScore(row, block, s, position)} view={view} testId={`${testId}-${s.key}-cell`} />
          </li>
        ))}
      </ul>
    </div>
  );
}

function RatingSection({ detail }: { detail: PlayerDetail }) {
  const proj = detail.projection;
  const dna = detail.dna?.profile;
  // Raw / Percentile / z-score (front-office#383); raw on pages without the switcher.
  const { view, pageStyles } = useScoreView();
  if (!proj && detail.rating === null) return null;
  // Raw view keeps today's rule (is_outlier), as on the table (owner, 2026-12-10).
  const rawMarker = proj ? rawOutlierMarker(proj) : null;
  const marker = rawMarker ? (
    <OutlierMarker z={rawMarker.z} peerLabel={rawMarker.peerLabel} outlierAbsZ={detail.projectionScores?.outlier_abs_z ?? 2} withStyles={!pageStyles} />
  ) : null;
  return (
    <Section id="rating" title="Rating & projection" icon={<BarChart3 className="w-3.5 h-3.5 text-orange-400" />}>
      {proj && (
        <p className="text-xs text-zinc-400">
          Projected {proj.proj_games.toFixed(1)} games · {proj.proj_mpg.toFixed(1)} MPG
          {view === 'raw' && marker && <span className="ml-2 inline-flex align-middle">{marker}</span>}
        </p>
      )}
      <div className="grid grid-cols-4 gap-2">
        {proj && <Tile label="PTS" value={proj.proj_pts.toFixed(1)} />}
        {proj && <Tile label="REB" value={proj.proj_reb.toFixed(1)} />}
        {proj && <Tile label="AST" value={proj.proj_ast.toFixed(1)} />}
        {detail.rating !== null && <Tile label="INDEX" value={detail.rating} tone="text-sky-200" title="Play style overall rating" />}
      </div>
      {proj && (
        <dl className="grid grid-cols-2 gap-x-4 gap-y-1 text-xs text-zinc-300">
          <dt className="text-zinc-400">Season totals</dt>
          <dd className="font-mono text-right">
            {proj.proj_pts_total.toFixed(0)} PTS · {proj.proj_reb_total.toFixed(0)} REB · {proj.proj_ast_total.toFixed(0)} AST
          </dd>
          <dt className="text-zinc-400">p10-p90 PTS</dt>
          <dd className="font-mono text-right">
            {proj.pts_p10.toFixed(1)} - {proj.pts_p90.toFixed(1)}
          </dd>
          {view === 'raw' && (
            <>
              <dt className="text-zinc-400">PRA z-score</dt>
              <dd className="font-mono text-right">{proj.pra_zscore > 0 ? `+${proj.pra_zscore.toFixed(2)}` : proj.pra_zscore.toFixed(2)}</dd>
              <dt className="text-zinc-400">Status</dt>
              <dd className="text-right" data-testid="player-panel-status">
                {marker ? <span className="inline-flex justify-end">{marker}</span> : 'Normal'}
              </dd>
            </>
          )}
        </dl>
      )}
      {proj && view !== 'raw' && (
        <table className="w-full text-xs text-zinc-300" data-testid="player-projection-percentiles">
          <caption className="text-left text-[11px] text-zinc-400 pb-1">
            {view === 'z'
              ? `${percentileHeaderLabel('players at the same position (G, F or C)', detail.projectionScores?.season, 'projection').replace('Projected percentile', 'Projected z-score')}. Open a figure for its percentile, league line and outlier note (|z| ≥ 2).`
              : `${positionHeaderLabel(detail.projectionScores?.season, 'projection')}. Open a figure for its z-score, league line and outlier note (|z| ≥ 2).`}
          </caption>
          <thead className="sr-only">
            <tr>
              <th scope="col">Stat</th>
              <th scope="col">{view === 'z' ? 'Projected value and z-score' : 'Projected value and percentile'}</th>
            </tr>
          </thead>
          <tbody>
            {PROJECTION_STATS.map((s) => (
              <tr key={s.key} className="border-t border-zinc-800/70">
                <th scope="row" className="w-12 py-1 pr-3 text-left font-normal text-zinc-400">
                  {s.label}
                </th>
                <td className="py-1 text-left">
                  <ScoreCell {...projectionScore(proj, detail.projectionScores, s.key)} view={view} testId={`player-panel-${s.key}`} />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      {!proj && dna && (
        <p className="text-xs text-zinc-400">
          {dna.projMpg} MPG projected · {dna.projPts} PTS · {dna.projReb} REB · {dna.projAst} AST
        </p>
      )}
    </Section>
  );
}

function DnaSection({ detail, onOpenPlayer }: { detail: PlayerDetail; onOpenPlayer?: (id: string) => void }) {
  if (!detail.dna) return null;
  const { profile, window } = detail.dna;
  const rapmLabel = window.rapmSeason ? `dRAPM: ${window.rapmSeason} fit` : null;
  const season = window.season ?? 'current-season';
  const sv = profile.skillVector;
  const cell = (label: string, v: number | null) => (
    <div className="flex justify-between">
      <span>{label}</span> <span className="font-mono text-sky-400">{v ?? '—'}</span>
    </div>
  );
  return (
    <Section id="dna" title="Play Style" icon={<Crosshair className="w-3.5 h-3.5 text-sky-400" />}>
      <p className="text-sm font-semibold text-sky-400">{profile.archetype ?? 'Insufficient data'}</p>
      <SkillFingerprintPolygon categoryScores={profile.categoryScores} playerName={profile.playerName} />
      {rapmLabel && (
        <p className="text-[11px] text-zinc-400" data-testid="drapm-season-label">
          Defense category includes {rapmLabel}.
        </p>
      )}
      <div className="flex items-center justify-between">
        <h4 className="text-xs font-semibold text-zinc-400 flex items-center gap-1.5">
          <Activity className="w-3.5 h-3.5 text-sky-400" />
          Top Current-Season Stylistic Peers (Cosine Metric)
        </h4>
        <span className="text-[11px] text-zinc-400">{season} Peers</span>
      </div>
      {profile.peerComps.length === 0 ? (
        <div className="text-xs text-zinc-400 p-3 rounded-xl border border-zinc-800/80 bg-zinc-900/60">
          No similar players: this player has no {season} box-score data to compare.
        </div>
      ) : (
        <div className="space-y-2" data-testid="player-peers">
          {profile.peerComps.map((twin, idx) => (
            <PeerCompCard key={twin.playerId} twin={twin} rank={idx + 1} onOpenPlayer={onOpenPlayer} />
          ))}
        </div>
      )}
      <div className="p-3 rounded-xl bg-zinc-950/60 border border-zinc-800/80">
        <h4 className="text-xs font-semibold text-zinc-300 uppercase tracking-wider mb-2 flex items-center gap-1.5">
          <BarChart3 className="w-3.5 h-3.5 text-sky-400" />
          15-Dimensional Skill Vector Breakdown
        </h4>
        <div className="grid grid-cols-2 gap-2 text-xs">
          <div className="p-2 rounded-lg bg-zinc-900/60 border border-zinc-800">
            <div className="text-zinc-400 font-medium mb-1">Finishing</div>
            <div className="text-[11px] text-zinc-300 space-y-0.5">
              {cell('Rim FG%:', sv.rim_fg)}
              {cell('Dunk Freq:', sv.dunks)}
              {cell('Paint Touches:', sv.paint_touches)}
            </div>
          </div>
          <div className="p-2 rounded-lg bg-zinc-900/60 border border-zinc-800">
            <div className="text-zinc-400 font-medium mb-1">Shooting</div>
            <div className="text-[11px] text-zinc-300 space-y-0.5">
              {cell('C&S 3PT%:', sv.cns_3p)}
              {cell('Pull-Up 3PT%:', sv.pullup_3p)}
              {cell('FT%:', sv.ft_pct)}
            </div>
          </div>
          <div className="p-2 rounded-lg bg-zinc-900/60 border border-zinc-800">
            <div className="text-zinc-400 font-medium mb-1">Playmaking</div>
            <div className="text-[11px] text-zinc-300 space-y-0.5">
              {cell('Assist%:', sv.ast_pct)}
              {cell('Drive Ast%:', sv.drive_ast)}
              {cell('TOV Control:', sv.tov_control)}
            </div>
          </div>
          <div className="p-2 rounded-lg bg-zinc-900/60 border border-zinc-800">
            <div className="text-zinc-400 font-medium mb-1">
              Defense &amp; Glass
              {rapmLabel && <span className="ml-1.5 text-[10px] text-zinc-400 font-mono">{rapmLabel}</span>}
            </div>
            <div className="text-[11px] text-zinc-300 space-y-0.5">
              {cell('Switchability:', sv.switchability)}
              {cell('Rim Protect:', sv.rim_protection)}
              {cell('Perimeter Havoc:', sv.perimeter_havoc)}
              {cell(`D-RAPM${window.rapmSeason ? ` (${window.rapmSeason} fit)` : ''}:`, sv.d_rapm)}
            </div>
          </div>
        </div>
      </div>
    </Section>
  );
}

function ClutchSection({ detail }: { detail: PlayerDetail }) {
  const [confidenceLevel, setConfidenceLevel] = useState<ConfidenceLevel>(95);
  if (!detail.clutch) return null;
  const { profile, minDefGames, usciRangeText } = detail.clutch;
  const qualified = isQualified(profile);
  return (
    <Section id="clutch" title="Clutch" icon={<Flame className="w-3.5 h-3.5 text-rose-400" />}>
      <p className="text-xs text-zinc-400">
        {profile.clutchMpg != null ? `${profile.clutchMpg} Clutch MPG` : 'N/A'} ·{' '}
        {profile.clutchUsgPct != null ? `${profile.clutchUsgPct}% USG` : 'N/A'}
      </p>
      <p className="text-sm font-semibold text-rose-400 flex items-center gap-1.5">
        <Flame className="w-4 h-4" />
        {qualified
          ? `${profile.clutchRank != null ? `#${profile.clutchRank} USCI · ` : ''}${profile.clutchArchetype ?? ''}`
          : `Unranked: ${profile.clutchFga} of the ${CLUTCH_MIN_FGA} clutch FGA needed`}
      </p>
      <div className="grid grid-cols-3 gap-2">
        <div data-testid="clutch-fga-badge" className="contents">
          <Tile label="CLUTCH FGA" value={profile.clutchFga} />
        </div>
        <Tile label="USCI" value={profile.usciScore != null ? profile.usciScore : 'N/A'} tone="text-rose-400" title={usciRangeText} />
        <Tile label="CLUTCH TS%" value={profile.clutchTsPct != null ? `${profile.clutchTsPct}%` : 'N/A'} />
        <Tile
          label="TS DELTA"
          value={profile.tsDelta != null ? (profile.tsDelta >= 0 ? `+${profile.tsDelta}%` : `${profile.tsDelta}%`) : 'N/A'}
          tone={profile.tsDelta != null && profile.tsDelta >= 0 ? 'text-emerald-400' : 'text-rose-400'}
        />
        <Tile label="c-dWPA" value={formatSignedPct(profile.cDwpa)} tone="text-rose-200" />
      </div>
      <SectionScores
        stats={CLUTCH_SCORE_STATS}
        block={detail.clutch.scores ?? null}
        row={profile}
        position={profile.position}
        testId="player-panel-clutch-scores"
      />
      <ClutchShotBreakdownCard breakdown={profile.shotBreakdown} />
      <ClutchDefensePanel
        profile={profile}
        confidenceLevel={confidenceLevel}
        onConfidenceLevelChange={setConfidenceLevel}
        minDefGames={minDefGames}
      />
      <ul className="space-y-2 text-xs font-semibold text-zinc-300">
        <li className="p-3 rounded-xl bg-zinc-950/60 border border-zinc-800/80 flex items-center gap-1.5">
          <Crosshair className="w-3.5 h-3.5 text-rose-400" />
          Unassisted FGM%: {profile.unassistedFgmPct != null ? `${profile.unassistedFgmPct}%` : 'N/A'}
        </li>
        <li className="p-3 rounded-xl bg-zinc-950/60 border border-zinc-800/80 flex items-center gap-1.5">
          <Activity className="w-3.5 h-3.5 text-sky-400" />
          Turnover Fragility:{' '}
          {profile.tovFragility != null ? (profile.tovFragility > 0 ? `+${profile.tovFragility}%` : `${profile.tovFragility}%`) : 'N/A'}
        </li>
        <li className="p-3 rounded-xl bg-zinc-950/60 border border-zinc-800/80 flex items-center gap-1.5">
          <Shield className="w-3.5 h-3.5 text-emerald-400" />
          Clutch dWPA:{' '}
          {(() => {
            const b = computeClutchCiBounds(profile.cDwpaHybrid, confidenceLevel);
            if (b) return `${formatSignedPct(b.est)} (±${b.moe.toFixed(2)}%)`;
            return formatSignedPct(profile.cDwpa);
          })()}
        </li>
      </ul>
    </Section>
  );
}

/**
 * One reliability-gated defense figure (front-office#336): the value when ranked, the
 * value greyed with "early read" and its sample when 0.5 to 0.7, and "Not enough data
 * yet this season" when hidden. Nothing stands in for a hidden value.
 */
function GatedDefenseRow({
  label,
  gated,
  testId,
  icon,
}: {
  label: React.ReactNode;
  gated: GatedDefenseValue;
  testId: string;
  icon: React.ReactNode;
}) {
  return (
    <li
      className="p-3 rounded-xl bg-zinc-950/60 border border-zinc-800/80 flex flex-wrap items-center gap-1.5"
      data-testid={testId}
      data-reliability={gated.status}
    >
      {icon}
      {label}:{' '}
      <span className={gated.status === 'ranked' ? 'text-zinc-100' : 'text-zinc-500 font-normal'}>{gated.text}</span>
      {gated.note && <span className="text-[11px] text-zinc-500 font-normal">({gated.note})</span>}
    </li>
  );
}

function DefenseSection({ detail }: { detail: PlayerDetail }) {
  if (!detail.defense) return null;
  const { profile, window } = detail.defense;
  const rapmLabel = window.rapmSeason ? `${window.rapmSeason} fit` : null;
  const rim = gatedDefenseValue(profile, 'rimDeterrenceIndex');
  const dRapm = gatedDefenseValue(profile, 'dRapm');
  return (
    <Section id="defense" title="Defense" icon={<Shield className="w-3.5 h-3.5 text-emerald-400" />}>
      <p className="text-xs text-zinc-400">{profile.projMpg} MPG Rotation</p>
      <p className="text-sm font-semibold text-emerald-400 flex items-center gap-1.5">
        <Shield className="w-4 h-4" /> {profile.defensiveRole ?? 'N/A (no current-season sample)'}
      </p>
      <div className="grid grid-cols-2 gap-2">
        <Tile label="H_VERS" value={plain(profile.versatilityScore)} tone="text-emerald-400" />
        <Tile label="POA NAV" value={plain(profile.poaNavigation)} tone="text-zinc-200" />
      </div>
      <ul className="space-y-2 text-xs font-semibold text-zinc-300">
        <GatedDefenseRow
          label="Rim shot share shift (on the floor minus off, same games)"
          gated={rim}
          testId="player-panel-defense-rim"
          icon={<Crosshair className="w-3.5 h-3.5 text-emerald-400" />}
        />
        <GatedDefenseRow
          label={<>D-RAPM{rapmLabel && <span className="text-[10px] text-emerald-400"> ({rapmLabel})</span>}</>}
          gated={dRapm}
          testId="player-panel-defense-drapm"
          icon={<Shield className="w-3.5 h-3.5 text-emerald-400" />}
        />
      </ul>
      <SectionScores
        stats={DEFENSE_SCORE_STATS}
        block={detail.defense.scores ?? null}
        row={profile}
        position={profile.position}
        testId="player-panel-defense-scores"
      />
      {profile.matchupDist ? (
        <MatchupHeatmap dist={profile.matchupDist} playerName={profile.playerName} />
      ) : (
        <div className="p-3 rounded-xl border border-zinc-800/80 bg-zinc-950/60 text-xs text-zinc-400">
          Matchup distribution: N/A (no observed current-season matchup events for this player).
        </div>
      )}
      <ul className="space-y-2 text-xs font-semibold text-zinc-300">
        <li className="p-3 rounded-xl bg-zinc-950/60 border border-zinc-800/80 flex items-center gap-1.5">
          <Activity className="w-3.5 h-3.5 text-sky-400" />
          Screen Navigation: {profile.poaNavigation == null ? 'N/A' : `${profile.poaNavigation} / 100`}
        </li>
        <li className="p-3 rounded-xl bg-zinc-950/60 border border-zinc-800/80 flex items-center gap-1.5">
          <Shield className="w-3.5 h-3.5 text-indigo-400" />
          Shannon Entropy (H<sub>v</sub>): {plain(profile.versatilityScore)}
        </li>
      </ul>
    </Section>
  );
}

/**
 * Season win probability added (front-office#343). Owner's reliability rule: an
 * early read is greyed and labelled with its sample count; below the early-read
 * minimum the values are withheld and only the sample count is shown.
 */
function WpaSection({ detail }: { detail: PlayerDetail }) {
  if (!detail.wpa) return null;
  const { rows, minimums, sampleUnit, season, throughDate } = detail.wpa;
  return (
    <Section id="wpa" title={`Win probability added, ${season}`} icon={<TrendingUp className="w-3.5 h-3.5 text-amber-400" />}>
      {rows.map(({ row, tier }) => (
        <div key={row.team} className="space-y-2" data-testid="player-wpa-row" data-tier={tier}>
          {rows.length > 1 && <p className="text-xs font-semibold text-zinc-300">With {row.team}</p>}
          {tier === 'hidden' ? (
            <p className="text-xs text-zinc-300 p-3 rounded-xl border border-zinc-800/80 bg-zinc-950/60" data-testid="player-wpa-withheld">
              Withheld: {(row.sample_count ?? 0).toLocaleString('en-US')} {sampleUnit} through {throughDate}
              {minimums.early_read !== null
                ? `, below the ${minimums.early_read.toLocaleString('en-US')} needed for an early read.`
                : '; no sample size reaches the reliability bar yet.'}
            </p>
          ) : (
            <>
              <p className="text-xs text-zinc-300">
                {tier === 'early_read' && (
                  <span className="mr-1.5 inline-flex px-1.5 py-0.5 rounded border border-dashed border-zinc-500 font-semibold">
                    Early read · unranked
                  </span>
                )}
                {formatWins(row.wpa_total)} wins of win probability while on the floor, {row.games} games,{' '}
                {(row.sample_count ?? 0).toLocaleString('en-US')} {sampleUnit}, through {throughDate}.
              </p>
              <div className={`grid grid-cols-3 gap-2 ${tier === 'early_read' ? 'border-l-2 border-dashed border-zinc-600 pl-2' : ''}`}>
                <Tile label="TOTAL" value={formatWins(row.wpa_total)} tone="text-zinc-100" />
                <Tile label={WPA_PART_LABELS.offense} value={formatWins(row.wpa_offense)} tone="text-zinc-200" />
                <Tile label={WPA_PART_LABELS.defense_events} value={formatWins(row.wpa_defense_events)} tone="text-zinc-200" />
                <Tile label={WPA_PART_LABELS.defense_shared} value={formatWins(row.wpa_defense_shared)} tone="text-zinc-200" />
                <Tile label={WPA_PART_LABELS.neutral} value={formatWins(row.wpa_neutral_total)} tone="text-zinc-200" />
                <Tile label={WPA_PART_LABELS.gap} value={formatWins(wpaGap(row))} tone="text-zinc-200" />
              </div>
              <p className="text-[11px] text-zinc-400">
                Neutral parts: {WPA_PART_LABELS.offense} {formatWins(row.wpa_neutral_offense)} ·{' '}
                {WPA_PART_LABELS.defense_events} {formatWins(row.wpa_neutral_defense_events)} ·{' '}
                {WPA_PART_LABELS.defense_shared} {formatWins(row.wpa_neutral_defense_shared)}. Percentile pending
                (front-office#344).
              </p>
              {row.top_games.length > 0 && (
                <div>
                  <h4 className="text-xs font-semibold text-zinc-300 mb-1">Biggest games</h4>
                  <ul className="space-y-1 text-xs" data-testid="player-wpa-games">
                    {row.top_games.map((g) => (
                      <li key={g.game_id} className="flex justify-between gap-2">
                        <Link href={wpaGameHref(g.game_id)} className="text-zinc-200 underline underline-offset-2 hover:text-white">
                          {g.game_date}
                        </Link>
                        <span className="font-mono text-zinc-300">{formatWins(g.wpa_total)}</span>
                      </li>
                    ))}
                  </ul>
                </div>
              )}
            </>
          )}
        </div>
      ))}
    </Section>
  );
}

/** The subtitle: team logo and link, and position. */
export function PlayerPanelSubtitle({ detail }: { detail: PlayerDetail }) {
  return (
    <span className="inline-flex items-center gap-1.5">
      {detail.team && <TeamLogo team={detail.team} size="xs" />}
      {detail.team && <TeamLink team={detail.team}>{detail.team}</TeamLink>}
      {detail.position && <span>· {detail.position}</span>}
    </span>
  );
}

export interface PlayerPanelBodyProps {
  detail: PlayerDetail;
  /** Opens another player (similar players); omit to show peer names as text. */
  onOpenPlayer?: (id: string) => void;
}

/** Every section with data, then the team page link. Content only. */
export const PlayerPanelBody: React.FC<PlayerPanelBodyProps> = ({ detail, onOpenPlayer }) => {
  const teamCode = detail.team?.toUpperCase() ?? null;
  const teamName = teamCode ? NBA_TEAMS_METADATA[teamCode]?.fullName : undefined;
  return (
    <div className="fo-player-panel space-y-6 min-w-0" data-testid="player-panel" data-player-id={detail.id}>
      <style>{PANEL_REFLOW_CSS}</style>
      <RatingSection detail={detail} />
      <DnaSection detail={detail} onOpenPlayer={onOpenPlayer} />
      <ClutchSection detail={detail} />
      <DefenseSection detail={detail} />
      <WpaSection detail={detail} />
      {detail.shots && (
        <Section id="shots" title="Shot chart" icon={<Crosshair className="w-3.5 h-3.5 text-indigo-400" />}>
          <PlayerShotsSection playerId={detail.id} playerName={detail.name} />
        </Section>
      )}
      {teamCode && teamName && (
        <p className="text-sm" data-testid="player-team-link">
          <TeamLink team={teamCode} className="font-semibold text-accent-400">
            {teamName} team page
          </TeamLink>
        </p>
      )}
    </div>
  );
};

export interface PlayerDetailPanelProps {
  /** null means closed. */
  playerId: string | null;
  /** Must remove ?player= (useDetailQuery().close). */
  onClose: () => void;
  onOpenPlayer?: (id: string) => void;
  returnFocusTo?: HTMLElement | null;
}

/** A player in the shared detail panel: DetailPanel chrome around PlayerPanelBody. */
export const PlayerDetailPanel: React.FC<PlayerDetailPanelProps> = ({ playerId, onClose, onOpenPlayer, returnFocusTo }) => {
  const { detail, loading, error } = usePlayerDetailData(playerId);
  return (
    <DetailPanel
      target={playerId ? { kind: 'player', id: playerId } : null}
      title={detail ? detail.name : loading ? 'Loading player' : 'Player'}
      subtitle={detail ? <PlayerPanelSubtitle detail={detail} /> : undefined}
      onClose={onClose}
      returnFocusTo={returnFocusTo}
    >
      <div className="sr-only" aria-live="polite">
        {loading ? 'Loading player.' : error ? 'The player failed to load.' : detail ? `${detail.name} loaded.` : ''}
      </div>
      {loading && (
        <div className="h-40 flex items-center justify-center gap-2 text-zinc-400 text-sm">
          <Loader2 className="w-5 h-5 animate-spin" /> Loading player…
        </div>
      )}
      {!loading && error && (
        <div className="p-4 rounded-xl border border-zinc-800 text-sm text-zinc-300 flex items-center gap-2" data-testid="player-panel-error">
          <AlertCircle className="w-4 h-4 text-rose-400" /> {error}
        </div>
      )}
      {!loading && detail && <PlayerPanelBody key={detail.id} detail={detail} onOpenPlayer={onOpenPlayer} />}
    </DetailPanel>
  );
};

export default PlayerDetailPanel;
