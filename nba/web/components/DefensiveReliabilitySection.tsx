/**
 * Section 8 of /players/leaders/methodology: reliability of the defensive
 * measures (front-office#335 RS-1). Every number is read from
 * leader_methodology.json `defensive`; nothing is computed or typed in.
 * Minimums shown here are recommendations for the owner to confirm and are
 * not used by any page.
 */
import React from 'react';
import type { DefensiveReliabilityStudy, LeaderCrossing } from '@/lib/leaderMethodologyTypes';
import { DefensiveReliabilityCharts } from '@/components/LeaderMethodologyCharts';

const card = 'rounded-xl border border-slate-800 bg-surface-raised/60 p-4';
const tableWrap = 'relative overflow-x-auto rounded-lg border border-slate-800';
const th = 'px-3 py-2 font-semibold text-left';
const td = 'px-3 py-2';
const mono = 'font-mono tabular-nums';

const fmtN = (n: number | null | undefined) => (n === null || n === undefined ? null : n.toLocaleString('en-US'));

function crossingText(cx: LeaderCrossing | undefined): string {
  if (!cx || cx.point === null) return 'not reached';
  const lo = fmtN(cx.lo) ?? 'beyond grid';
  const hi = fmtN(cx.hi) ?? 'beyond grid';
  return `${fmtN(cx.point)} [${lo}, ${hi}]`;
}

function atBar(list: LeaderCrossing[], bar: number): LeaderCrossing | undefined {
  return list.find((c) => Math.abs(c.bar - bar) < 1e-9);
}

export function DefensiveReliabilitySection({ study, bars }: { study: DefensiveReliabilityStudy; bars: number[] }) {
  const entries = Object.entries(study.stats);
  const never05 = study.never_crosses.filter((n) => n.bar === 0.5);
  const never07 = study.never_crosses.filter((n) => n.bar === 0.7 && !never05.some((m) => m.key === n.key));
  const reduced = study.run === 'reduced';

  return (
    <section id="defensive" aria-labelledby="defensive-h" className="space-y-3" data-testid="defensive-section">
      <h2 id="defensive-h" className="text-lg font-semibold text-slate-100">
        8. Defensive measures: how quickly they settle ({study.issue})
      </h2>
      <div className={`${card} space-y-2`}>
        <p>
          The same study extended to what opponents do while a player is on the floor, or against a team&rsquo;s
          defense: where they shoot (<strong className="text-slate-100">deterrence</strong>, the shift in the share of
          their shots in a zone) and how well (<strong className="text-slate-100">contest</strong>, the shift in their
          accuracy there). These are on/off and against-this-defense descriptions, not causes: teammates and opponents
          are not accounted for in the raw measures.
        </p>
        <p data-testid="defensive-run">
          {reduced ? (
            <strong className="text-amber-300">
              Reduced run: {study.n_boot.toLocaleString('en-US')} bootstrap resamples instead of 1,000. Point values
              are final; intervals are approximate until the full run.
            </strong>
          ) : (
            <>Full run: {study.n_boot.toLocaleString('en-US')} bootstrap resamples, seed {study.settings.seed}.</>
          )}{' '}
          Seasons {study.settings.seasons.join(', ')}; {study.player_seasons.toLocaleString('en-US')} player-seasons,{' '}
          {study.team_seasons.toLocaleString('en-US')} team-seasons.
        </p>
        <ul className="list-disc pl-5 space-y-1.5">
          <li>
            <strong className="text-slate-100">Halves:</strong> {study.halving_method}
          </li>
          <li>
            <strong className="text-slate-100">Player sample:</strong> opponent shots faced while on the floor (all
            zones). Deterrence is his on-floor share of opponent shots in the zone minus the off-floor share in the same
            games; contest is the same for opponent accuracy.
          </li>
          <li>
            <strong className="text-slate-100">Team sample:</strong> opponent shots faced. A team has no off-floor
            sample, so its share (accuracy) is compared with the league&rsquo;s that season.
          </li>
          <li>
            <strong className="text-slate-100">rimDeterrenceIndex and rimDfgDelta (box-score formula)</strong> use
            minutes as the sample, because this study measured the old box-score formulas (blocks and defensive rebounds
            per 36 plus matchup shares), not opponent shots. Their high agreement comes from those box-score inputs, not
            from measured opponent shooting. The players could have been joined to on-floor shots (the review in
            front-office#336 did so); since that review the Defense page&rsquo;s rim number is the measured player rim
            deterrence above, not the formula.
          </li>
          <li>
            <strong className="text-slate-100">Opponent-shot grid:</strong> the attempts grid of the original study
            (10 to 800), extended in the same style to {fmtN(study.settings.grid_shots[study.settings.grid_shots.length - 1])},
            because a regular&rsquo;s half-season holds about 2,000 on-floor opponent shots. Games are whole, so a
            team sample is never smaller than one game (about 88 shots).
          </li>
        </ul>
      </div>

      <DefensiveReliabilityCharts study={study} bars={bars} />

      <div className={tableWrap} role="region" aria-label="Defensive crossing points">
        <table className="w-full text-xs" data-testid="defensive-crossings">
          <caption className="px-3 py-2 text-left text-slate-400">
            Split-half crossing points: sample per half at which agreement first reaches the bar [bootstrap 95%].
          </caption>
          <thead className="bg-slate-900/80 text-slate-400">
            <tr>
              <th scope="col" className={th}>Measure</th>
              <th scope="col" className={th}>Sample unit</th>
              <th scope="col" className={th}>0.5</th>
              <th scope="col" className={th}>0.6</th>
              <th scope="col" className={th}>0.7</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-800/70">
            {entries.map(([key, st]) => (
              <tr key={key} data-testid={`defensive-row-${key}`}>
                <td className={`${td} font-medium text-slate-100`}>{st.label}</td>
                <td className={td}>{st.unit_label}</td>
                {[0.5, 0.6, 0.7].map((b) => (
                  <td key={b} className={`${td} ${mono}`}>
                    {crossingText(atBar(st.crossings.split_half, b))}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <div className={`${card} space-y-2`} data-testid="defensive-never-crosses">
        <h3 className="text-sm font-bold text-slate-100">Measures that do not settle in one season</h3>
        <p>
          Never reach 0.5 in one season ({never05.length}):{' '}
          {never05.length ? never05.map((n) => n.label).join('; ') : 'none'}.
        </p>
        <p>
          Reach 0.5 but never 0.7 in one season ({never07.length}):{' '}
          {never07.length ? never07.map((n) => n.label).join('; ') : 'none'}.
        </p>
      </div>

      <div className={`${card} space-y-2`} data-testid="defensive-prior-test">
        <h3 className="text-sm font-bold text-slate-100">Starting estimate from earlier seasons (test only)</h3>
        <p>{study.earlier_seasons_note}</p>
        <p className="text-xs text-slate-400">
          For each measure above, the previous season&rsquo;s value is blended with the current season&rsquo;s first n
          shots as (n &times; current + K &times; previous) / (n + K), with K fitted to the measure&rsquo;s own
          split-half curve. Both the blend and the current-season value alone are compared with the rest of that
          season. A crossing at the smallest sample means the earlier season carries the estimate on its own.
        </p>
        <div className={tableWrap}>
          <table className="w-full text-xs">
            <thead className="bg-slate-900/80 text-slate-400">
              <tr>
                <th scope="col" className={th}>Measure</th>
                <th scope="col" className={th}>K</th>
                <th scope="col" className={th}>Rest-of-season 0.5, current season only</th>
                <th scope="col" className={th}>0.5 with starting estimate</th>
                <th scope="col" className={th}>0.7 with starting estimate</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/70">
              {study.prior_test.map((p) => (
                <tr key={p.key} data-testid={`prior-row-${p.key}`}>
                  <td className={`${td} text-slate-100`}>{p.label}</td>
                  <td className={`${td} ${mono}`}>{Math.round(p.shrinkage_k).toLocaleString('en-US')}</td>
                  <td className={`${td} ${mono}`}>{crossingText(p.crossings_raw[0])}</td>
                  <td className={`${td} ${mono}`}>{crossingText(p.crossings_with_start[0])}</td>
                  <td className={`${td} ${mono}`}>{crossingText(p.crossings_with_start[1])}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      <div className={tableWrap} role="region" aria-label="Recommended defensive minimums">
        <table className="w-full text-xs" data-testid="defensive-recommended">
          <caption className="px-3 py-2 text-left text-amber-300">
            Recommended minimums, pending owner confirmation. Not used by any page yet.
          </caption>
          <thead className="bg-slate-900/80 text-slate-400">
            <tr>
              <th scope="col" className={th}>Measure</th>
              <th scope="col" className={th}>Early read (0.5)</th>
              <th scope="col" className={th}>Ranked (0.7)</th>
              <th scope="col" className={th}>Status</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-800/70">
            {study.recommended_minimums.map((r) => (
              <tr key={r.key} data-testid={`recommended-row-${r.key}`}>
                <td className={`${td} text-slate-100`}>{r.label}</td>
                {[r.early_read, r.ranked].map((t) => (
                  <td key={t.tier} className={`${td} ${mono}`} title={t.note ?? undefined}>
                    {t.recommended_minimum === null
                      ? 'none (never reaches the bar)'
                      : `${fmtN(t.recommended_minimum)} ${r.unit_label}`}
                  </td>
                ))}
                <td className={td}>Recommended, owner to confirm</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <div className={`${card} space-y-2`} data-testid="defensive-pending">
        <h3 className="text-sm font-bold text-slate-100">Pending measures (not yet built)</h3>
        <ul className="list-disc pl-5 space-y-1 text-xs">
          {study.pending.map((p) => (
            <li key={p.key}>
              {p.label}: pending, waits for {p.depends_on}.
            </li>
          ))}
        </ul>
        <h3 className="pt-2 text-sm font-bold text-slate-100">Open for the owner</h3>
        <ul className="list-disc pl-5 space-y-1 text-xs">
          {study.owner_decisions_needed.map((d) => (
            <li key={d}>{d}</li>
          ))}
        </ul>
        <p className="pt-2 border-t border-slate-800 text-xs text-slate-400">
          Source: <code>{study.source_path}</code> &middot; run {study.run_date ?? 'unavailable'} &middot; SHA-256:{' '}
          <code className="break-all">{study.source_sha256}</code>
        </p>
      </div>
    </section>
  );
}
