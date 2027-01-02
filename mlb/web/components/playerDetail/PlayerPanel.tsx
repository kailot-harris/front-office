'use client';

/**
 * Player content for the shared detail panel (front-office#285, spec decision 9).
 *
 * It replaces the per-page player cards, such as the selected-player card on Play Style. Every
 * section is built from a published payload (see playerDetailData.ts) and is left out
 * when the player has no data for it. MLB publishes no defensive payload, so there is
 * no Defense section. The panel is 480px wide on desktop, so everything is one column;
 * PANEL_REFLOW_CSS folds the shared components' wide-page grids back.
 */
import React from 'react';
import { Activity, AlertCircle, BarChart3, Dna, Loader2, Sparkles } from 'lucide-react';
import { DetailPanel } from '@/components/fo-shared/DetailPanel';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { DnaTeamBadge } from '@/components/DnaTeamBadge';
import { SkillFingerprintPolygon } from '@/components/SkillFingerprintPolygon';
import { PeerCompCard } from '@/components/PeerCompCard';
import { PlayerFiguresUnderConstruction } from '@/components/PlayerFiguresUnderConstruction';
import { MLB_TEAMS_METADATA } from '@/lib/teams';
import { MULTI_TEAM_LABEL, MULTI_TEAM_NOTE } from '@/lib/playerDnaTypes';
import {
  usePlayerDetailData,
  type PlayerDetail,
} from '@/components/playerDetail/playerDetailData';
import { percentileHeaderLabel } from '@/components/fo-shared';
import { PROJECTION_STATS, positionGroupsText, projectionScore } from '@/lib/standardScoreDisplay';
import { ScoreCell, useScoreView } from '@/components/fo-shared/ScoreViewContext';

const ONE_COL = 'grid-template-columns:repeat(1,minmax(0,1fr))';
const PANEL_REFLOW_CSS = `
.fo-player-panel .md\\:grid-cols-2,.fo-player-panel .md\\:grid-cols-3,.fo-player-panel .lg\\:grid-cols-12{${ONE_COL}}
.fo-player-panel .lg\\:col-span-5,.fo-player-panel .lg\\:col-span-6,.fo-player-panel .lg\\:col-span-7{grid-column:auto}
.fo-player-panel .sm\\:flex-row{flex-direction:column;align-items:flex-start}
.fo-player-panel .sm\\:grid-cols-4{grid-template-columns:repeat(2,minmax(0,1fr))}
`;

/** Batter rates print as .xyz; pitcher rates with two decimals (same as the Players table). */
const rate = (isBatter: boolean, v: number) =>
  isBatter ? `.${Math.round(v * 1000).toString().padStart(3, '0')}` : v.toFixed(2);
const signedFixed = (v: number, digits: number) => (v > 0 ? `+${v.toFixed(digits)}` : v.toFixed(digits));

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
      <h3 id={headingId} className="text-xs font-semibold uppercase tracking-wider text-slate-300 flex items-center gap-1.5">
        {icon}
        {title}
      </h3>
      {children}
    </section>
  );
}

function Tile({ label, value, tone, title }: { label: React.ReactNode; value: React.ReactNode; tone?: string; title?: string }) {
  return (
    <div className="bg-surface p-2 rounded-lg border border-slate-800 text-center font-mono min-w-0">
      <span className="text-[11px] text-slate-400 block truncate" title={title}>
        {label}
      </span>
      <span className={`font-bold text-xs ${tone ?? 'text-white'}`}>{value}</span>
    </div>
  );
}

/** Rating and projection: projections_season_players.json, plus the play style score. */
function RatingSection({ detail }: { detail: PlayerDetail }) {
  const p = detail.projection;
  // Raw / Percentile / z-score (front-office#385); raw on pages without the switcher,
  // and the raw view renders exactly as before.
  const { view } = useScoreView();
  if (!p && detail.rating === null) return null;
  const isBatter = detail.playerType === 'Batter';
  const scored = view !== 'raw';
  return (
    <Section id="rating" title="Rating & projection" icon={<BarChart3 className="w-3.5 h-3.5 text-indigo-400" />}>
      {p && (
        <p className="text-xs text-slate-400 font-mono">
          Age {p.age} • Obs {p.observed_workload} {isBatter ? 'PA' : 'IP'} • Proj {p.proj_workload} {isBatter ? 'PA' : 'IP'} • Park{' '}
          {p.park_factor.toFixed(3)}
          {!scored && p.is_outlier && (
            <span className="ml-2 px-1.5 py-0.5 text-[11px] rounded bg-rose-500/20 text-rose-300 border border-rose-500/30 font-bold">
              OUTLIER
            </span>
          )}
        </p>
      )}
      <div className="grid grid-cols-4 gap-2">
        {p && <Tile label={`Pooled ${p.stat1_label}`} value={rate(isBatter, p.stat1_pooled)} tone="text-indigo-300" />}
        {p && <Tile label={`Raw ${p.stat1_label}`} value={rate(isBatter, p.stat1_raw)} tone="text-slate-300" />}
        {p && <Tile label={p.stat2_label} value={rate(isBatter, p.stat2_pooled)} />}
        {detail.rating !== null && (
          <Tile label="PLAY STYLE SCORE" value={detail.rating} tone="text-sky-300" title="Play style overall rating" />
        )}
      </div>
      {p && (
        <dl className="grid grid-cols-2 gap-x-4 gap-y-1 text-xs text-slate-300" data-testid="player-projection">
          <dt className="text-slate-400">{p.stat1_label} p10-p90</dt>
          <dd className="font-mono text-right">
            [{p.stat1_p10.toFixed(isBatter ? 3 : 2)}–{p.stat1_p90.toFixed(isBatter ? 3 : 2)}]
          </dd>
          <dt className="text-slate-400">Shrinkage</dt>
          <dd className="font-mono text-right text-amber-400">{p.stat1_shrinkage.toFixed(1)}%</dd>
          <dt className="text-slate-400">K% / BB%</dt>
          <dd className="font-mono text-right">
            {p.k_pct_pooled.toFixed(1)}% / {p.bb_pct_pooled.toFixed(1)}%
          </dd>
          <dt className="text-slate-400">{p.count1_label}</dt>
          <dd className="font-mono text-right text-amber-300">
            {p.count1_val} ({p.count1_p10} – {p.count1_p50} – {p.count1_p90})
          </dd>
          <dt className="text-slate-400">{p.count2_label}</dt>
          <dd className="font-mono text-right">{p.count2_val}</dd>
          <dt className="text-slate-400">{p.count3_label}</dt>
          <dd className="font-mono text-right">{p.count3_val}</dd>
          <dt className="text-slate-400">{p.stat3_label}</dt>
          <dd className="font-mono text-right text-sky-300">{isBatter ? rate(true, p.stat3_val) : p.stat3_val.toFixed(1)}</dd>
          {!scored && (
            <>
              <dt className="text-slate-400">Composite z-score</dt>
              <dd
                className={`font-mono text-right font-bold ${
                  p.composite_zscore >= 1.5 ? 'text-emerald-400' : p.composite_zscore <= -1.5 ? 'text-rose-400' : 'text-slate-300'
                }`}
              >
                {signedFixed(p.composite_zscore, 2)}σ
              </dd>
            </>
          )}
        </dl>
      )}
      {p && scored && (
        <table className="w-full text-xs text-slate-300" data-testid="player-projection-percentiles">
          <caption className="text-left text-[11px] text-slate-400 pb-1">
            {percentileHeaderLabel(positionGroupsText(p.player_type), detail.projectionScores?.season, 'projection').replace(
              'Projected percentile',
              view === 'z' ? 'Projected z-score' : 'Projected percentile',
            )}
            . Open a figure for its {view === 'z' ? 'percentile' : 'z-score'}, league line and outlier note (|z| ≥ 2).
          </caption>
          <thead className="sr-only">
            <tr>
              <th scope="col">Stat</th>
              <th scope="col">{view === 'z' ? 'Projected value and z-score' : 'Projected value and percentile'}</th>
            </tr>
          </thead>
          <tbody>
            {PROJECTION_STATS.filter((s) => s.type === p.player_type).map((s) => (
              <tr key={s.key} className="border-t border-slate-800/70">
                <th scope="row" className="w-14 py-1 pr-3 text-left font-normal text-slate-400">
                  {s.label}
                </th>
                <td className="py-1 text-left">
                  <ScoreCell {...projectionScore(p, detail.projectionScores, s.key)} view={view} testId={`player-panel-${s.key}`} />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </Section>
  );
}

/** Play style: player_dna_profiles.json (the Play Style page's selected-player and similar-player cards). */
function DnaSection({ detail }: { detail: PlayerDetail }) {
  if (!detail.dna) return null;
  const { profile, season, dimensions, categories } = detail.dna;
  const seasonLabel = season !== null ? `${season} season` : 'Season unavailable';
  const vec = profile.skillVector as unknown as Record<string, number | null>;
  const skillEntries = dimensions.map((d) => ({ key: d.key, label: d.label, val: vec[d.key] ?? null }));
  const hs = profile.headlineStats;
  return (
    <Section id="dna" title="Play Style" icon={<Dna className="w-3.5 h-3.5 text-sky-400" />}>
      <div className="flex items-center gap-3">
        <DnaTeamBadge team={profile.team} size="md" />
        <div className="flex flex-wrap items-center gap-2 text-xs font-mono text-slate-400">
          <span data-testid="dna-team" title={profile.team ? undefined : MULTI_TEAM_NOTE}>
            <TeamLink team={profile.team}>{profile.team ?? MULTI_TEAM_LABEL}</TeamLink>
          </span>
          <span>•</span>
          <span>{profile.position ?? '—'}</span>
          <span>•</span>
          <span>Age {profile.age ?? '—'}</span>
        </div>
      </div>
      <div className="p-3 bg-surface/80 rounded-xl border border-sky-500/30 flex items-center justify-between">
        <div>
          <span className="text-[11px] uppercase font-mono font-bold text-slate-400 block">Classified Archetype</span>
          <span className="text-sm font-bold text-sky-300 font-mono" data-testid="dna-archetype">
            {profile.archetype ?? 'Insufficient data'}
          </span>
        </div>
        <Sparkles className="w-5 h-5 text-amber-400 flex-shrink-0" />
      </div>
      <div className="grid grid-cols-4 gap-2">
        <Tile label={hs.stat1Label} value={hs.stat1Val ?? '—'} />
        <Tile label={hs.stat2Label} value={hs.stat2Val ?? '—'} />
        <Tile label={hs.stat3Label} value={hs.stat3Val ?? '—'} />
        <Tile label={hs.countLabel} value={hs.countVal ?? '—'} tone="text-amber-400" />
      </div>
      <SkillFingerprintPolygon
        playerType={profile.playerType}
        categoryScores={profile.categoryScores}
        categories={categories}
        dimensions={dimensions}
      />
      <div className="space-y-2 pt-2 border-t border-slate-800/80">
        <span className="text-[11px] uppercase font-mono font-bold text-slate-400 tracking-wider block">
          {skillEntries.length}-Dimension Skill Percentiles ({seasonLabel})
        </span>
        <div className="grid grid-cols-2 gap-2 text-xs font-mono">
          {skillEntries.map((item) => (
            <div key={item.key} data-testid="dna-skill-row" className="bg-surface/60 p-2 rounded-lg border border-slate-800/50 space-y-1">
              <div className="flex justify-between gap-2 text-[11px]">
                <span className="text-slate-400 truncate">{item.label}</span>
                <span className="font-bold text-white">{item.val ?? '—'}</span>
              </div>
              <div className="w-full bg-surface-raised h-1.5 rounded-full overflow-hidden">
                <div
                  className={`h-full rounded-full ${profile.playerType === 'Batter' ? 'bg-sky-500' : 'bg-amber-500'}`}
                  style={{ width: `${item.val ?? 0}%` }}
                />
              </div>
            </div>
          ))}
        </div>
      </div>
      <div className="flex items-center justify-between gap-2 pt-2 border-t border-slate-800/80">
        <div>
          <h4 className="text-sm font-bold text-white tracking-wide font-mono flex items-center gap-1.5">
            <Activity className="w-3.5 h-3.5 text-sky-400" />
            Top 5 Similar Players
          </h4>
          <p className="text-xs text-slate-400">Same-type players, {seasonLabel}</p>
        </div>
        <span className="text-[11px] font-mono px-2 py-0.5 rounded-full bg-emerald-500/10 text-emerald-400 border border-emerald-500/20 font-bold">
          Cosine Comps
        </span>
      </div>
      {profile.peerComps.length === 0 ? (
        <p className="text-xs text-slate-400">Insufficient data: too few measured skill dimensions to compare.</p>
      ) : (
        <div className="space-y-2.5" data-testid="player-peers">
          {profile.peerComps.map((comp, idx) => (
            <PeerCompCard key={comp.playerId} comp={comp} rank={idx + 1} />
          ))}
        </div>
      )}
    </Section>
  );
}

/**
 * Stands where the clutch and spray chart / strike zone sections were, until they are rebuilt.
 * Play Style's own "Clutch" rating comes from a separate FanGraphs column and stays.
 */
function UnderConstructionSection({ detail }: { detail: PlayerDetail }) {
  const maps = detail.playerType === 'Batter' ? 'spray charts' : 'strike zone maps';
  return (
    <PlayerFiguresUnderConstruction>
      Leverage splits, win probability added and {maps} are off this site while we rebuild them from sources we can
      cite.
    </PlayerFiguresUnderConstruction>
  );
}

/** The subtitle: team logo and link, and position. */
export function PlayerPanelSubtitle({ detail }: { detail: PlayerDetail }) {
  return (
    <span className="inline-flex items-center gap-1.5">
      {detail.team && <TeamLogo team={detail.team} size="xs" />}
      {detail.team && <TeamLink team={detail.team}>{detail.team}</TeamLink>}
      {detail.position && <span>· {detail.position}</span>}
      <span>· {detail.playerType}</span>
    </span>
  );
}

export interface PlayerPanelBodyProps {
  detail: PlayerDetail;
}

/** Every section with data, then the team page link. Content only. */
export const PlayerPanelBody: React.FC<PlayerPanelBodyProps> = ({ detail }) => {
  const teamName = detail.team ? MLB_TEAMS_METADATA[detail.team]?.fullName : undefined;
  return (
    <div className="fo-player-panel space-y-6 min-w-0" data-testid="player-panel" data-player-id={detail.id}>
      <style>{PANEL_REFLOW_CSS}</style>
      <RatingSection detail={detail} />
      <DnaSection detail={detail} />
      <UnderConstructionSection detail={detail} />
      {detail.team && teamName && (
        <p className="text-sm" data-testid="player-team-link">
          <TeamLink team={detail.team} className="font-semibold text-accent-400">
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
  returnFocusTo?: HTMLElement | null;
}

/** A player in the shared detail panel: DetailPanel chrome around PlayerPanelBody. */
export const PlayerDetailPanel: React.FC<PlayerDetailPanelProps> = ({ playerId, onClose, returnFocusTo }) => {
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
        <div className="h-40 flex items-center justify-center gap-2 text-slate-400 text-sm">
          <Loader2 className="w-5 h-5 animate-spin" /> Loading player…
        </div>
      )}
      {!loading && error && (
        <div className="p-4 rounded-xl border border-slate-800 text-sm text-slate-300 flex items-center gap-2" data-testid="player-panel-error">
          <AlertCircle className="w-4 h-4 text-rose-400" /> {error}
        </div>
      )}
      {!loading && detail && <PlayerPanelBody key={detail.id} detail={detail} />}
    </DetailPanel>
  );
};

export default PlayerDetailPanel;
