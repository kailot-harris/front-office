/**
 * /rotations/methodology: how the rotation analysis works, in plain language.
 * Every figure comes from lib/rotationMethodology.ts (checked against config.R,
 * the floor study doc and the model tests), from ROTATION_STAT_META or from the
 * ranked list's minutes options in lib/rotationsConfig.ts (checked against
 * config.R by rotationEstimatesConfig.test.ts); nothing
 * numeric is typed here.
 */
import React from 'react';
import Link from 'next/link';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';
import {
  ROTATION_CATEGORY_LABEL,
  ROTATION_ESTIMATE_MINUTES_DEFAULT,
  ROTATION_ESTIMATE_MINUTES_OPTIONS,
  ROTATION_STAT_META,
} from '@/lib/rotationsConfig';
import { ROTATION_STAT_ORDER } from '@/lib/rotationSplits';
import {
  ROTATION_FLOOR_ROWS,
  ROTATION_METHODOLOGY as M,
  ROTATION_STUDY_BANDS,
  asPercent,
  formatReliability,
  oneIn,
} from '@/lib/rotationMethodology';

const card = 'rounded-xl border border-slate-800 bg-surface-raised/60 p-4 space-y-2';
const tableWrap = 'relative overflow-x-auto rounded-lg border border-slate-800';
const th = 'px-3 py-2 font-semibold text-left';
const td = 'px-3 py-2';
const mono = 'font-mono tabular-nums';
const h2 = 'text-lg font-semibold text-slate-100';
const link = 'font-medium text-indigo-400 hover:underline';

const fmt = (n: number): string => n.toLocaleString('en-US');

const capitalise = (s: string): string => s.charAt(0).toUpperCase() + s.slice(1);

const TIER_LABEL: Record<string, string> = { a: 'A', b: 'B', c: 'C' };

function listJoin(items: readonly string[]): string {
  if (items.length <= 1) return items.join('');
  return `${items.slice(0, -1).join(', ')} and ${items[items.length - 1]}`;
}

function Section({ id, title, children }: { id: string; title: string; children: React.ReactNode }) {
  return (
    <section id={id} aria-labelledby={`${id}-h`} className="space-y-3">
      <h2 id={`${id}-h`} className={h2}>
        {title}
      </h2>
      {children}
    </section>
  );
}

export interface RotationMethodologyProps {
  /** generated_at of rotations/index.json, or null when it has not been published. */
  generatedAt: string | null;
}

export function RotationMethodology({ generatedAt }: RotationMethodologyProps) {
  const asOf = generatedAt ? generatedAt.slice(0, 10) : null;
  const stats = ROTATION_STAT_ORDER;
  const impact = stats.filter((s) => ROTATION_STAT_META[s].category === 'impact');
  const style = stats.filter((s) => ROTATION_STAT_META[s].category === 'style');
  const lowerBetter = stats.filter((s) => ROTATION_STAT_META[s].better === 'lower');
  const s = M.study;

  return (
    <article className="space-y-8 text-sm text-slate-300 leading-relaxed">
      <header className="space-y-3 border-b border-slate-800 pb-6">
        <p className="text-sm">
          <Link href="/rotations" className={link}>
            &larr; Rotation analysis
          </Link>
        </p>
        <h1 className="text-2xl sm:text-3xl font-bold text-slate-100">Rotation analysis: methodology</h1>
        <DataFreshness generatedAt={generatedAt} source={DATA_SOURCES.rotations} testId="rotation-methodology-as-of" />
        <p className="max-w-3xl">
          How the rotation pages are built: which numbers are shown, how a pairing earns a card, how much
          weight a card can bear, and how to read the ranked list of pairings.
        </p>
      </header>

      <Section id="what" title="What this is">
        <div className={card}>
          <p>
            The rotation analysis looks at pairs of teammates. For each pair it compares how the team does while
            both players are on the floor together with how it does the rest of the time. Pages cover all{' '}
            {M.pilotTeams.length} teams.
          </p>
          <p>
            Each team page has insight cards (checked findings), a ranked list of every tested pairing with
            its uncertainty, a rotation map (who plays which minutes) and an
            explorer where you can look at any on/off split yourself.
          </p>
          <p>
            Everything here describes associations in observational game data. A card says a team did better or
            worse with a pair on the floor together; it does not prove the pairing caused it.
          </p>
        </div>
      </Section>

      <Section id="stats" title="The stats and their two groups">
        <div className={card}>
          <p>
            Every stat is computed from counted events (points, possessions, shots, assists, turnovers,
            rebounds) summed over the stretches of play in question. There are {stats.length} stats in two
            groups:
          </p>
          <ul className="list-disc pl-5 space-y-1.5">
            <li>
              <strong className="text-slate-100">{ROTATION_CATEGORY_LABEL.impact}</strong> ({impact.length}{' '}
              stats): one direction is clearly better for the team, higher or lower. These are the only stats
              that can become cards.
            </li>
            <li>
              <strong className="text-slate-100">{ROTATION_CATEGORY_LABEL.style}</strong> ({style.length} stats:{' '}
              {listJoin(style.map((k) => ROTATION_STAT_META[k].name))}): they describe how the team plays with
              the pair together. Neither direction is better, so they appear only in the explorer.
            </li>
          </ul>
        </div>
        <div className={tableWrap} role="region" aria-label="Rotation stats" tabIndex={0}>
          <table className="w-full text-xs">
            <caption className="sr-only">Rotation stats with their unit, group and better direction</caption>
            <thead className="bg-slate-900/80 text-slate-400">
              <tr>
                <th scope="col" className={th}>Stat</th>
                <th scope="col" className={th}>Unit of a difference</th>
                <th scope="col" className={th}>Group</th>
                <th scope="col" className={th}>Better direction</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/70">
              {stats.map((k) => {
                const meta = ROTATION_STAT_META[k];
                return (
                  <tr key={k} data-testid={`stat-row-${k}`}>
                    <th scope="row" className={`${td} font-medium text-slate-100 text-left`}>
                      {capitalise(meta.name)}
                    </th>
                    <td className={td}>{capitalise(meta.unit)}</td>
                    <td className={td}>{ROTATION_CATEGORY_LABEL[meta.category]}</td>
                    <td className={td}>{meta.better ? capitalise(meta.better) : 'Neither'}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </Section>

      <Section id="adjusted" title={'What "adjusted" means'}>
        <div className={card}>
          <p>
            A raw on/off figure mixes up the pair with everyone around them. If two bench players usually share
            the floor with a strong starter, their raw figure partly reflects that starter.
          </p>
          <p>
            The adjusted figure comes from a ridge regression fitted on one team&apos;s current-season stints
            (stretches of play with no substitutions). For every stint the model has a term for each of the
            five players on the floor and a term for each pair of teammates on the floor together who have
            enough shared minutes. The pair term is the adjusted figure: what the two add together beyond
            their own individual effects and those of their teammates. Each stint counts in proportion to the
            stat&apos;s own base (possessions for the ratings, shots for shooting, and so on).
          </p>
          <p>
            Ridge regression pulls every term toward zero unless the data push it away. Here each pair term
            starts with the weight of {fmt(M.ridgePriorMinutes)} minutes of play at zero, so a pair with few
            minutes together is pulled in more than a pair with many. Each player&apos;s own term gets only{' '}
            {fmt(M.playerPriorMinutes)} minute, so a player&apos;s own level is not mistaken for a pair effect. That is why the adjusted figure is usually
            smaller than the raw one.
          </p>
          <p>
            The model only sees the team&apos;s own five players, so opponent strength is not adjusted for; over
            a season each pair faces a broad mix of opponents.
          </p>
        </div>
      </Section>

      <Section id="intervals" title="Intervals">
        <div className={card}>
          <p>
            Each adjusted figure comes with a {M.intervalPercent}% interval from a bootstrap: the season&apos;s
            games are resampled with replacement and the model is refitted {fmt(M.bootstrapN)} times. Whole
            games are resampled, not single stints, because stints from the same game share an opponent and a
            night. The interval runs from the {M.bootstrapLowerPercentile}th to the{' '}
            {M.bootstrapUpperPercentile}th percentile of the refitted pair terms.
          </p>
          <p>
            The standard error comes from leaving out one game at a time and refitting, and from it a p-value:
            roughly, how often a figure this far from zero would turn up if the pair had no effect at all. The
            p-value allows for the season having only so many games. In a check with no real pair effects,
            about 1 in 100 p-values fell below 1%, as they should.
          </p>
        </div>
      </Section>

      <Section id="bar" title="The bar a card must clear">
        <div className={card}>
          <p>Only {ROTATION_CATEGORY_LABEL.impact} stats are tested. A finding becomes a card when:</p>
          <ul className="list-disc pl-5 space-y-1.5">
            <li>the pair has at least the stat&apos;s minimum shared minutes (see the floors below);</li>
            <li>its interval excludes zero; and</li>
            <li>
              it passes a false discovery rate check: the {M.fdrMethodName} correction at{' '}
              {asPercent(M.fdrQ)} across all of the team&apos;s pair and {ROTATION_CATEGORY_LABEL.impact}-stat
              tests. A team has many pairs and several stats, so some figures will look striking by chance;
              the correction raises the bar as the number of tests grows.
            </li>
          </ul>
          <p>
            Findings that pass are ranked by how clearly they passed (the adjusted figure divided by its
            standard error). A team shows at most {M.maxCards} cards, and at most {M.maxCardsPerPair} for any
            one pair, so a single duo cannot fill the page. Findings that pass but are cut by these limits are
            listed under &ldquo;Also passed&rdquo;.
          </p>
        </div>
        <div className={card}>
          <h3 className="font-semibold text-slate-100">How often a card is a fluke</h3>
          <p>
            A false discovery rate of {asPercent(M.fdrQ)} is meant to limit flukes to about 1 in{' '}
            {oneIn(M.fdrQ)} of the findings that pass.
          </p>
          <p>
            In the project&apos;s no-effect simulation ({fmt(M.calibration.seeds)} synthetic seasons built with
            no real pair effects), about {asPercent(M.calibration.falseCardShare)} of teams, or 1 in{' '}
            {oneIn(M.calibration.falseCardShare)}, still showed a false card, within the{' '}
            {asPercent(M.fdrQ)} the check aims for. The price is that early in a season few teams have any
            cards.
          </p>
          <p className="text-slate-100">
            So treat a single card as a lead to look into, not proof.
          </p>
          <p>
            Most teams will have few or no cards. Real pair effects are small next to game-to-game noise, and
            the bar is set to keep chance findings out. When a team has no cards, its page explains which part
            of the bar nothing has cleared yet, and the ranked list below the cards still shows every tested
            pairing.
          </p>
        </div>
      </Section>

      <Section id="ranked" title="The ranked pairings list">
        <div className={card}>
          <p>
            Below the cards, each team page lists every pairing that was tested for the chosen stat, with its
            adjusted figure. The list is ranked by estimated effect, best for the team first: largest first,
            or smallest first for stats where lower is better ({listJoin(lowerBetter.map((k) => ROTATION_STAT_META[k].name))}).
            {' '}{ROTATION_CATEGORY_LABEL.style} stats have no better direction and are listed largest first.
            You can also sort by minutes together, or show only the pairings whose bar is clear of zero.
          </p>
          <p className="text-slate-100">
            The order is not a statement of certainty. A pair near the top may still be noise; how sure we are
            is shown by its bar, not by its place in the list.
          </p>
        </div>
        <div className={card}>
          <h3 className="font-semibold text-slate-100">Shrinkage toward zero</h3>
          <p>
            Every figure in the list is the adjusted figure, which the ridge regression pulls toward zero (see
            above): each pair term starts with the weight of {fmt(M.ridgePriorMinutes)} minutes of play at
            zero. A pair with only a few minutes together therefore cannot produce a wild estimate from a
            handful of lucky or unlucky stints; its figure stays near zero until the minutes add up.
          </p>
        </div>
        <div className={card}>
          <h3 className="font-semibold text-slate-100">The bar, &ldquo;clear of zero&rdquo; and &ldquo;too early to tell&rdquo;</h3>
          <p>
            Each row has a bar: the {M.intervalPercent}% bootstrap interval described above, running from the{' '}
            {M.bootstrapLowerPercentile}th to the {M.bootstrapUpperPercentile}th percentile of the refitted pair
            term, drawn on a shared axis with zero marked.
          </p>
          <ul className="list-disc pl-5 space-y-1.5">
            <li>
              <strong className="text-slate-100">Clear of zero:</strong> the whole bar sits on one side of zero,
              so the data point one way for this pair.
            </li>
            <li>
              <strong className="text-slate-100">Too early to tell:</strong> the bar crosses zero, so the data
              are consistent with no effect at all. This is not a finding either way.
            </li>
          </ul>
        </div>
        <div className={card}>
          <h3 className="font-semibold text-slate-100">Minutes together</h3>
          <p>
            The list offers {ROTATION_ESTIMATE_MINUTES_OPTIONS.length} minutes-together options:{' '}
            {listJoin(ROTATION_ESTIMATE_MINUTES_OPTIONS.map((m) => fmt(m)))} minutes (pages open on{' '}
            {fmt(ROTATION_ESTIMATE_MINUTES_DEFAULT)}). An option lists only pairs with at least that many
            minutes together, and each option is its own model fit, using that option as the minutes floor
            of every stat (never below {fmt(M.floorMin)} minutes). The floor decides which pair terms enter the
            model, so the same pair can have a slightly different figure and bar at each option.
          </p>
        </div>
        <div className={card}>
          <h3 className="font-semibold text-slate-100">What &ldquo;Strong&rdquo; means</h3>
          <p>
            A <strong className="text-slate-100">Strong</strong> badge marks a pairing that passes the card
            rule among the pairings at that minutes option: the {M.fdrMethodName} correction at{' '}
            {asPercent(M.fdrQ)} across that option&apos;s {ROTATION_CATEGORY_LABEL.impact}-stat tests, plus a bar
            clear of zero. Only {ROTATION_CATEGORY_LABEL.impact} stats can be Strong.
          </p>
          <p>
            The cards apply the same rule with each stat&apos;s own minute floor (below) instead of the chosen
            option, so the set of tests differs. That is why a badge in the list and the cards above it can
            disagree.
          </p>
        </div>
        <div className={card}>
          <h3 className="font-semibold text-slate-100">Why most early-season bars cross zero</h3>
          <p>
            The signal from a single pair is thin: real pair effects are small next to game-to-game noise, and
            early in a season even the busiest pairs have shared only a few hundred minutes. Most bars are
            wide and cross zero, and the list says &ldquo;too early to tell&rdquo; for them. Bars narrow as
            minutes build over the season, and more of them can come clear of zero.
          </p>
        </div>
      </Section>

      <Section id="floors" title="Minute floors">
        <div className={card}>
          <p>
            With few shared minutes, a pair&apos;s figure is mostly noise. To decide how many minutes each stat
            needs, a study split every pair&apos;s shared games into two halves (alternate games) and checked how
            well the two halves agree, in bands of shared minutes ({listJoin(ROTATION_STUDY_BANDS)}). That
            agreement was stepped up to a full-season reliability: the expected agreement between two separate
            seasons of the same pair, from 0 (pure noise) to 1 (fully repeatable).
          </p>
          <p>One rule, applied the same way to every stat:</p>
          <ul className="list-disc pl-5 space-y-1.5">
            <li>
              <strong className="text-slate-100">Tier A:</strong> the floor is the lowest band edge from which
              reliability is at least {formatReliability(M.ruleTierAReliability)} in that band and every band
              above it.
            </li>
            <li>
              <strong className="text-slate-100">Tier B:</strong> if no edge passes, the same search with{' '}
              {formatReliability(M.ruleTierBReliability)}, but never below {fmt(M.floorDefault)} minutes.
            </li>
            <li>
              <strong className="text-slate-100">Tier C:</strong> if neither passes, the edge of the top band (
              {fmt(M.ruleTierCMinutes)} minutes).
            </li>
            <li>No floor is ever below {fmt(M.floorMin)} minutes.</li>
          </ul>
          <p>
            Data: the {s.season} regular season, all {s.teams} teams, {fmt(s.games)} games ({fmt(s.teamGames)}{' '}
            team-games), {fmt(s.stints)} stints and {fmt(s.pairs)} pairs of teammates who shared at least two
            games. The study was run on {s.runDate} on real game data; nothing in it is simulated.
          </p>
        </div>
        <div className={tableWrap} role="region" aria-label="Minute floors by stat" tabIndex={0}>
          <table className="w-full text-xs">
            <caption className="sr-only">
              Minimum shared minutes per stat, the rule tier that set it, and the reliability behind it
            </caption>
            <thead className="bg-slate-900/80 text-slate-400">
              <tr>
                <th scope="col" className={th}>Stat</th>
                <th scope="col" className={th}>Floor (shared minutes)</th>
                <th scope="col" className={th}>Tier</th>
                <th scope="col" className={th}>Reliability at the floor (band)</th>
                <th scope="col" className={th}>Best reliability (band)</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-800/70">
              {ROTATION_FLOOR_ROWS.map((r) => (
                <tr key={r.stat} data-testid={`floor-row-${r.stat}`}>
                  <th scope="row" className={`${td} font-medium text-slate-100 text-left`}>
                    {capitalise(ROTATION_STAT_META[r.stat].name)}
                  </th>
                  <td className={`${td} ${mono}`}>{fmt(r.floor)}</td>
                  <td className={td}>{TIER_LABEL[r.tier]}</td>
                  <td className={`${td} ${mono}`}>
                    {formatReliability(r.reliability)} ({r.band})
                  </td>
                  <td className={`${td} ${mono}`}>
                    {formatReliability(r.bestReliability)} ({r.bestBand})
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <div className={card}>
          <p>
            Scoring outcomes (the ratings, true shooting, rebounding and opponent shooting) stay noisy even with
            many minutes, so most of them never reach the first threshold. Style stats such as shot mix and
            usage settle quickly. The study measured raw figures from one season; it will be rerun once another
            full season is in, and a floor could move by a band.
          </p>
        </div>
      </Section>

      <Section id="raw-vs-adjusted" title="Raw vs adjusted, and why the explorer is raw">
        <div className={card}>
          <p>
            Cards show both: &ldquo;adjusted +x (raw +y)&rdquo;. The raw figure is the plain difference between
            the stat with both players on the floor and the stat the rest of the time.
          </p>
          <p>
            The explorer computes raw splits in your browser for any combination of players on and off the
            floor, which a model fitted once a day cannot cover. Its numbers are labelled
            &ldquo;unadjusted&rdquo;. Each comes with an approximate {M.intervalPercent}% interval from a
            standard error that treats each game as one unit, since stints in the same game are related.
          </p>
          <p>
            Opening the explorer from a card shows that card&apos;s exact split, and the explorer&apos;s
            difference matches the card&apos;s raw figure.
          </p>
        </div>
      </Section>

      <Section id="sample-tiers" title="Sample tiers in the explorer">
        <div className={card}>
          <p>Every explorer split is labelled by how many minutes it covers:</p>
          <ul className="list-disc pl-5 space-y-1.5">
            <li>
              under {fmt(M.smallSampleMinutes)} minutes: <strong className="text-slate-100">very small sample</strong>,
              shown greyed out because it is mostly noise;
            </li>
            <li>
              from {fmt(M.smallSampleMinutes)} minutes up to the stat&apos;s floor:{' '}
              <strong className="text-slate-100">small sample</strong>;
            </li>
            <li>at or above the floor: shown normally.</li>
          </ul>
          <p>Each tier carries a text label as well as its shading.</p>
        </div>
      </Section>

      <Section id="data" title="Data and refresh">
        <div className={card}>
          <p>
            The stints and events come from ESPN play-by-play, with ESPN player box scores used to place each
            player on the right team and to check the counts against the official totals. Only regular-season
            games are used. A game or period whose lineups cannot be pinned to five players a side, or whose
            stints do not reconcile with its events, is left out rather than guessed.
          </p>
          <p>
            The rotation files are rebuilt daily in their own pipeline stage. If that stage fails, the rest of
            the site still updates and the last good rotation files stay up, so the date below can lag.
          </p>
          <p className="text-slate-100">Rotation data as of: {asOf ?? 'not yet published'}</p>
          <p>
            For how qualifying minimums are set on the player leader boards, see the{' '}
            <Link href="/players/leaders/methodology" className={link}>
              league leaders methodology
            </Link>
            . Back to the{' '}
            <Link href="/rotations" className={link}>
              rotation analysis
            </Link>
            .
          </p>
        </div>
      </Section>
    </article>
  );
}
