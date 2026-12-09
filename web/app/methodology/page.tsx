import React from 'react';
import { getDefenceDeterrence, getPlayerDnaProfiles } from '@/lib/data';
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
  const tierOf = (id: string) => deterrence?.reliability.qualifies.find((q) => q.measure_id === id);
  const rankedMeasures = deterrence ? deterrence.reliability.measures.filter((m) => (tierOf(m.measure_id)?.ranked ?? 0) > 0) : [];
  const readable = deterrence
    ? deterrence.reliability.measures.filter((m) => (tierOf(m.measure_id)?.early_read ?? 0) > 0 && !rankedMeasures.includes(m))
    : [];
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

      <MethodologySection id="defence-deterrence" title="Against each defence (deterrence and contest)">
        <p>
          For every defence, the passing charts page and the team pages show where opponents threw and ran against this
          defence, and how those plays went. Passes fall in a grid of three directions (left, middle, right) by two depths
          (short, deep), from the play-by-play fields <code>pass_location</code> and <code>pass_length</code>; mean{' '}
          <code>air_yards</code> per cell is kept as context. Designed runs fall in seven lanes from left end to right end, from{' '}
          <code>run_location</code> with <code>run_gap</code> (the middle is one lane). Sacks, scrambles, two-point tries and
          throws with no charted direction or depth have no cell.
        </p>
        <p>
          <strong>Where they went</strong> is the share of this defence&apos;s opponent plays that went to a cell, minus the
          share those same offences sent there against every other defence. Each opponent counts in proportion to its plays
          against this defence, so a defence that met pass-heavy or run-heavy offences is compared with those offences, not
          with the league. <strong>Success rate</strong> and <GlossaryTerm term="EPA" className="text-slate-300" /> per play are
          compared the same way within each cell. A defence whose opponents did exactly what they did against everyone else
          shows zero. These are descriptions of what happened against this defence, not of why.
        </p>
        <p>
          Each figure has a 95% interval from resampling the defence&apos;s games (1,000 resamples). Only the current season is
          used, for every figure and for the reliability check; no earlier season enters any number.
        </p>
        <p>
          <strong>Reliability.</strong> The split-half method of the league-leader reliability study is applied to each of the 39
          figures (6 cells and 7 lanes, three figures each): each defence&apos;s games in week order, odd games against even
          games, correlated across the 32 defences, then projected to the full sample (Spearman-Brown). The minimum sample for
          each tier is where that curve first reaches the bar, in plays, not chosen by hand. A figure is ranked, with a
          percentile, at agreement 0.7 or higher with enough plays; from 0.5 to 0.7 it is shown greyed as an early read,
          unranked, with its play count; below 0.5 it is hidden. The z-score appears only in the tooltip and the detail panel.
        </p>
        {deterrence ? (
          <p data-testid="deterrence-reliability-summary">
            This season (through week {deterrence.through_week}):{' '}
            {rankedMeasures.length
              ? `${rankedMeasures.length} of ${deterrence.reliability.measures.length} figures are ranked (${describe(rankedMeasures)}). `
              : 'no figure qualifies to be ranked. '}
            {readable.length
              ? `${readable.length} of ${deterrence.reliability.measures.length} are shown as early reads: ${describe(readable)}. The rest are hidden.`
              : 'No other figure qualifies as an early read; the rest are hidden.'}
          </p>
        ) : null}
        <p>
          <strong>Limits.</strong> Cells and lanes are charted directions and depths, not field coordinates. The data hold no
          information on where defenders lined up, so no figure is tied to any defender or alignment. Game situation is not
          adjusted for beyond comparing the same offences.
        </p>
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
