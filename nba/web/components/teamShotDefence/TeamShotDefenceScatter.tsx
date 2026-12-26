'use client';

/**
 * Team hypothesis scatter (front-office#337 DS-1, team level): one dot per
 * defence, rim-share shift on x and 3-point-share shift on y, presented as a
 * test of the issue's two ideas. Tiers: a dot is solid only when both of its
 * numbers are ranked; an early read on either axis is a hollow dashed ring;
 * defences with a hidden number are left out and counted. While the rim share is
 * held (NBA_analytics#626) there is no x axis, so a note replaces the chart.
 */
import React from 'react';
import { followedPoint } from '@/components/fo-shared/FollowedHighlight';
import { useFollowedNba } from '@/lib/myTeams';
import {
  TSD_HOLD_LABEL,
  TSD_HOLD_NOTE,
  correlationText,
  correlationVerdict,
  isHeld,
  signedPoints,
  type TeamShotDefenceIndex,
  type TsdCorrelation,
  type TsdScatterRow,
} from '@/lib/teamShotDefenceTypes';

const W = 560;
const H = 420;
const PAD = { l: 56, r: 20, t: 20, b: 48 };

const VERDICT_TEXT: Record<ReturnType<typeof correlationVerdict>, string> = {
  consistent: 'The interval sits wholly on the predicted side of zero: consistent with the idea at team level.',
  not_settled: 'The interval includes zero: this season’s data do not settle it yet.',
  against: 'The interval sits wholly on the other side of zero: the data point the opposite way.',
  too_few: 'Too few defenses have both numbers shown to test it yet.',
};

export interface TeamShotDefenceScatterProps {
  index: TeamShotDefenceIndex;
  highlightTeam?: string | null;
}

export function TeamShotDefenceScatter({ index, highlightTeam = null }: TeamShotDefenceScatterProps) {
  // My Teams (front-office#313): followed teams' dots are larger with a text-colour ring.
  const isFollowed = useFollowedNba();
  const shown = index.scatter.filter((r) => r.rim.value !== null && r.three.value !== null) as (TsdScatterRow & {
    rim: { value: number };
    three: { value: number };
  })[];
  const left = index.scatter.length - shown.length;
  const ext = Math.max(0.02, ...shown.flatMap((r) => [Math.abs(r.rim.value), Math.abs(r.three.value)])) * 1.15;
  const sx = (v: number) => PAD.l + ((v + ext) / (2 * ext)) * (W - PAD.l - PAD.r);
  const sy = (v: number) => PAD.t + ((ext - v) / (2 * ext)) * (H - PAD.t - PAD.b);
  const ticks = [-ext, -ext / 2, 0, ext / 2, ext].map((t) => Math.round(t * 1000) / 1000);
  const rimHeld = isHeld(index, 'rim', 'share');
  const t1 = index.hypothesis_test.idea_rim_pushes_out;
  const t2 = index.hypothesis_test.idea_perimeter_pushes_mid;

  return (
    <section aria-labelledby="tsd-scatter-title" data-testid="tsd-scatter" className="space-y-3">
      <h3 id="tsd-scatter-title" className="text-base font-bold text-white">
        Testing two ideas across the 30 defenses
      </h3>
      {rimHeld ? (
        <p className="text-sm text-slate-300 max-w-3xl" data-testid="tsd-scatter-held">
          The chart of rim share against 3-point share is not shown for now. {TSD_HOLD_NOTE}
        </p>
      ) : (
      <>
      <p className="text-sm text-slate-300 max-w-3xl">
        Each dot is one team&rsquo;s defense, {index.season} through {index.through_date}. Left of center: opponents took a
        smaller share of their shots at the rim against it than the league. Above center: a larger share from three.
      </p>
      <div className="w-full max-w-[620px]">
        <svg
          viewBox={`0 0 ${W} ${H}`}
          className="w-full h-auto rounded-lg border border-slate-800 bg-surface"
          role="img"
          aria-label={`Scatter of ${shown.length} defenses: rim shot share shift against 3-point shot share shift. ${correlationText(t1)}.`}
        >
          {ticks.map((t) => (
            <g key={`x${t}`}>
              <line x1={sx(t)} x2={sx(t)} y1={PAD.t} y2={H - PAD.b} stroke="var(--fo-border)" strokeWidth={t === 0 ? 1.5 : 0.5} />
              <text x={sx(t)} y={H - PAD.b + 16} fontSize="11" textAnchor="middle" fill="var(--fo-text-muted)">
                {signedPoints(t)}
              </text>
            </g>
          ))}
          {ticks.map((t) => (
            <g key={`y${t}`}>
              <line x1={PAD.l} x2={W - PAD.r} y1={sy(t)} y2={sy(t)} stroke="var(--fo-border)" strokeWidth={t === 0 ? 1.5 : 0.5} />
              <text x={PAD.l - 6} y={sy(t) + 4} fontSize="11" textAnchor="end" fill="var(--fo-text-muted)">
                {signedPoints(t)}
              </text>
            </g>
          ))}
          <text x={(W + PAD.l) / 2} y={H - 8} fontSize="12" textAnchor="middle" fill="var(--fo-text)">
            Rim shot share shift (points)
          </text>
          <text x={14} y={(H - PAD.b + PAD.t) / 2} fontSize="12" textAnchor="middle" fill="var(--fo-text)"
            transform={`rotate(-90 14 ${(H - PAD.b + PAD.t) / 2})`}>
            3-point shot share shift (points)
          </text>
          {shown.map((r) => {
            const ranked = r.rim.tier === 'ranked' && r.three.tier === 'ranked';
            const hi = r.team === highlightTeam;
            const followed = isFollowed(r.team);
            const fp = followedPoint(followed);
            return (
              <g key={r.team} data-testid="tsd-scatter-dot" data-team={r.team} data-tier={ranked ? 'ranked' : 'early_read'}
                data-followed={followed ? 'true' : undefined}>
                <title>
                  {`${r.team}: rim ${signedPoints(r.rim.value)} pts (${r.rim.tier.replace('_', ' ')}), 3-point ${signedPoints(r.three.value)} pts (${r.three.tier.replace('_', ' ')}), ${r.opponent_shots.toLocaleString('en-US')} shots faced`}
                </title>
                <circle
                  cx={sx(r.rim.value)}
                  cy={sy(r.three.value)}
                  r={(hi ? 7 : 5) * fp.radiusScale}
                  fill={ranked ? 'var(--fo-accent)' : 'transparent'}
                  stroke={hi ? 'var(--fo-text)' : fp.stroke ?? 'var(--fo-accent)'}
                  strokeWidth={hi ? 2.5 : fp.strokeWidth ?? 1.5}
                  strokeDasharray={ranked ? undefined : '3 2'}
                />
                <text x={sx(r.rim.value) + 8} y={sy(r.three.value) + 4} fontSize={hi ? 12 : 10} fontWeight={hi ? 700 : 400}
                  fill="var(--fo-text)">
                  {r.team}
                </text>
              </g>
            );
          })}
        </svg>
        <p className="mt-1 text-xs text-slate-300">
          Solid dot: both numbers ranked. Hollow dashed ring: at least one is an early read (grayed, unranked).
          {left > 0 ? ` ${left} defenses with a number below the early-read minimum are not shown.` : ''}
        </p>
      </div>
      </>
      )}
      <div className="grid gap-3 md:grid-cols-2 text-sm">
        <IdeaCard
          testId="tsd-idea-rim"
          title="Idea 1: rim protection pushes shots outward"
          prediction="If it holds, defenses whose opponents take fewer shots at the rim see more of them from three: a downward slope (negative r)."
          c={t1}
          held={rimHeld}
        />
        <IdeaCard
          testId="tsd-idea-mid"
          title="Idea 2: perimeter defense pushes shooters into the mid-range"
          prediction="If it holds, defenses whose opponents take fewer threes see more mid-range shots: negative r between the 3-point and mid-range share shifts (mid-range is not on this chart)."
          c={t2}
        />
      </div>
      <p className="text-xs text-slate-300 max-w-3xl">
        Read this as a test, not a verdict. Shot shares add up to 100%, so a smaller share in one zone must show up
        somewhere else; some negative association is built in. These are team-level patterns against each defense,
        not the effect of any player, and the opponents&rsquo; own tendencies are not accounted for.
      </p>
    </section>
  );
}

function IdeaCard({ testId, title, prediction, c, held = false }: { testId: string; title: string; prediction: string; c: TsdCorrelation; held?: boolean }) {
  return (
    <div className="rounded-lg border border-slate-800 p-3 space-y-1" data-testid={testId} data-verdict={held ? 'held' : correlationVerdict(c)}>
      <p className="font-semibold text-slate-100">{title}</p>
      <p className="text-xs text-slate-300">{prediction}</p>
      {held ? (
        <p className="text-xs text-slate-200">{TSD_HOLD_LABEL}: this test needs the rim share, which is not shown for now.</p>
      ) : (
        <>
          <p className="font-mono text-xs text-slate-200">{correlationText(c)}</p>
          <p className="text-xs text-slate-300">{VERDICT_TEXT[correlationVerdict(c)]}</p>
        </>
      )}
    </div>
  );
}
