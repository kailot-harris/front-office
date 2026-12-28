'use client';

/**
 * Player content for the shared detail panel (front-office#285, spec decision 9).
 *
 * It replaces the per-page player cards: the selected-player cards on Play Style,
 * Clutch and Defense. Every section is built from a published payload (see
 * playerDetailData.ts) and is left out when the player has no data for it. The panel
 * is 480px wide on desktop, so everything is one column; PANEL_REFLOW_CSS folds the
 * shared components' wide-page grids back.
 */
import React from 'react';
import {
  Activity,
  AlertCircle,
  AlertTriangle,
  Award,
  BarChart3,
  CheckCircle2,
  Crosshair,
  Dna,
  Flame,
  Loader2,
  Shield,
  Users,
} from 'lucide-react';
import { DetailPanel } from '@/components/fo-shared/DetailPanel';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { SkillFingerprintPolygon } from '@/components/SkillFingerprintPolygon';
import { MatchupHeatmap } from '@/components/MatchupHeatmap';
import { dRapmColorClass, dRapmMeta } from '@/lib/defenseTypes';
import type { SkillVector } from '@/lib/playerDnaTypes';
import { WNBA_TEAMS_METADATA } from '@/lib/teams';
import { PlayerShotsSection } from '@/components/playerDetail/PlayerShotsSection';
import { usePlayerDetailData, type PlayerDetail } from '@/components/playerDetail/playerDetailData';
import { OutlierMarker, percentileHeaderLabel } from '@/components/fo-shared';
import { PROJECTION_STATS, positionHeaderLabel, projectionScore, rawOutlierMarker } from '@/lib/standardScoreDisplay';
import { ScoreCell, useScoreView } from '@/components/fo-shared/ScoreViewContext';

const ONE_COL = 'grid-template-columns:repeat(1,minmax(0,1fr))';
const PANEL_REFLOW_CSS = `
.fo-player-panel .md\\:grid-cols-2,.fo-player-panel .md\\:grid-cols-3,.fo-player-panel .md\\:grid-cols-12,
.fo-player-panel .lg\\:grid-cols-12{${ONE_COL}}
.fo-player-panel .lg\\:col-span-4,.fo-player-panel .lg\\:col-span-8{grid-column:auto}
`;

/** Labels for the 12 play style skill dimensions (moved from PlayerDnaClient). */
export const SKILL_DIMENSION_LABELS: Record<keyof SkillVector, string> = {
  rim_fg: 'Rim FG%',
  paint_power: 'Paint Power',
  cns_3p: 'Catch & Shoot 3P',
  pullup_3p: 'Pull-Up 3P',
  ft_pct: 'Free Throw %',
  ast_pct: 'Assist Rate',
  tov_control: 'Ball Security',
  rim_protection: 'Rim Protection',
  perimeter_havoc: 'Perimeter Havoc',
  d_rapm: 'Defensive RAPM',
  oreb: 'Off. Rebounding',
  dreb: 'Def. Rebounding',
};

/** Clutch FGA needed before a clutch rate counts (same rule as the Clutch page). */
const CLUTCH_QUALIFIED_FGA = 5;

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

function Tile({
  label,
  value,
  tone,
  title,
  caption,
}: {
  label: React.ReactNode;
  value: React.ReactNode;
  tone?: string;
  title?: string;
  caption?: React.ReactNode;
}) {
  return (
    <div className="px-2.5 py-2 rounded-xl bg-surface/80 border border-slate-800 text-center min-w-0">
      <div className="text-[0.6875rem] text-slate-400 font-medium uppercase" title={title}>
        {label}
      </div>
      <div className={`text-base font-bold ${tone ?? 'text-slate-100'}`}>{value}</div>
      {caption && <div className="text-[0.6875rem] text-slate-400 font-mono">{caption}</div>}
    </div>
  );
}

function RatingSection({ detail }: { detail: PlayerDetail }) {
  const proj = detail.projection;
  const dna = detail.dna;
  // Raw / Percentile / z-score (front-office#384); raw on pages without the switcher.
  // The raw view renders exactly what it did before the switcher.
  const { view, pageStyles, enabled } = useScoreView();
  if (!proj && detail.rating === null && !dna) return null;
  // Raw view keeps today's rule (is_outlier), with the shared marker in place of the old
  // rose pill, as on the table (owner, 2026-12-11).
  const rawMarker = proj ? rawOutlierMarker(proj) : null;
  const marker = rawMarker ? (
    <OutlierMarker
      z={rawMarker.z}
      peerLabel={rawMarker.peerLabel}
      outlierAbsZ={detail.projectionScores?.outlier_abs_z ?? 2}
      withStyles={!(pageStyles && enabled)}
    />
  ) : null;
  const pts = proj ? proj.proj_pts.toFixed(1) : dna ? dna.projPts : null;
  const reb = proj ? proj.proj_reb.toFixed(1) : dna ? dna.projReb : null;
  const ast = proj ? proj.proj_ast.toFixed(1) : dna ? dna.projAst : null;
  return (
    <Section id="rating" title="Rating & projection" icon={<BarChart3 className="w-3.5 h-3.5 text-indigo-400" />}>
      {proj ? (
        <p className="text-xs text-slate-400">
          Projected {proj.proj_games.toFixed(1)} games · {proj.proj_mpg.toFixed(1)} MPG
          {view === 'raw' && marker && <span className="ml-2 inline-flex align-middle">{marker}</span>}
        </p>
      ) : (
        dna && <p className="text-xs text-slate-400">Projected {dna.projMpg} MPG</p>
      )}
      <div className="grid grid-cols-4 gap-2">
        {pts !== null && <Tile label="PTS" value={pts} />}
        {reb !== null && <Tile label="REB" value={reb} />}
        {ast !== null && <Tile label="AST" value={ast} />}
        {detail.rating !== null && (
          <Tile label="Style Rtg" value={detail.rating} tone="text-indigo-400" title="Play style overall rating" />
        )}
      </div>
      {proj && (
        <dl className="grid grid-cols-2 gap-x-4 gap-y-1 text-xs text-slate-300">
          <dt className="text-slate-400">Season totals</dt>
          <dd className="font-mono text-right">
            {proj.proj_pts_total.toFixed(0)} PTS · {proj.proj_reb_total.toFixed(0)} REB · {proj.proj_ast_total.toFixed(0)} AST
          </dd>
          <dt className="text-slate-400">p10-p90 PTS</dt>
          <dd className="font-mono text-right">
            {proj.pts_p10.toFixed(1)} - {proj.pts_p90.toFixed(1)}
          </dd>
          {view === 'raw' && (
            <>
              <dt className="text-slate-400">PRA z-score</dt>
              <dd className="font-mono text-right">
                {proj.pra_zscore > 0 ? `+${proj.pra_zscore.toFixed(2)}` : proj.pra_zscore.toFixed(2)}
              </dd>
              <dt className="text-slate-400">Status</dt>
              <dd className="text-right" data-testid="player-panel-status">
                {view === 'raw' && marker ? marker : <span className="text-slate-400">Normal</span>}
              </dd>
            </>
          )}
        </dl>
      )}
      {proj && view !== 'raw' && (
        <table className="w-full text-xs text-slate-300" data-testid="player-projection-percentiles">
          <caption className="text-left text-[0.6875rem] text-slate-400 pb-1">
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
              <tr key={s.key} className="border-t border-slate-800/70">
                <th scope="row" className="w-12 py-1 pr-3 text-left font-normal text-slate-400">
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
    </Section>
  );
}

function DnaSection({ detail, onOpenPlayer }: { detail: PlayerDetail; onOpenPlayer?: (id: string) => void }) {
  const profile = detail.dna;
  if (!profile) return null;
  const isObserved = profile.dnaSource === 'observed_pbp_box';
  const peers = profile.similarPlayers ?? [];
  return (
    <Section id="dna" title="Play Style" icon={<Dna className="w-3.5 h-3.5 text-indigo-400" />}>
      <div className="flex items-center gap-2 flex-wrap">
        <span className="text-xs text-slate-400 font-medium">Archetype:</span>
        <span className="px-2.5 py-0.5 rounded-full text-xs font-bold bg-indigo-500/10 text-indigo-300 border border-indigo-500/30">
          {profile.archetype}
        </span>
        <span
          data-testid="dna-source-badge"
          className={`px-2 py-0.5 rounded text-[0.6875rem] font-mono font-semibold border ${
            isObserved
              ? 'bg-emerald-950/60 text-emerald-400 border-emerald-800/60'
              : 'bg-amber-950/60 text-amber-400 border-amber-800/60'
          }`}
        >
          {isObserved ? 'Observed PBP + Box' : 'Positional Prior Fallback'}
        </span>
      </div>
      <div className="flex justify-center">
        <SkillFingerprintPolygon categoryScores={profile.categoryScores} playerName={profile.playerName} />
      </div>
      <h4 className="text-xs font-semibold text-slate-300 uppercase tracking-wider flex items-center gap-1.5">
        <BarChart3 className="w-4 h-4 text-indigo-400" />
        12-Dimensional Skill Percentiles
      </h4>
      <div className="grid grid-cols-2 gap-2 text-xs" data-testid="player-skill-percentiles">
        {(Object.entries(profile.skillVector) as [keyof SkillVector, number][]).map(([key, val]) => (
          <div key={key} className="p-2 rounded-lg bg-surface/50 border border-slate-800/80 flex items-center justify-between">
            <span className="text-slate-400">{SKILL_DIMENSION_LABELS[key] || key.replace('_', ' ')}</span>
            <span className="font-mono font-bold text-indigo-400">{val}</span>
          </div>
        ))}
      </div>
      {peers.length > 0 && (
        <div className="space-y-2 border-t border-slate-800 pt-3">
          <div className="flex items-center justify-between gap-2 flex-wrap">
            <h4 className="text-xs font-semibold text-slate-300 uppercase tracking-wider flex items-center gap-1.5">
              <Users className="w-4 h-4 text-emerald-400" />
              <span>Nearest Active WNBA Stylistic Peers</span>
              <GlossaryTerm termKey="cosineSimilarity" className="text-[0.6875rem] font-mono normal-case" />
            </h4>
            <span className="text-[0.6875rem] text-slate-400 font-mono">2026 Active Roster Pool</span>
          </div>
          <ul className="space-y-2" data-testid="player-peers">
            {peers.map((peer) => {
              const name = (
                <>
                  <span className="block text-xs font-bold text-slate-100">{peer.playerName}</span>
                  <span className="block text-[0.6875rem] text-slate-400 font-mono">
                    {peer.team} • {peer.position}
                  </span>
                </>
              );
              return (
                <li
                  key={peer.playerId}
                  className="p-3 rounded-xl bg-surface/60 border border-slate-800 flex items-center justify-between gap-2"
                >
                  <div className="flex items-center gap-2.5 min-w-0">
                    <TeamLink team={peer.team}>
                      <TeamLogo team={peer.team} size="sm" />
                    </TeamLink>
                    {onOpenPlayer ? (
                      <button
                        type="button"
                        className="text-left min-w-0 hover:underline underline-offset-2 focus:outline-none focus-visible:ring-2 focus-visible:ring-accent-400 rounded-sm"
                        data-player-open={peer.playerId}
                        aria-haspopup="dialog"
                        onClick={() => onOpenPlayer(peer.playerId)}
                      >
                        {name}
                      </button>
                    ) : (
                      <div className="min-w-0">{name}</div>
                    )}
                  </div>
                  <span className="text-xs font-mono font-bold text-emerald-400">{peer.similarityPct.toFixed(1)}%</span>
                </li>
              );
            })}
          </ul>
        </div>
      )}
    </Section>
  );
}

function ClutchSection({ detail }: { detail: PlayerDetail }) {
  const p = detail.clutch;
  if (!p) return null;
  const qualified = p.clutchFga >= CLUTCH_QUALIFIED_FGA;
  return (
    <Section id="clutch" title="Clutch" icon={<Flame className="w-3.5 h-3.5 text-rose-400" />}>
      <div className="flex items-start justify-between gap-3">
        <p className="text-xs font-semibold text-indigo-400 flex items-center gap-1.5">
          <Award className="w-3.5 h-3.5 text-indigo-400" />
          {p.clutchArchetype}
        </p>
        <div className="text-right">
          <div className="text-[0.6875rem] uppercase font-bold text-slate-400">Clutch PTS</div>
          <div className="text-2xl font-black text-rose-400 font-mono">{p.clutchPoints !== null ? p.clutchPoints : '—'}</div>
          <div className="text-[0.6875rem] text-slate-400">{p.clutchFga} FGA</div>
        </div>
      </div>
      <div className="grid grid-cols-2 gap-2">
        <Tile
          label="Clutch FG%"
          value={p.clutchFgPct !== null ? `${p.clutchFgPct.toFixed(1)}%` : 'N/A'}
          tone="text-emerald-400"
          caption={qualified ? 'Qualified' : 'Low Sample'}
        />
        <Tile
          label="Points / Shot"
          value={p.clutchPpp !== null ? p.clutchPpp.toFixed(2) : 'N/A'}
          tone="text-amber-400"
          caption="Clutch PPP"
        />
        <Tile
          label="Scoring Plays"
          value={p.clutchScoringPlays !== null ? p.clutchScoringPlays : '—'}
          tone="text-indigo-400"
          caption="Total Plays"
        />
        <Tile label="Clutch FGA" value={p.clutchFga} tone="text-white" caption="Attempts" />
      </div>
      <div className="p-3 bg-surface/80 rounded-xl border border-slate-800/80 space-y-2">
        <div className="flex items-center justify-between text-xs">
          <span className="text-slate-400 font-medium">Data Provenance:</span>
          <span className="font-mono text-[0.6875rem] px-2 py-0.5 rounded bg-slate-800 text-slate-200 border border-slate-700">
            {p.provenance}
          </span>
        </div>
        <div className="flex items-center gap-2 text-[0.6875rem] text-slate-400">
          {qualified ? (
            <>
              <CheckCircle2 className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
              <span>Sufficient real sample ({p.clutchFga} clutch FGA) from official ESPN PBP.</span>
            </>
          ) : (
            <>
              <AlertTriangle className="w-3.5 h-3.5 text-amber-400 shrink-0" />
              <span>Insufficient sample ({p.clutchFga} clutch FGA). Rate metrics emit typed null.</span>
            </>
          )}
        </div>
      </div>
    </Section>
  );
}

function DefenseSection({ detail }: { detail: PlayerDetail }) {
  const p = detail.defense;
  if (!p) return null;
  const meta = dRapmMeta(p);
  return (
    <Section id="defense" title="Defense" icon={<Shield className="w-3.5 h-3.5 text-emerald-400" />}>
      <div className="flex items-center gap-2 flex-wrap">
        <span className="text-xs text-slate-400 font-medium">Role:</span>
        <span className="px-2.5 py-0.5 rounded-full text-xs font-bold bg-indigo-500/10 text-indigo-300 border border-indigo-500/30">
          {p.defensiveRole}
        </span>
      </div>
      <div className="grid grid-cols-2 gap-2">
        <Tile label="Versatility H_v" value={p.versatilityScore} tone="text-indigo-400" />
        <Tile
          label="Rim DFG Δ"
          value={`${p.rimDfgDelta > 0 ? `+${p.rimDfgDelta}` : p.rimDfgDelta}%`}
          tone={p.rimDfgDelta <= -5.0 ? 'text-emerald-400' : 'text-slate-200'}
        />
      </div>
      <div className="grid grid-cols-2 gap-2">
        <div className="p-3 bg-surface/50 rounded-xl border border-slate-800">
          <div className="flex items-center gap-1.5 text-xs text-slate-400 mb-1">
            <Shield className="w-3.5 h-3.5 text-indigo-400" />
            <span>Rim Contest Sample</span>
          </div>
          <div className="text-base font-bold text-slate-100">{p.rimDefenseSample} FGA</div>
          <div className="text-[0.6875rem] text-slate-400 mt-0.5">
            {p.rimDefenseSource === 'wehoop_shots_lineups' ? 'Real tracked shots' : 'Positional prior'}
          </div>
        </div>
        <div className="p-3 bg-surface/50 rounded-xl border border-slate-800">
          <div className="flex items-center gap-1.5 text-xs text-slate-400 mb-1">
            <Crosshair className="w-3.5 h-3.5 text-emerald-400" />
            <span>Rim Deterrence</span>
          </div>
          <div className="text-base font-bold text-emerald-400">+{p.rimDeterrenceIndex}</div>
          <div className="text-[0.6875rem] text-slate-400 mt-0.5">Attempts suppressed/100</div>
        </div>
        <div className="p-3 bg-surface/50 rounded-xl border border-slate-800" data-testid="player-drapm">
          <div className="flex items-center gap-1.5 text-xs text-slate-400 mb-1">
            <Activity className="w-3.5 h-3.5 text-amber-400" />
            <span>{meta.label}</span>
          </div>
          <div className={`text-base font-bold ${dRapmColorClass(p)}`}>
            {p.dRapm > 0 ? `+${p.dRapm.toFixed(2)}` : p.dRapm.toFixed(2)}
            {!meta.isReal && (
              <span
                className="ml-1.5 text-[0.6875rem] font-semibold uppercase tracking-wide text-amber-400 cursor-help"
                title="Estimated from rebounds and assists; not comparable to fitted RAPM."
              >
                est.
              </span>
            )}
            {p.dRapmAmbiguous && (
              <span className="ml-1.5 text-[0.6875rem] font-semibold uppercase tracking-wide text-slate-400">shared surname</span>
            )}
          </div>
          <div className="text-[0.6875rem] text-slate-400 mt-0.5">Pts saved / 100 poss · {meta.caption}</div>
        </div>
        <div className="p-3 bg-surface/50 rounded-xl border border-slate-800">
          <div className="text-xs text-slate-400 mb-1">Projected MPG</div>
          <div className="text-base font-bold text-slate-100">{p.projMpg} MPG</div>
          <div className="text-[0.6875rem] text-slate-400 mt-0.5">Rotation workload</div>
        </div>
      </div>
      {p.matchupDist && <MatchupHeatmap dist={p.matchupDist} playerName={p.playerName} />}
    </Section>
  );
}

/** The subtitle: team logo and link, and position. */
export function PlayerPanelSubtitle({ detail }: { detail: PlayerDetail }) {
  return (
    <span className="inline-flex items-center gap-1.5">
      {detail.team && <TeamLogo team={detail.team} size="xs" />}
      {detail.team && <TeamLink team={detail.team}>{detail.team}</TeamLink>}
      {detail.position && <span>• {detail.position}</span>}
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
  const teamName = teamCode ? WNBA_TEAMS_METADATA[teamCode]?.fullName : undefined;
  return (
    <div className="fo-player-panel space-y-6 min-w-0" data-testid="player-panel" data-player-id={detail.id}>
      <style>{PANEL_REFLOW_CSS}</style>
      <RatingSection detail={detail} />
      <DnaSection detail={detail} onOpenPlayer={onOpenPlayer} />
      <ClutchSection detail={detail} />
      <DefenseSection detail={detail} />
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
        <div className="h-40 flex items-center justify-center gap-2 text-slate-400 text-sm">
          <Loader2 className="w-5 h-5 animate-spin" /> Loading player…
        </div>
      )}
      {!loading && error && (
        <div className="p-4 rounded-xl border border-slate-800 text-sm text-slate-300 flex items-center gap-2" data-testid="player-panel-error">
          <AlertCircle className="w-4 h-4 text-rose-400" /> {error}
        </div>
      )}
      {!loading && detail && <PlayerPanelBody key={detail.id} detail={detail} onOpenPlayer={onOpenPlayer} />}
    </DetailPanel>
  );
};

export default PlayerDetailPanel;
