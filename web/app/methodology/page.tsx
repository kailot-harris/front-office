import React from 'react';
import fs from 'fs';
import path from 'path';
import { MethodologyPage, MethodologySection, MethodologyLink } from '@/components/MethodologyNotes';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { HalftimeComebacksSection } from '@/components/HalftimeComebacksSection';
import type { HalftimeComebacksPayload } from '@/lib/halftimeComebacksTypes';

export const metadata = {
  title: 'Methodology | NBA Quantitative Analytics',
  description:
    'How the NBA projections are built: the 1,000-season simulation, the four-model blend, and notes for every feature page.',
};

function readCapSeason(): { season: string; salaryCap: number } | null {
  try {
    const raw = fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'cba_cap_sheet.json'), 'utf-8');
    const data = JSON.parse(raw) as { season?: string; salaryCap?: number };
    return data.season && typeof data.salaryCap === 'number'
      ? { season: data.season, salaryCap: data.salaryCap }
      : null;
  } catch {
    return null;
  }
}

function readHalftimeComebacks(): HalftimeComebacksPayload | null {
  try {
    const raw = fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'halftime_comebacks.json'), 'utf-8');
    return JSON.parse(raw) as HalftimeComebacksPayload;
  } catch {
    return null;
  }
}

const SUB_PAGES: { href: string; label: string }[] = [
  { href: '/matchups/methodology/', label: 'Matchups' },
  { href: '/diagnostics/methodology/', label: 'Diagnostics' },
  { href: '/variants/methodology/', label: 'Variants' },
  { href: '/clutch/methodology/', label: 'Clutch' },
  { href: '/defense/methodology/', label: 'Defense' },
  { href: '/momentum/methodology/', label: 'Momentum' },
  { href: '/rotations/methodology/', label: 'Rotations' },
  { href: '/coaches/methodology/', label: 'Coaches' },
];

export default function MethodologyHubPage() {
  const cap = readCapSeason();
  const halftime = readHalftimeComebacks();
  const capText = cap ? `${cap.season} NBA salary cap ($${cap.salaryCap}M)` : 'NBA salary cap';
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
          Probabilistic 1,000-season Monte Carlo simulation results across all 30 teams and multi-model blend. Inputs
          include 2025-2026 observed RAPM and shot quality.
        </p>
        <p>
          Each team&rsquo;s projected wins, playoff probabilities, and title probabilities come from a{' '}
          <GlossaryTerm term="Monte Carlo" /> simulation that replays the rest of the season 1,000 times across four
          independent model variants (see the Variants page for a breakout) and averages the results. The{' '}
          <GlossaryTerm term="Elo" /> bump chart and other visuals track how that strength estimate has moved day to
          day; switch to the Full Standings Table tab for the full sortable standings.
        </p>
      </MethodologySection>

      <MethodologySection id="win-distribution" title="Win distribution and Elo charts">
        <p>
          1,000-season Monte Carlo win distributions: Whiskers (p10–p90), Box (IQR p25–p75), Marker (p50 / Mean).
        </p>
        <p>
          Elo bump chart: tracks daily Elo rating oscillations and divisional rank transitions across all 30 NBA
          franchises, with reduced-motion static final standing support.
        </p>
      </MethodologySection>

      <MethodologySection id="shots" title="Shots">
        <p>
          Dynamic half-court spatial analytics: <GlossaryTerm term="Empirical Bayes" /> shrinkage, Binomial{' '}
          <GlossaryTerm term="z-score" />s, and thermal hot/cold classification. Showing the completed 2025-2026 season
          while the 2026-2027 sample accumulates.
        </p>
      </MethodologySection>

      <MethodologySection id="player-dna" title="Play Style & Similar Players">
        <p>
          Multivariate stylistic fingerprinting quantifying finishing, perimeter gravity, playmaking leverage,
          switchability, and rim deterrence with cosine-similarity matching against every other player in the current
          season.
        </p>
      </MethodologySection>

      <MethodologySection id="cap-sheet" title="Cap sheet">
        <p>
          Regulatory modeling of the {capText}, luxury tax brackets, repeater surcharges, and second apron trade
          handcuffs.
        </p>
      </MethodologySection>

      <MethodologySection id="offseason" title="Offseason">
        <p>
          Quantitative transaction space analyzing roster turnover, returning minute continuity, bottom-up net rating
          swings, and 82-game win trajectories across all 30 NBA franchises.
        </p>
      </MethodologySection>

      {halftime && (
        <MethodologySection id="halftime-comebacks" title="Halftime comebacks: a study">
          <HalftimeComebacksSection data={halftime} />
        </MethodologySection>
      )}

      <MethodologySection id="series" title="Series simulator">
        <p>
          10,000-sim Monte Carlo engine with 8-man playoff rotation contractions, tactical mismatch exploitation, and
          2-2-1-1-1 home court advantage.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
