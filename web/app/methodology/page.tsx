import React from 'react';
import { Metadata } from 'next';
import { GlossaryTerm } from '@/components/Glossary';
import { MethodologyPage, MethodologySection, MethodologyLink } from '@/components/MethodologyNotes';
import { StandardScoresMethodology } from '@/components/StandardScoresMethodology';

export const metadata: Metadata = {
  title: 'Methodology',
  description:
    'How the MLB projections are built: the 1,000-season simulation, the four-model blend, and notes for every feature page.',
};

const SUB_PAGES: { href: string; label: string }[] = [
  { href: '/matchups/methodology/', label: 'Matchups' },
  { href: '/variants/methodology/', label: 'Variants' },
  { href: '/offseason/methodology/', label: 'Off-Season Pulse' },
];

export default function MethodologyHubPage() {
  return (
    <MethodologyPage
      title="Methodology"
      intro="How the numbers on this site are made. Each section holds the detail that used to sit on the page it describes."
      backHref="/"
      backLabel="Back to home"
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
          Probabilistic Monte Carlo simulation results across all 30 MLB franchises combining 4-Factor Pitcher{' '}
          <GlossaryTerm term="Elo" />, <GlossaryTerm term="Empirical Bayes" />, <GlossaryTerm term="Pythagenpat" />, and{' '}
          <GlossaryTerm term="Marcel Projection">Marcel</GlossaryTerm>/Bullpen models.
        </p>
        <p>
          Every team&apos;s win total and playoff chances come from simulating the season 1,000 times (2,430,000
          simulated games), not a single forecast. Each simulation blends four independent models —{' '}
          <GlossaryTerm term="Elo" />, <GlossaryTerm term="Empirical Bayes" />, <GlossaryTerm term="Pythagenpat" />,
          and <GlossaryTerm term="Marcel Projection">Marcel</GlossaryTerm>/Bullpen — so the percentages reflect how
          often a team won across all those simulated seasons.
        </p>
      </MethodologySection>

      <MethodologySection id="season-status" title="Season status">
        <p>
          The fall classic concludes in Milwaukee. On 16 December 2026 the season was replayed with an updated Elo
          model, so past games&apos; percentages and the postseason and title figures changed.{' '}
          <MethodologyLink href="/matchups/methodology/#replay">What changed</MethodologyLink>
        </p>
      </MethodologySection>

      <MethodologySection id="win-distribution" title="Win distribution chart">
        <p>
          1,000-season 162-game Monte Carlo win distributions: Whiskers (p10–p90), Box (IQR p25–p75), Marker (p50 /
          Median).
        </p>
      </MethodologySection>

      <MethodologySection id="standings" title="Standings">
        <p>
          Regular-season records, run differentials, and 162-game win pace benchmarked against preseason{' '}
          <GlossaryTerm term="Elo" />, <GlossaryTerm term="Empirical Bayes" />, <GlossaryTerm term="Pythagenpat" />,
          and <GlossaryTerm term="Marcel Projection">Marcel</GlossaryTerm> ensemble projections.
        </p>
      </MethodologySection>

      <MethodologySection id="teams" title="Teams">
        <p>
          Expected 162-game win distributions, 4-Factor Pitcher <GlossaryTerm term="Elo" /> ratings,{' '}
          <GlossaryTerm term="Pythagenpat" /> luck differentials, and World Series equity.
        </p>
      </MethodologySection>

      <MethodologySection id="players" title="Players">
        <p>
          Toggle between 630 Batters and 649 Pitchers (SP/RP) with Hierarchical{' '}
          <GlossaryTerm term="Empirical Bayes" /> Pooled Rates, Tom Tango&apos;s{' '}
          <GlossaryTerm term="Marcel Projection">Marcel</GlossaryTerm> Counting Projections, Statistical Outlier
          Flags, and Interactive Spatial Spray &amp; Strike Zone Maps for every player.
        </p>
      </MethodologySection>

      <MethodologySection id="percentiles" title="Percentiles, z-scores and outliers">
        <StandardScoresMethodology />
      </MethodologySection>

      <MethodologySection id="postseason" title="Postseason">
        <p>
          12-team MLB Postseason Monte Carlo advancement probabilities (WC/DS/LCS/WS). Bullpen workload
          is on the Rotation &amp; Bullpen page.
        </p>
      </MethodologySection>

      <MethodologySection id="spatial" title="Spatial">
        <p>
          Trajectory modeling across batted ball spray coordinates, 3D strike zone heatmaps, aerodynamic pitch
          movement (<GlossaryTerm term="IVB" /> vs. <GlossaryTerm term="HB" />), and defensive shift alignment
          penalties.
        </p>
      </MethodologySection>

      <MethodologySection id="clutch" title="Clutch">
        <p>
          Filtering blowout garbage time to evaluate batter pressure <GlossaryTerm term="wOBA" /> resilience, 2-out
          RISP conversion, Win Probability Added (<GlossaryTerm term="WPA" />), and reliever inherited runner
          stranding (IRS%).
        </p>
      </MethodologySection>

      <MethodologySection id="cap-sheet" title="Cap sheet">
        <p>
          Explore 2026–2028 multi-year payroll obligations across all 30 MLB clubs. Assess luxury tax liabilities,
          repeater surcharges, draft pick drop penalties, and contract surplus ROI under the 2022–2026 CBA thresholds
          ($244M base).
        </p>
      </MethodologySection>

      <MethodologySection id="gallery" title="Gallery">
        <p>
          High-performance animated GIF visualizers powered by <code className="text-sky-300">mlbplotR</code>,
          official team crests, and quantitative sabermetric tracking engines.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
