'use client';

/**
 * Court map of one team's defence (front-office#337 DS-1, team level): each of
 * RS-1's five zones is coloured by how far the opponents' shot share (or, with
 * the toggle, their accuracy) against this defence sits from the league's.
 *
 * Never colour alone: "more" zones carry a dot pattern and a "+" label, "fewer"
 * zones a hatch pattern and a "−" label; early reads are paler with a dashed
 * outline and "early read" in their label; hidden zones are left blank and say
 * "not enough shots", or "under review" when the number is held. Colours are
 * design tokens (--fo-accent / --fo-warning).
 */
import React, { useId, useState } from 'react';
import {
  TSD_HOLD_LABEL,
  signedPoints,
  tierLabel,
  tsdSentence,
  type TeamShotDefenceFile,
  type TsdMeasureKind,
  type TsdZone,
  type TsdZoneKey,
} from '@/lib/teamShotDefenceTypes';

/** Zone shapes in the shot charts' 500 x 470 frame (10 px per foot, baseline at the bottom, hoop at 250, 417.5). */
const ZONE_PATHS: Record<TsdZoneKey, string> = {
  above_break_3: 'M0,0 H500 V328 H470 A237.5,237.5 0 0,0 30,328 H0 Z',
  corner_3: 'M0,328 H30 V470 H0 Z M470,328 H500 V470 H470 Z',
  mid_range: 'M30,470 V328 A237.5,237.5 0 0,1 470,328 V470 Z M170,275 V470 H330 V275 Z',
  paint: 'M170,275 H330 V470 H170 Z M210,417.5 A40,40 0 1,0 290,417.5 A40,40 0 1,0 210,417.5 Z',
  rim: 'M210,417.5 A40,40 0 1,0 290,417.5 A40,40 0 1,0 210,417.5 Z',
};

const LABEL_AT: Record<TsdZoneKey, [number, number]> = {
  above_break_3: [250, 80],
  corner_3: [16, 400],
  mid_range: [100, 330],
  paint: [250, 305],
  rim: [250, 412],
};

/** Shift (proportion) at which the fill reaches full strength. */
const FULL_SHIFT: Record<TsdMeasureKind, number> = { share: 0.06, contest: 0.08 };

export interface TeamShotDefenceCourtProps {
  data: TeamShotDefenceFile;
  /** Prefix for test ids, so two charts can share a page. */
  testIdPrefix?: string;
}

export function TeamShotDefenceCourt({ data, testIdPrefix = 'tsd' }: TeamShotDefenceCourtProps) {
  const [kind, setKind] = useState<TsdMeasureKind>('share');
  // Until the reader picks a zone, open on the first one with a number in this view.
  const [picked, setFocus] = useState<TsdZoneKey | null>(null);
  const focus = picked ?? data.zones.find((z) => z[kind].value !== null)?.zone ?? 'rim';
  const uid = useId().replace(/[^a-zA-Z0-9_-]/g, '');
  const zone = data.zones.find((z) => z.zone === focus) ?? data.zones[0];

  const fillFor = (z: TsdZone): { fill: string; pattern: string | null; opacity: number } => {
    const m = z[kind];
    if (m.tier === 'hidden' || m.value === null) return { fill: 'transparent', pattern: null, opacity: 0 };
    const strength = Math.min(1, Math.abs(m.value) / FULL_SHIFT[kind]);
    const base = m.tier === 'early_read' ? 0.15 : 0.25;
    return {
      fill: m.value >= 0 ? 'var(--fo-accent)' : 'var(--fo-warning)',
      pattern: m.value >= 0 ? `url(#${uid}-more)` : `url(#${uid}-fewer)`,
      opacity: base + (m.tier === 'early_read' ? 0.3 : 0.55) * strength,
    };
  };

  const labelFor = (z: TsdZone): string => {
    const m = z[kind];
    if (m.hold) return TSD_HOLD_LABEL.toLowerCase();
    if (m.tier === 'hidden' || m.value === null) return 'not enough shots';
    return `${signedPoints(m.value)}${m.tier === 'early_read' ? ' early read' : ''}`;
  };

  const ariaSummary = data.zones
    .map((z) => `${z.label}: ${z[kind].value === null ? '' : `${signedPoints(z[kind].value)} points, `}${tierLabel(z[kind]).toLowerCase()}`)
    .join('; ');

  return (
    <div className="space-y-3" data-testid={`${testIdPrefix}-court`} data-team={data.team} data-kind={kind}>
      <div className="flex flex-wrap items-center gap-2">
        <span className="text-xs text-slate-300" id={`${uid}-toggle`}>Show:</span>
        <div role="group" aria-labelledby={`${uid}-toggle`} className="inline-flex rounded-lg bg-surface p-1 border border-slate-800">
          {(['share', 'contest'] as const).map((k) => (
            <button
              key={k}
              type="button"
              aria-pressed={kind === k}
              data-testid={`${testIdPrefix}-toggle-${k}`}
              onClick={() => setKind(k)}
              className={`px-3 py-1 text-xs font-semibold rounded-md ${
                kind === k ? 'bg-accent-600 text-white' : 'text-slate-300 hover:text-white'
              }`}
            >
              {k === 'share' ? 'Where opponents shoot' : 'How well they shoot (contest)'}
            </button>
          ))}
        </div>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-5 gap-4">
        <div className="md:col-span-3 w-full max-w-[520px]">
          <svg
            viewBox="0 0 500 470"
            className="w-full h-auto rounded-lg border border-slate-800 bg-surface"
            role="img"
            aria-label={`${data.team} defense, ${kind === 'share' ? 'opponent shot share' : 'opponent accuracy'} against this defense minus the league, in percentage points. ${ariaSummary}`}
          >
            <defs>
              <pattern id={`${uid}-more`} width="10" height="10" patternUnits="userSpaceOnUse">
                <circle cx="5" cy="5" r="1.6" fill="var(--fo-text)" opacity="0.55" />
              </pattern>
              <pattern id={`${uid}-fewer`} width="8" height="8" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">
                <line x1="0" y1="0" x2="0" y2="8" stroke="var(--fo-text)" strokeWidth="1.4" opacity="0.5" />
              </pattern>
            </defs>
            {data.zones.map((z) => {
              const f = fillFor(z);
              const m = z[kind];
              return (
                <g
                  key={z.zone}
                  data-testid={`${testIdPrefix}-zone-${z.zone}`}
                  data-tier={m.tier}
                  data-sign={m.value === null ? 'none' : m.value >= 0 ? 'more' : 'fewer'}
                  onClick={() => setFocus(z.zone)}
                  className="cursor-pointer"
                >
                  <path d={ZONE_PATHS[z.zone]} fillRule="evenodd" fill={f.fill} fillOpacity={f.opacity} />
                  {f.pattern ? <path d={ZONE_PATHS[z.zone]} fillRule="evenodd" fill={f.pattern} /> : null}
                  <path
                    d={ZONE_PATHS[z.zone]}
                    fillRule="evenodd"
                    fill="none"
                    stroke="var(--fo-text-muted)"
                    strokeWidth={focus === z.zone ? 3 : 1}
                    strokeDasharray={m.tier === 'early_read' ? '6 4' : m.tier === 'hidden' ? '2 4' : undefined}
                  />
                </g>
              );
            })}
            {/* Court lines */}
            <g stroke="var(--fo-text-muted)" strokeWidth="1.5" fill="none" opacity="0.8" pointerEvents="none">
              <line x1="220" y1="430" x2="280" y2="430" />
              <circle cx="250" cy="417.5" r="7.5" />
            </g>
            <g pointerEvents="none" fontFamily="var(--fo-font-mono)" fontSize="15" fontWeight="700" textAnchor="middle">
              {data.zones.map((z) => {
                const [x, y] = LABEL_AT[z.zone];
                const text = labelFor(z);
                return (
                  <text
                    key={z.zone}
                    x={x}
                    y={y}
                    fill="var(--fo-text)"
                    stroke="var(--fo-surface)"
                    strokeWidth="4"
                    paintOrder="stroke"
                    fontSize={text.length > 10 ? 12 : 15}
                    dominantBaseline={z.zone === 'corner_3' ? 'middle' : undefined}
                    transform={z.zone === 'corner_3' ? `rotate(-90 ${x} ${y})` : undefined}
                  >
                    {text}
                  </text>
                );
              })}
            </g>
          </svg>
          <p className="mt-2 text-xs text-slate-300">
            Labels are percentage points against this defense minus the league. Dots and + mean more than the league;
            hatching and − mean fewer (or, for contest, worse). Paler zones with a dashed edge are early reads.
          </p>
        </div>

        <div className="md:col-span-2 space-y-3 text-sm">
          <p className="text-slate-100 font-medium" data-testid={`${testIdPrefix}-sentence`}>
            {tsdSentence(zone, kind)}
          </p>
          <label className="block text-xs text-slate-300">
            Zone
            <select
              value={focus}
              onChange={(e) => setFocus(e.target.value as TsdZoneKey)}
              className="mt-1 block w-full bg-surface border border-slate-800 text-sm text-slate-200 rounded-lg px-2 py-1.5"
              data-testid={`${testIdPrefix}-zone-select`}
            >
              {data.zones.map((z) => (
                <option key={z.zone} value={z.zone}>{z.label}</option>
              ))}
            </select>
          </label>
          <ZoneDetail zone={zone} kind={kind} sampleUnit={data.sample_unit} opponentShots={data.opponent_shots} testIdPrefix={testIdPrefix} />
        </div>
      </div>

      <div className="overflow-x-auto">
        <table className="w-full text-xs" data-testid={`${testIdPrefix}-table`}>
          <caption className="text-left text-xs text-slate-300 pb-1">
            {data.team} defense, {data.season} through {data.through_date}: {data.opponent_shots.toLocaleString('en-US')}{' '}
            {data.sample_unit} in {data.games} games. Percentage points against this defense minus the league.
          </caption>
          <thead>
            <tr className="text-left text-slate-300 border-b border-slate-800">
              <th scope="col" className="py-1 pr-3">Zone</th>
              <th scope="col" className="py-1 pr-3 text-right">Shot share shift</th>
              <th scope="col" className="py-1 pr-3">Tier</th>
              <th scope="col" className="py-1 pr-3 text-right">Accuracy difference</th>
              <th scope="col" className="py-1">Tier</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-800/60 font-mono text-slate-200">
            {data.zones.map((z) => (
              <tr key={z.zone} data-testid={`${testIdPrefix}-row-${z.zone}`}>
                <td className="py-1 pr-3 font-sans">{z.label}</td>
                {(['share', 'contest'] as const).map((k) => (
                  <React.Fragment key={k}>
                    <td className={`py-1 pr-3 text-right ${z[k].tier === 'early_read' ? 'text-slate-400' : ''}`}>
                      {z[k].value === null ? '—' : `${signedPoints(z[k].value)} (${signedPoints(z[k].interval_lo)} to ${signedPoints(z[k].interval_hi)})`}
                    </td>
                    <td className="py-1 pr-3 font-sans text-slate-300">
                      {tierLabel(z[k])}
                      {z[k].tier === 'ranked' && z[k].percentile !== null ? `, ${Math.round(z[k].percentile!)}th pct` : ''}
                    </td>
                  </React.Fragment>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}

function ZoneDetail({
  zone,
  kind,
  sampleUnit,
  opponentShots,
  testIdPrefix,
}: {
  zone: TsdZone;
  kind: TsdMeasureKind;
  sampleUnit: string;
  opponentShots: number;
  testIdPrefix: string;
}) {
  const m = zone[kind];
  const pct = (x: number | null) => (x === null ? '—' : `${(x * 100).toFixed(1)}%`);
  return (
    <dl className="grid grid-cols-2 gap-2 text-xs" data-testid={`${testIdPrefix}-detail`} data-tier={m.tier}>
      <dt className="text-slate-400">Tier</dt>
      <dd className="text-slate-200" data-testid={`${testIdPrefix}-detail-tier`}>
        {m.hold
          ? tierLabel(m)
          : m.tier === 'early_read'
          ? `Early read, unranked (${opponentShots.toLocaleString('en-US')} ${sampleUnit}; ranked from ${m.minimums.ranked === null ? 'no sample size this season' : m.minimums.ranked.toLocaleString('en-US')})`
          : m.tier === 'hidden'
            ? `Not enough shots yet: ${opponentShots.toLocaleString('en-US')} ${sampleUnit}${m.minimums.early_read === null ? '; no sample size reaches an early read in one season' : `, ${m.minimums.early_read.toLocaleString('en-US')} needed`}`
            : 'Ranked'}
      </dd>
      {m.value !== null ? (
        <>
          <dt className="text-slate-400">{kind === 'share' ? 'Share against this defense' : 'Accuracy against this defense'}</dt>
          <dd className="font-mono text-slate-200">{pct(m.team_rate)}</dd>
          <dt className="text-slate-400">League</dt>
          <dd className="font-mono text-slate-200">{pct(m.league_rate)}</dd>
          <dt className="text-slate-400">Difference (95% interval)</dt>
          <dd className="font-mono text-slate-200">
            {signedPoints(m.value)} ({signedPoints(m.interval_lo)} to {signedPoints(m.interval_hi)}) pts
          </dd>
          {m.tier === 'ranked' && m.percentile !== null ? (
            <>
              <dt className="text-slate-400">Percentile</dt>
              <dd className="font-mono text-slate-200" title={`z-score ${m.z_league?.toFixed(2) ?? 'N/A'} among ranked defenses`}>
                {Math.round(m.percentile)}th (z {m.z_league?.toFixed(2) ?? 'N/A'})
              </dd>
            </>
          ) : null}
          <dt className="text-slate-400">{kind === 'share' ? 'Opponent shots here' : 'Opponent attempts here'}</dt>
          <dd className="font-mono text-slate-200">{zone.opponent_attempts.toLocaleString('en-US')}</dd>
          {m.agreement ? (
            <>
              <dt className="text-slate-400">Split-half agreement (RS-1)</dt>
              <dd className="font-mono text-slate-200">
                {m.agreement.r.toFixed(2)} at {m.agreement.n.toLocaleString('en-US')} shots
              </dd>
            </>
          ) : null}
        </>
      ) : null}
    </dl>
  );
}
