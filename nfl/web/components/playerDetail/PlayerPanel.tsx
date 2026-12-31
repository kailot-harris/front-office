'use client';

/**
 * Player content for the shared detail panel (front-office#285, spec decision 9).
 *
 * It replaces the per-page player cards: the Players page's selected-QB card, the
 * Play style page's selected-player card (header, radar, percentiles, peers), the Clutch
 * page's Situational Profile card and the Passing page's quarterback header. Every
 * section is built from a published payload (see playerDetailData.ts) and is left out
 * when the player has no data for it. NFL publishes no defensive player page, so there
 * is no Defense section. The panel is 480px wide on desktop, so everything is one column.
 */
import React from 'react';
import { Activity, AlertCircle, BarChart3, Dna, Flame, ListOrdered, Loader2, ShieldAlert, Sparkles, Target } from 'lucide-react';
import { DetailPanel } from '@/components/fo-shared/DetailPanel';
import { TeamLogo } from '@/components/TeamLogo';
import { TeamLink } from '@/components/teamPage/TeamLink';
import { NFL_TEAMS_METADATA } from '@/lib/teams';
import { headshotSrc } from '@/lib/format';
import { formatLeaderValue } from '@/components/LeagueLeadersPanel';
import { LeaderSources } from '@/components/LeaderSources';
import { standardScoreDisplay } from '@/components/fo-shared';
import { ScoreCell, useScoreView } from '@/components/fo-shared/ScoreViewContext';
import { RadarChart } from '@/components/playerDetail/DnaRadarChart';
import { getArchetypeBadgeClass, getFourthDownConversionRate, isClutchQualified } from '@/components/playerDetail/clutchFormat';
import { usePlayerDetailData, type PlayerDetail } from '@/components/playerDetail/playerDetailData';
import { RusherLanePanel } from '@/components/rushing/RusherLanePanel';
import { useRusherFile } from '@/components/rushing/useRusherFile';
import { CoveragePanel } from '@/components/coverage/CoveragePanel';
import { useCoverageFile } from '@/components/coverage/useCoverageFile';

const ONE_COL = 'grid-template-columns:repeat(1,minmax(0,1fr))';
const PANEL_REFLOW_CSS = `
.fo-player-panel .md\\:grid-cols-2,.fo-player-panel .md\\:grid-cols-3,.fo-player-panel .lg\\:grid-cols-12{${ONE_COL}}
`;

const signedFixed = (v: number, digits: number, suffix = '') => `${v > 0 ? '+' : ''}${v.toFixed(digits)}${suffix}`;

function Section({ id, title, icon, children }: { id: string; title: string; icon?: React.ReactNode; children: React.ReactNode }) {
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
    <div className="px-2.5 py-2 rounded-xl bg-slate-950/80 border border-slate-800 text-center min-w-0">
      <div className="text-[11px] text-slate-400 font-medium">{label}</div>
      <div className={`text-base font-bold font-mono ${tone ?? 'text-slate-100'}`} title={title}>
        {value}
      </div>
    </div>
  );
}

/** Headshot, jersey, college and experience (player_qb_profiles.json, else the clutch/passing headshot). */
function IdentityBlock({ detail }: { detail: PlayerDetail }) {
  const qb = detail.rating?.qb ?? null;
  const bio: string[] = [];
  if (qb?.college) bio.push(qb.college);
  if (qb) bio.push(qb.years_exp === 0 ? 'Rookie Season' : `${qb.years_exp} Years Experience`);
  if (!detail.headshotUrl && detail.jerseyNumber === null && bio.length === 0) return null;
  return (
    <div className="flex items-center gap-3" data-testid="player-identity">
      <div className="relative w-14 h-14 rounded-full overflow-hidden bg-slate-800 border-2 border-emerald-500/60 flex items-center justify-center flex-shrink-0">
        {detail.headshotUrl ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img
            src={headshotSrc(detail.headshotUrl, 112)}
            alt={detail.name}
            loading="lazy"
            decoding="async"
            width={56}
            height={56}
            className="w-full h-full object-cover object-top"
          />
        ) : detail.team ? (
          <TeamLogo team={detail.team} size="lg" />
        ) : null}
      </div>
      <div className="min-w-0 text-xs text-slate-400 space-y-0.5">
        <p className="font-mono">
          {[detail.jerseyNumber !== null ? `#${detail.jerseyNumber}` : null, detail.team, detail.position]
            .filter(Boolean)
            .join(' • ')}
          {qb?.stat_basis === '2024-2026' && (
            <span
              title="2024-2026 career sample (fewer than 35 attempts in 2026)"
              className="ml-2 px-1.5 py-0.5 rounded text-[10px] font-mono bg-amber-500/10 text-amber-300 border border-amber-500/30"
            >
              career
            </span>
          )}
        </p>
        {bio.length > 0 && <p>{bio.join(' • ')}</p>}
      </div>
    </div>
  );
}

/** Rating & QB efficiency: play style overall rating and player_qb_profiles.json. */
function RatingSection({ detail }: { detail: PlayerDetail }) {
  if (!detail.rating) return null;
  const { dnaOverall, qb } = detail.rating;
  const tier = qb?.off_epa_roll == null ? null : qb.off_epa_roll > 0.08 ? '1' : qb.off_epa_roll > 0 ? '2' : '3';
  const role = qb?.is_starter === false ? 'Backup' : 'Starter';
  return (
    <Section id="rating" title="Rating & QB efficiency" icon={<BarChart3 className="w-3.5 h-3.5 text-emerald-400" />}>
      <div className="grid grid-cols-2 gap-2">
        {dnaOverall !== null && <Tile label="Play Style Overall" value={dnaOverall.toFixed(1)} tone="text-emerald-400" />}
        {qb && (
          <Tile
            label="Offensive EPA / Play"
            value={qb.off_epa_roll !== null ? signedFixed(qb.off_epa_roll, 3) : 'not available'}
            tone="text-emerald-400"
            title={qb.epa_unavailable_reason ?? undefined}
          />
        )}
        {qb && (
          <Tile
            label="Completion % Over Expected"
            value={qb.off_cpoe_roll !== null ? signedFixed(qb.off_cpoe_roll, 1, '%') : 'not available'}
            tone="text-cyan-400"
            title={qb.cpoe_unavailable_reason ?? undefined}
          />
        )}
        {qb && <Tile label="Roster Depth" value={tier === null ? 'Unranked (no sample)' : `${role} (Tier ${tier})`} />}
      </div>
    </Section>
  );
}

/** Season box totals: live_season_lines.json. */
function SeasonSection({ detail }: { detail: PlayerDetail }) {
  if (!detail.season) return null;
  const { line, season, throughWeek } = detail.season;
  const rows: [string, string][] = [['Games', String(line.games)]];
  if ((line.passAttempts ?? 0) > 0)
    rows.push(
      ['Passing', `${line.completions ?? 0}/${line.passAttempts} · ${line.passingYards ?? 0} yds`],
      ['Pass TD / INT', `${line.passingTds ?? 0} / ${line.interceptions ?? 0}`],
    );
  if ((line.carries ?? 0) > 0) rows.push(['Rushing', `${line.carries} car · ${line.rushingYards ?? 0} yds · ${line.rushingTds ?? 0} TD`]);
  if ((line.targets ?? 0) > 0 || (line.receptions ?? 0) > 0)
    rows.push(['Receiving', `${line.receptions ?? 0}/${line.targets ?? 0} tgt · ${line.receivingYards ?? 0} yds · ${line.receivingTds ?? 0} TD`]);
  return (
    <Section id="season" title={`${season ?? ''} Season totals`.trim()} icon={<Activity className="w-3.5 h-3.5 text-sky-400" />}>
      <dl className="grid grid-cols-[auto_1fr] gap-x-4 gap-y-1 text-xs text-slate-300">
        {rows.map(([k, v]) => (
          <React.Fragment key={k}>
            <dt className="text-slate-400">{k}</dt>
            <dd className="font-mono text-right">{v}</dd>
          </React.Fragment>
        ))}
      </dl>
      {throughWeek !== null && <p className="text-[11px] text-slate-500">Through Week {throughWeek}.</p>}
    </Section>
  );
}

/** Play style: player_dna_profiles.json (the play style page's former selected-player card). */
function DnaSection({ detail, onOpenPlayer }: { detail: PlayerDetail; onOpenPlayer?: (id: string) => void }) {
  if (!detail.dna) return null;
  const { profile, season } = detail.dna;
  const s = profile.statsSummary;
  const epa = s.epaPerPlay;
  return (
    <Section id="dna" title="Play Style" icon={<Dna className="w-3.5 h-3.5 text-emerald-400" />}>
      <p className="text-sm font-semibold text-emerald-300/90">
        <span className="mr-2 px-2 py-0.5 rounded text-xs font-mono font-bold bg-emerald-500/20 text-emerald-400 border border-emerald-500/30">
          {profile.position}
        </span>
        {profile.archetype ?? 'Insufficient data'}
      </p>
      <div className="grid grid-cols-2 gap-2">
        <Tile label="Games" value={s.games} />
        {profile.position === 'QB' ? (
          <>
            <Tile label="Pass Yards / TDs" value={`${s.passYards} / ${s.passTds}`} />
            <Tile label="Rush Yards / TDs" value={`${s.rushYards} / ${s.rushTds}`} />
          </>
        ) : (
          <>
            <Tile label="Rush / Rec Yards" value={`${s.rushYards ?? 0} / ${s.recYards ?? 0}`} />
            <Tile label="Receptions / TDs" value={`${s.receptions ?? 0} rec / ${(s.recTds ?? 0) + (s.rushTds ?? 0)} TD`} />
          </>
        )}
        <Tile
          label="EPA / Play"
          value={epa === null ? 'n/a' : signedFixed(epa, 3)}
          tone={epa === null ? 'text-slate-400' : epa >= 0 ? 'text-emerald-400' : 'text-rose-400'}
        />
      </div>
      <RadarChart playerA={profile} size={240} />
      <div className="space-y-3 p-3 rounded-xl bg-slate-950/60 border border-slate-800/80" data-testid="player-dna-percentiles">
        <div className="flex items-center justify-between border-b border-slate-800 pb-2">
          <span className="text-xs font-bold font-mono text-slate-300 uppercase tracking-wider">Empirical Percentiles</span>
          <span className="text-[11px] font-mono text-slate-500">0 - 100 Scale</span>
        </div>
        {profile.radarAxes.map((axis) => (
          <div key={axis.axis} className="space-y-1">
            <div className="flex items-center justify-between text-xs font-mono">
              <span className="text-slate-300 font-medium">{axis.label}</span>
              <span className="text-emerald-400 font-bold">{axis.value === null ? 'n/a' : axis.value.toFixed(1)}</span>
            </div>
            <div className="h-2 rounded-full bg-slate-800 overflow-hidden">
              <div className="h-full bg-emerald-500 rounded-full" style={{ width: `${axis.value ?? 0}%` }} />
            </div>
          </div>
        ))}
      </div>
      <div className="flex items-center justify-between">
        <h4 className="text-xs font-semibold text-slate-300 flex items-center gap-1.5">
          <Sparkles className="w-3.5 h-3.5 text-amber-400" />
          Nearest {season} Peers at {profile.position}
        </h4>
        <span className="text-[11px] font-mono text-slate-400">Cosine Similarity Matching</span>
      </div>
      {profile.peerComps.length === 0 ? (
        <p className="text-xs text-slate-400 p-3 rounded-xl border border-slate-800/80">
          Not enough measured skills to compare this player with peers.
        </p>
      ) : (
        <ul className="space-y-2" data-testid="player-peers">
          {profile.peerComps.map((twin) => (
            <li key={twin.playerId} className="p-3 rounded-xl bg-slate-950/60 border border-slate-800/80 space-y-2">
              <div className="flex items-start justify-between gap-2">
                <div className="min-w-0">
                  {onOpenPlayer ? (
                    <button
                      type="button"
                      data-player-open={twin.playerId}
                      aria-haspopup="dialog"
                      onClick={() => onOpenPlayer(twin.playerId)}
                      className="font-bold text-sm text-slate-100 text-left hover:underline underline-offset-2 focus:outline-none focus-visible:ring-2 focus-visible:ring-accent-400 rounded-sm"
                    >
                      {twin.compName}
                    </button>
                  ) : (
                    <span className="font-bold text-sm text-slate-100">{twin.compName}</span>
                  )}
                  <p className="text-xs text-emerald-400 font-medium mt-0.5">{twin.archetype ?? 'Insufficient data'}</p>
                </div>
                <div className="text-right flex-shrink-0">
                  <span className="text-sm font-bold font-mono text-emerald-300">{twin.similarityPct.toFixed(1)}%</span>
                  <span className="block text-[11px] text-slate-500 uppercase font-mono">Match</span>
                </div>
              </div>
              <div className="w-full bg-slate-800 h-1.5 rounded-full overflow-hidden">
                <div className="bg-emerald-500 h-full rounded-full" style={{ width: `${twin.similarityPct}%` }} />
              </div>
              <div className="flex items-center justify-between gap-2 text-[11px] text-slate-400 font-mono">
                <span className="truncate">{twin.keySharedTrait}</span>
                <span className="px-1.5 rounded bg-slate-800 text-slate-300 flex-shrink-0">{twin.era} season</span>
              </div>
            </li>
          ))}
        </ul>
      )}
    </Section>
  );
}

/** Clutch: clutch_leverage_metrics.json (the Clutch page's former Situational Profile card). */
function ClutchSection({ detail }: { detail: PlayerDetail }) {
  const p = detail.clutch;
  if (!p) return null;
  const qualified = isClutchQualified(p);
  const fourth = getFourthDownConversionRate(p);
  return (
    <Section id="clutch" title="Clutch" icon={<Flame className="w-3.5 h-3.5 text-rose-400" />}>
      <div className="flex flex-wrap items-center gap-2">
        <span
          className={`text-[11px] font-mono px-2.5 py-0.5 rounded-full border font-semibold ${
            qualified ? 'bg-emerald-500/10 text-emerald-400 border-emerald-500/30' : 'bg-slate-800 text-slate-400 border-slate-700'
          }`}
        >
          {qualified ? 'Qualified Sample' : 'Low Sample'}
        </span>
        {p.isStarter && (
          <span className="text-[11px] font-mono bg-accent-600/30 text-emerald-300 border border-emerald-500/30 px-1.5 rounded">Starter</span>
        )}
        <span className={`text-[11px] font-mono font-semibold px-2 py-0.5 rounded border ${getArchetypeBadgeClass(p.clutchArchetype)}`}>
          {p.clutchArchetype}
        </span>
      </div>
      {qualified ? (
        <div className="space-y-2 text-xs">
          <div className="rounded-lg p-3 border border-slate-800/80 bg-slate-950/60 space-y-1.5">
            <div className="flex justify-between items-center text-slate-400">
              <span>Clutch EPA vs Baseline</span>
              <span className={`font-mono font-bold ${(p.clutchEpaDelta ?? 0) >= 0 ? 'text-emerald-400' : 'text-rose-400'}`}>
                {(p.clutchEpaDelta ?? 0) >= 0 ? '+' : ''}
                {(p.clutchEpaDelta ?? 0).toFixed(3)}
              </span>
            </div>
            <div className="grid grid-cols-2 gap-2 text-[11px] font-mono pt-1 border-t border-slate-800/50 text-slate-300">
              <div>Clutch: {(p.clutchEpa ?? 0).toFixed(3)}</div>
              <div>Base: {(p.baselineEpa ?? 0).toFixed(3)}</div>
            </div>
          </div>
          <div className="rounded-lg p-3 border border-slate-800/80 bg-slate-950/60 space-y-1.5">
            <div className="flex justify-between items-center text-slate-400">
              <span>Success Rate (Clutch vs Base)</span>
              <span className="font-mono font-bold text-white">{(p.clutchSuccessRate ?? 0).toFixed(1)}%</span>
            </div>
            <div className="text-[11px] font-mono text-slate-400">Baseline: {(p.baselineSuccessRate ?? 0).toFixed(1)}%</div>
          </div>
          <div className="grid grid-cols-3 gap-2">
            <Tile label="Clutch CPOE" value={signedFixed(p.clutchCpoe ?? 0, 1, '%')} />
            <Tile
              label="TO Fragility"
              value={signedFixed(p.turnoverFragility ?? 0, 1, '%')}
              tone={(p.turnoverFragility ?? 0) > 0 ? 'text-rose-400' : 'text-emerald-400'}
            />
            <Tile label="4th Down Conversion %" value={fourth !== null ? `${fourth.toFixed(1)}%` : '—'} />
          </div>
        </div>
      ) : (
        <div className="p-4 text-center text-slate-400 rounded-xl border border-slate-800/80 space-y-2">
          <ShieldAlert className="w-6 h-6 text-slate-500 mx-auto" />
          <p className="text-xs">
            Fewer than {p.minClutchAttempts ?? '?'} clutch pass attempts in current sample ({p.clutchAttempts} attempt
            {p.clutchAttempts === 1 ? '' : 's'}). Not ranked and no archetype; typed null emitted for rate metrics.
          </p>
        </div>
      )}
      <p className="text-[11px] font-mono text-slate-500 flex justify-between">
        <span>Clutch Att: {p.clutchAttempts}</span>
        <span>Baseline dropbacks: {p.baselinePlays}</span>
      </p>
    </Section>
  );
}

/** Passing efficiency: passing_index.json (the Passing page's former quarterback header). */
function PassingSection({ detail }: { detail: PlayerDetail }) {
  const q = detail.passing;
  if (!q) return null;
  return (
    <Section id="passing" title="Passing" icon={<Target className="w-3.5 h-3.5 text-cyan-400" />}>
      <p className="text-xs text-slate-400">Empirical NextGenStats pass tracking grounded in official PBP records.</p>
      <div className="grid grid-cols-2 gap-2">
        <Tile label="Passes" value={`${q.completions} / ${q.total_passes}`} />
        <Tile label="Comp %" value={`${(q.comp_pct * 100).toFixed(1)}%`} tone="text-emerald-400" />
        <Tile label="CPOE" value={`${q.avg_cpoe >= 0 ? '+' : ''}${q.avg_cpoe.toFixed(1)}%`} tone={q.avg_cpoe >= 0 ? 'text-emerald-400' : 'text-rose-400'} />
        <Tile label="EPA / Pass" value={`${q.avg_epa >= 0 ? '+' : ''}${q.avg_epa.toFixed(2)}`} tone={q.avg_epa >= 0 ? 'text-emerald-400' : 'text-rose-400'} />
      </div>
    </Section>
  );
}

/** Run direction by lane: rushing/<id>.json, listed in rushing/rushing_index.json (front-office#340). */
function RushingBody({ id }: { id: string }) {
  const { file, loading, error } = useRusherFile(id);
  if (loading) return <p className="text-xs text-slate-400">Loading run direction…</p>;
  if (error || !file) return <p className="text-xs text-slate-400">The run direction file could not be loaded.</p>;
  return <RusherLanePanel file={file} compact />;
}

function RushingSection({ detail }: { detail: PlayerDetail }) {
  const r = detail.rushing;
  if (!r) return null;
  return (
    <Section id="rushing" title="Run direction" icon={<Activity className="w-3.5 h-3.5 text-emerald-400" />}>
      <p className="text-xs text-slate-400">
        Carries by lane against the league, {r.season} season. Lanes are the run direction and gap recorded in play-by-play, not
        field coordinates.
      </p>
      <RushingBody id={r.entry.player_id} />
    </Section>
  );
}

/** Coverage defender figures: coverage/<id>.json, listed in coverage/coverage_index.json (front-office#341). */
function CoverageBody({ id }: { id: string }) {
  const { file, loading, error } = useCoverageFile(id);
  if (loading) return <p className="text-xs text-slate-400">Loading coverage figures…</p>;
  if (error || !file) return <p className="text-xs text-slate-400">The coverage file could not be loaded.</p>;
  return <CoveragePanel file={file} />;
}

function CoverageSection({ detail }: { detail: PlayerDetail }) {
  const c = detail.coverage;
  if (!c) return null;
  return (
    <Section id="coverage" title="Coverage" icon={<ShieldAlert className="w-3.5 h-3.5 text-sky-400" />}>
      <p className="text-xs text-slate-400" data-testid="coverage-charting-note">
        Passes thrown his way while he was on the field, {c.season} season. Which defender a target counts against is one charting
        service&apos;s judgment (Pro Football Reference).
      </p>
      <CoverageBody id={c.entry.player_id} />
    </Section>
  );
}

/** League-leader top 10s: player_leaders.json. */
/**
 * League leader entries. Percentile and z views (front-office#386): a ranked or
 * early-read entry shows the shared cell (value, then percentile or z) instead; the raw
 * view, and every hidden or pending stat, shows the value only, as before.
 */
function LeadersSection({ detail }: { detail: PlayerDetail }) {
  const { view } = useScoreView();
  if (!detail.leaders) return null;
  return (
    <Section id="leaders" title="League leaders" icon={<ListOrdered className="w-3.5 h-3.5 text-amber-400" />}>
      <ul className="space-y-1 text-xs text-slate-300">
        {detail.leaders.map((l) => (
          <li key={l.key} className="flex justify-between gap-3">
            <span>
              <span className="font-mono text-slate-400">#{l.rank}</span> {l.label}
            </span>
            <span className="font-mono">
              {view !== 'raw' && l.score && standardScoreDisplay(l.score) !== 'value' ? (
                <ScoreCell view={view} {...l.score} compactMarker testId={`panel-leader-${l.key}-score`} />
              ) : (
                formatLeaderValue(l.value, l.format)
              )}
            </span>
          </li>
        ))}
      </ul>
      <LeaderSources sources={detail.leaders.map((l) => l.source)} />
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
  const teamName = teamCode ? NFL_TEAMS_METADATA[teamCode]?.fullName : undefined;
  return (
    <div className="fo-player-panel space-y-6 min-w-0" data-testid="player-panel" data-player-id={detail.id}>
      <style>{PANEL_REFLOW_CSS}</style>
      <IdentityBlock detail={detail} />
      <RatingSection detail={detail} />
      <SeasonSection detail={detail} />
      <DnaSection detail={detail} onOpenPlayer={onOpenPlayer} />
      <ClutchSection detail={detail} />
      <PassingSection detail={detail} />
      <RushingSection detail={detail} />
      <CoverageSection detail={detail} />
      <LeadersSection detail={detail} />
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
