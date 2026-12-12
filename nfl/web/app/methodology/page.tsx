import React from 'react';
import {
  getCoverageIndex,
  getDefenceDeterrence,
  getPlayerDnaProfiles,
  getPlayerLeaders,
  getRushingIndex,
  getStandardScoresBlock,
} from '@/lib/data';
import { StandardScoresMethodology } from '@/components/StandardScoresMethodology';
import type { PlayerLeadersWithScores } from '@/lib/standardScoreDisplay';
import { COVERAGE_LABEL } from '@/lib/coverageDefenders';
import { cellLabel, STAT_LABEL } from '@/lib/defenceDeterrence';
import { GlossaryTerm } from '@/components/Glossary';
import { MethodologyPage, MethodologySection, MethodologyLink } from '@/components/MethodologyNotes';
import { DATA_SOURCES, generatedAtOf } from '@/lib/dataStamp';

export const metadata = {
  title: 'Methodology | NFL Front Office',
  description:
    'How the NFL projections are built: the 1,000-season simulation, the two-model blend, and notes for every feature page.',
};

const SUB_PAGES: { href: string; label: string }[] = [
  { href: '/matchups/methodology/', label: 'Matchups' },
  { href: '/diagnostics/methodology/', label: 'Diagnostics' },
  { href: '/variants/methodology/', label: 'Variants' },
  { href: '/momentum/methodology/', label: 'Momentum' },
  { href: '/playoffs/methodology/', label: 'Playoffs' },
  { href: '/coaches/methodology/', label: 'Coaches' },
];

export default function MethodologyHubPage() {
  const dna = getPlayerDnaProfiles();
  const deterrence = getDefenceDeterrence();
  const rushing = getRushingIndex();
  const coverage = getCoverageIndex();
  // Percentiles and z-scores (front-office#386): every published block, read at build time.
  const leaders = getPlayerLeaders() as PlayerLeadersWithScores | null;
  const scoreOthers = [
    { source: 'player_qb_profiles.json', block: getStandardScoresBlock('player_qb_profiles.standard_scores.json') },
    { source: 'clutch_leverage_metrics.json', block: getStandardScoresBlock('clutch_leverage_metrics.standard_scores.json') },
    { source: 'passing_index.json', block: getStandardScoresBlock('passing_index.standard_scores.json') },
    { source: 'player_dna_profiles.json', block: dna.standard_scores ?? null },
  ];
  const rushWithMinimum = rushing ? rushing.minimums.filter((m) => m.min_carries_early_read !== null) : [];
  const tierOf = (id: string) => deterrence?.reliability.qualifies.find((q) => q.measure_id === id);
  // The grid and lane figures (#339); the coarser groupings (#358) are summarised in their own table.
  const detailMeasures = deterrence
    ? deterrence.reliability.measures.filter((m) => (m.view === undefined || m.view === 'pass_grid' || m.view === 'run_lanes') && m.category !== 'all')
    : [];
  const rankedMeasures = detailMeasures.filter((m) => (tierOf(m.measure_id)?.ranked ?? 0) > 0);
  const readable = detailMeasures.filter((m) => (tierOf(m.measure_id)?.early_read ?? 0) > 0 && !rankedMeasures.includes(m));
  const viewRows = deterrence?.views ?? [];
  const pooling = deterrence?.pooling ?? [];
  const summaryRows = deterrence?.reliability.summary ?? [];
  const gamesFor = (viewId: string, key: 'games_early_read' | 'games_ranked') => {
    // Only figures that are shown this season: a hidden figure can touch a bar on the curve while its full-season agreement does not.
    const tierShown = key === 'games_ranked' ? (m: (typeof summaryRows)[number]) => m.ranked > 0 : (m: (typeof summaryRows)[number]) => m.ranked + m.early_read > 0;
    const g = summaryRows.filter((m) => m.view === viewId && m.category !== 'all' && m[key] !== null && tierShown(m)).map((m) => m[key] as number);
    return g.length ? Math.min(...g) : null;
  };
  const pct = (x: number) => `${Math.round(x * 100)}%`;
  const describe = (ms: typeof readable) =>
    ms
      .map((m) => `${cellLabel(m.category).toLowerCase()} ${m.family === 'pass' ? 'passes' : 'runs'}, ${STAT_LABEL[m.stat].toLowerCase()} (${(m.full_season.r_sb ?? 0).toFixed(2)})`)
      .join('; ');

  return (
    <MethodologyPage
      title="Methodology"
      intro="How the numbers on this site are made. Each section holds the detail that used to sit on the page it describes."
      backHref="/"
      backLabel="Back to home"
      generatedAt={generatedAtOf(dna)}
      source={DATA_SOURCES.nflverseNgs}
    >
      <MethodologySection id="pages" title="Methodology by page">
        <ul className="flex flex-wrap gap-x-4 gap-y-1">
          {SUB_PAGES.map((p) => (
            <li key={p.href}>
              <MethodologyLink href={p.href}>{p.label} →</MethodologyLink>
            </li>
          ))}
        </ul>
      </MethodologySection>

      <MethodologySection id="simulation" title="Season simulation">
        <p>
          Probabilistic simulation engine across all 32 NFL franchises, synthesizing Ridge regression,{' '}
          <GlossaryTerm term="Elo" className="text-slate-300" /> ratings,{' '}
          <GlossaryTerm term="EPA" className="text-slate-300" />
          /play efficiency, situational fatigue, and projected margins.
        </p>
        <p>
          Each team&apos;s row shows a <strong>projected win total</strong> built from 1,000 simulated seasons, not
          just this week&apos;s record. <strong>Playoff chances</strong> and <strong>Super Bowl chances</strong> are the
          share of those simulations in which a team makes the postseason or wins it all. Switch to the Table or
          Division tabs for the full 32-team breakdown, or use Model Projections vs. Reality to compare the
          model&apos;s view against what has actually happened this season.
        </p>
      </MethodologySection>

      <MethodologySection id="win-distribution" title="Win distribution chart">
        <p>
          1,000-season Monte Carlo win distributions: Whiskers (p10–p90 range), Box (p25–p75 interquartile range),
          Diamond (Projected Wins).
        </p>
      </MethodologySection>

      <MethodologySection id="teams" title="Teams">
        <p>
          Granular down-by-down and situational efficiency: <GlossaryTerm term="EPA" className="text-slate-300" /> per
          play, Success Rate, <GlossaryTerm term="CPOE" className="text-slate-300" />, and 4-quadrant efficiency
          mapping.
        </p>
      </MethodologySection>

      <MethodologySection id="quarterbacks" title="Quarterbacks">
        <p>
          Rolling per-dropback <GlossaryTerm term="EPA" className="text-slate-300" /> and{' '}
          <GlossaryTerm term="CPOE" className="text-slate-300" /> derived from play-by-play tracking. Integrated with
          backup quarterback injury penalties and rookie usage ramps.
        </p>
      </MethodologySection>

      <MethodologySection id="passing" title="Passing">
        <p>
          Interactive spatial throw charts: 12 discrete depth and horizontal sectors, rolling{' '}
          <GlossaryTerm term="CPOE" className="text-slate-300" /> baselines, and empirical{' '}
          <GlossaryTerm term="EPA" className="text-slate-300" /> per pass attempt.
        </p>
      </MethodologySection>

      <MethodologySection id="defence-deterrence" title="Against each defense (deterrence and contest)">
        <p>
          For every defense, the passing charts page and the team pages show where opponents threw and ran against this
          defense, and how those plays went. Passes fall in a grid of three directions (left, middle, right) by two depths
          (short, deep), from the play-by-play fields <code>pass_location</code> and <code>pass_length</code>; mean{' '}
          <code>air_yards</code> per cell is kept as context. Designed runs fall in seven lanes from left end to right end, from{' '}
          <code>run_location</code> with <code>run_gap</code> (the middle is one lane). Sacks, scrambles, two-point tries and
          throws with no charted direction or depth have no cell.
        </p>
        <p>
          <strong>Where they went</strong> is the share of this defense&apos;s opponent plays that went to a cell, minus the
          share those same offenses sent there against every other defense. Each opponent counts in proportion to its plays
          against this defense, so a defense that met pass-heavy or run-heavy offenses is compared with those offenses, not
          with the league. <strong>Success rate</strong> and <GlossaryTerm term="EPA" className="text-slate-300" /> per play are
          compared the same way within each cell. A defense whose opponents did exactly what they did against everyone else
          shows zero. These are descriptions of what happened against this defense, not of why.
        </p>
        <p>
          Each figure has a 95% interval from resampling the defense&apos;s games (1,000 resamples). Only the current season is
          used, for every figure and for the reliability check; no earlier season enters any number.
        </p>
        <p>
          <strong>Reliability.</strong> The split-half method of the league-leader reliability study is applied to each of the 39
          figures (6 cells and 7 lanes, three figures each): each defense&apos;s games in week order, odd games against even
          games, correlated across the 32 defenses, then projected to the full sample (Spearman-Brown). The minimum sample for
          each tier is where that curve first reaches the bar, in plays, not chosen by hand. A figure is ranked, with a
          percentile, at agreement 0.7 or higher with enough plays; from 0.5 to 0.7 it is shown grayed as an early read,
          unranked, with its play count; below 0.5 it is hidden. The z-score appears only in the tooltip and the detail panel.
        </p>
        {deterrence ? (
          <p data-testid="deterrence-reliability-summary">
            This season (through week {deterrence.through_week}):{' '}
            {rankedMeasures.length
              ? `${rankedMeasures.length} of ${detailMeasures.length} grid and lane figures are ranked (${describe(rankedMeasures)}). `
              : 'no figure qualifies to be ranked. '}
            {readable.length
              ? `${readable.length} of ${detailMeasures.length} are shown as early reads: ${describe(readable)}. The rest are hidden.`
              : 'No other figure qualifies as an early read; the rest are hidden.'}
          </p>
        ) : null}
        <p>
          <strong>Coarser groupings.</strong> Six cells and seven lanes split a defense&apos;s plays thinly, so most of those figures
          stay below the bars for much of a season. Each family is also grouped more coarsely, and every grouping goes through the
          same split-half check with the same bars: passes by direction alone (left, middle, right) and by depth alone (short,
          deep); runs by direction alone (left, middle, right) and inside (the middle and the guard gaps) against outside (the
          tackle and end gaps). A grouping uses every play with its own field recorded, so a throw with a direction but no depth
          still counts by direction. Each section opens on the finest grouping where most of its figures pass the bars; if none
          does, on the one that shows the most. The grid and the seven lanes stay as the detail view.
        </p>
        <p>
          <strong>Contest over all plays.</strong> Success rate and EPA per play are also pooled over every charted pass (or
          designed run) against a defense. Each play is still compared with its own offense in its own cell, so the pooled figure
          is the play-weighted mean of the cell shifts and goes through the same check.
        </p>
        {viewRows.length ? (
          <div className="overflow-x-auto">
            <table className="w-full text-xs" data-testid="deterrence-groupings-table">
              <caption className="pb-1 text-left text-slate-400">
                Figures by grouping this season (all defenses, categories and the three figures), and the fewest games a shown figure
                in the grouping needs to reach each bar.
              </caption>
              <thead>
                <tr className="text-left text-slate-400">
                  <th scope="col" className="py-1 pr-2 font-semibold">Grouping</th>
                  <th scope="col" className="py-1 pr-2 text-right font-semibold">Figures</th>
                  <th scope="col" className="py-1 pr-2 text-right font-semibold">Ranked (0.7)</th>
                  <th scope="col" className="py-1 pr-2 text-right font-semibold">Early read (0.5)</th>
                  <th scope="col" className="py-1 pr-2 text-right font-semibold">Shown</th>
                  <th scope="col" className="py-1 pr-2 text-right font-semibold">Games to 0.5</th>
                  <th scope="col" className="py-1 text-right font-semibold">Games to 0.7</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-800/60 text-slate-200">
                {viewRows.map((v) => {
                  const isDefault = deterrence?.default_view?.[v.family]?.view === v.id;
                  const ge = gamesFor(v.id, 'games_early_read');
                  const gr = gamesFor(v.id, 'games_ranked');
                  return (
                    <tr key={v.id} data-view={v.id}>
                      <th scope="row" className="py-1 pr-2 text-left font-normal">
                        {v.family === 'pass' ? 'Passes' : 'Runs'}: {v.label.toLowerCase()}
                        {v.detail ? ' (detail)' : ''}
                        {isDefault ? ' (default)' : ''}
                      </th>
                      <td className="py-1 pr-2 text-right font-mono">{v.figures}</td>
                      <td className="py-1 pr-2 text-right font-mono">{v.ranked}</td>
                      <td className="py-1 pr-2 text-right font-mono">{v.early_read}</td>
                      <td className="py-1 pr-2 text-right font-mono">{pct(v.shown_share)}</td>
                      <td className="py-1 pr-2 text-right font-mono">{ge ?? '—'}</td>
                      <td className="py-1 text-right font-mono">{gr ?? '—'}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        ) : null}
        {pooling.length ? (
          <p data-testid="deterrence-pooling-summary">
            Pooling contest this season:{' '}
            {pooling
              .map(
                (p) =>
                  `${p.family === 'pass' ? 'passes' : 'runs'}, ${STAT_LABEL[p.stat].toLowerCase()}: agreement ${(p.pooled_full_season_r_sb ?? 0).toFixed(2)} pooled against ${(p.cells_best_full_season_r_sb ?? 0).toFixed(2)} for the best single ${p.family === 'pass' ? 'cell' : 'lane'}, ${p.pooled_ranked ? 'ranked' : p.pooled_early_read ? 'an early read' : 'hidden'}`,
              )
              .join('; ')}
            .
          </p>
        ) : null}
        <p>
          <strong>Limits.</strong> Cells and lanes are charted directions and depths, not field coordinates. The data hold no
          information on where defenders lined up, so no figure is tied to any defender or alignment. Game situation is not
          adjusted for beyond comparing the same offenses.
        </p>
      </MethodologySection>

      <MethodologySection id="run-direction" title="Run direction by rusher">
        <p>
          The passing charts page (view &ldquo;Run direction by rusher&rdquo;) and the player panel show, for every rusher with a
          designed carry this season, his carries in seven lanes from left end to right end, from <code>run_location</code> with{' '}
          <code>run_gap</code> (the middle is one lane; the same lanes as the defense view above). Designed carries only: no
          scrambles, kneels or two-point tries. A carry with no recorded lane is counted but has no lane.
        </p>
        <p>
          In each lane the chart gives carries and their share of his laned carries, yards per carry, success rate and{' '}
          <GlossaryTerm term="EPA" className="text-slate-300" /> per carry, each beside the league figure for the same lane (every
          rusher&apos;s carries there this season) and the difference from it. A rusher whose carries in a lane went exactly like
          the league&apos;s shows zero. These describe what happened on his carries, not why: blocking, scheme, the defense and
          game situation are not adjusted for.
        </p>
        <p>
          <strong>Reliability.</strong> The same split-half method as above, across rushers: each rusher&apos;s games in week
          order, odd games against even games, the first <em>n</em> carries of each half (in the lane, or in all seven lanes),
          correlated across at least 30 rushers, then projected to the full sample (Spearman-Brown). The minimum carries for each
          tier is where that curve first reaches the bar, not chosen by hand, and is published as a proposal for the owner to
          confirm. At or above the 0.7 minimum a figure is ranked with a percentile; from the 0.5 minimum it is an early read,
          grayed and unranked; below it the figure is withheld and the lane grayed and labeled with its carries. Carries and
          shares are counts and are always shown. Only the current season is used.
        </p>
        {rushing ? (
          <p data-testid="run-direction-reliability-summary">
            This season (through week {rushing.through_week}, {rushing.rushers.length} rushers):{' '}
            {rushWithMinimum.length
              ? `${rushWithMinimum.length} of ${rushing.minimums.length} figures reach a minimum.`
              : `none of the ${rushing.minimums.length} figures (seven lanes and all lanes, three figures each) reaches the 0.5 bar before fewer than 30 rushers have enough carries in both halves, so no minimum is proposed and every rusher's lane efficiency is withheld. Carries and league figures are shown.`}
          </p>
        ) : null}
        <p>
          <strong>Limits.</strong> Lanes are the run direction and gap recorded in play-by-play, not field coordinates.
        </p>
      </MethodologySection>

      <MethodologySection id="coverage-defenders" title="Coverage defenders (player panel)">
        <p>
          For corners and safeties, the player panel shows how often passes went his way while he was on the field and what
          happened on them, against the norm for his position (corners against every corner, safeties against every safety,
          pooled). Targets, completions and yards allowed come from Pro Football Reference&apos;s weekly advanced defense stats.
          Which defender a target counts against is that one charting service&apos;s judgment; no second source checks it.
        </p>
        <p>
          <strong>Deterrence</strong> is targets per 100 pass snaps. No source the site loads counts coverage snaps, so pass
          snaps are estimated: his defensive snaps in each game times the share of that game&apos;s opponent plays that were
          dropbacks. For a defender on the field for every snap this is exact; for a part-time defender it assumes his snaps
          split like the team&apos;s. <strong>Contest</strong> is completion rate and yards per target allowed. These describe
          passes against this defense while he was on the field; they do not show why (scheme, assignment, pass rush and the
          receivers he faced are not adjusted for).
        </p>
        <p>
          <strong>Reliability.</strong> The same split-half method, across corners and safeties, current season only: each
          player&apos;s games in week order, odd against even, using the shortest run of whole games that reaches each sample
          size (the figures exist only per game), correlated across players (at least 30 per point) on the difference from the
          position norm, then projected to the full sample (Spearman-Brown). Minimums are where the curve first reaches 0.5 (early
          read) and 0.7 (ranked), in estimated pass snaps or targets. They are proposed, awaiting the owner&apos;s confirmation.
        </p>
        {coverage ? (
          <p data-testid="coverage-reliability-summary">
            This season (through week {coverage.through_week}, {coverage.players.length} corners and safeties):{' '}
            {coverage.minimums
              .map((m) => {
                const peak = Math.max(...m.curve.map((p) => p.r_sb ?? -Infinity));
                const curve = Number.isFinite(peak) ? `highest split-half agreement ${peak.toFixed(2)}` : 'no curve point';
                const tier =
                  m.min_ranked !== null
                    ? `ranked from ${m.min_ranked} ${m.unit}`
                    : m.min_early_read !== null
                      ? `early read from ${m.min_early_read} ${m.unit}`
                      : 'withheld for every player';
                return `${COVERAGE_LABEL[m.stat].toLowerCase()}: ${curve}, ${tier}`;
              })
              .join('; ')}
            .
          </p>
        ) : null}
      </MethodologySection>

      <MethodologySection id="clutch" title="Clutch">
        <p>
          Empirical play-by-play execution in high-leverage late-game scenarios: one-score margins (≤ 8 points) in
          4Q/OT or 10–90% win probability in the final 5 minutes.
        </p>
      </MethodologySection>

      <MethodologySection id="player-dna" title="Player DNA">
        <p>
          Empirical skill vectors quantifying deep accuracy, pressure resilience, quick game execution, and YAC over
          expected. Each player is matched by cosine similarity to the other {dna.season} players at the same position
          (regular season, Weeks 1&ndash;{dna.throughWeek}).
        </p>
      </MethodologySection>

      <MethodologySection id="standard-scores" title="Percentiles and z-scores (Players page)">
        <StandardScoresMethodology
          leaders={leaders ? { cards: leaders.cards, block: leaders.standard_scores ?? null } : null}
          others={scoreOthers}
          mapping={leaders?.methods.position_groups?.mapping ?? null}
        />
      </MethodologySection>

      <MethodologySection id="cap-sheet" title="Cap sheet">
        <p>
          Comprehensive salary cap analytics across all 32 NFL franchises: active cash{' '}
          <GlossaryTerm term="APY" className="text-slate-300" />, positional spending distributions, dead money burdens,
          and league-wide top contract guarantees.
        </p>
      </MethodologySection>

      <MethodologySection id="gallery" title="Gallery">
        <p>
          High-resolution animated races, weekly Elo trajectory plots, division standing progressions, and
          opponent-adjusted heatmaps generated directly by the R analytical pipeline.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
