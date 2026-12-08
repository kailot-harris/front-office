import React from 'react';
import { getPlayerDnaProfiles } from '@/lib/data';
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
