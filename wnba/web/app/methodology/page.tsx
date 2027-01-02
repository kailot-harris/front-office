import React from 'react';
import { Metadata } from 'next';
import { GlossaryTerm } from '@/components/GlossaryTerm';
import { MethodologyPage, MethodologySection, MethodologyLink } from '@/components/MethodologyNotes';
import { LiveWpMethodology } from '@/components/LiveWpMethodology';
import { loadLiveWpValidation } from '@/lib/liveWpValidation';
import fs from 'fs';
import path from 'path';
import { StandardScoresMethodology, type StandardScoresMethodologyData } from '@/components/StandardScoresMethodology';
import type { StandardScoresBlock } from '@/components/fo-shared/standardScores';
import type { StandardScoreOwnerDecision } from '@/lib/standardScoreDisplay';
import type { PlayerLeadersPayload } from '@/lib/playerLeadersTypes';

function readDataJson<T>(file: string): T | null {
  try {
    return JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', file), 'utf-8')) as T;
  } catch (error) {
    console.error(`Error reading ${file}:`, error);
    return null;
  }
}

/**
 * The owner's decisions on the Clutch and Defense scores: the same file the R builder applies.
 * Read at build time and not optional: without it a decided stat would wrongly read "None reached".
 */
function getOwnerDecisions(): StandardScoreOwnerDecision[] {
  const file = path.join(process.cwd(), '..', 'docs', 'research', 'clutch_defense_reliability_owner_decisions.json');
  return (JSON.parse(fs.readFileSync(file, 'utf8')) as { decisions: StandardScoreOwnerDecision[] }).decisions;
}

/**
 * The published ZS-1 blocks of the Players hub (front-office#384): the leader cards'
 * (player_leaders.json) and the sidecars of the projections, Clutch and Defense files.
 * Read at build time; null when none is published (the section is then left out).
 */
function getStandardScores(): StandardScoresMethodologyData | null {
  const sidecar = (file: string) =>
    readDataJson<{ standard_scores?: StandardScoresBlock }>(file)?.standard_scores ?? null;
  const leaders = readDataJson<PlayerLeadersPayload>('player_leaders.json');
  const data: StandardScoresMethodologyData = {
    leaders: leaders ? { cards: leaders.cards ?? [], block: leaders.standard_scores ?? null } : null,
    projections: sidecar('projections_season_players.standard_scores.json'),
    clutch: sidecar('clutch_leverage_metrics.standard_scores.json'),
    defense: sidecar('defensive_metrics.standard_scores.json'),
    decisions: getOwnerDecisions(),
  };
  if (!data.leaders?.block && !data.projections && !data.clutch && !data.defense) return null;
  return data;
}

export const metadata: Metadata = {
  title: 'Methodology',
  description:
    'How the WNBA projections are built: the 1,000-season simulation, the four-model blend, and notes for every feature page.',
};

const SUB_PAGES: { href: string; label: string }[] = [
  { href: '/matchups/methodology/', label: 'Matchups' },
  { href: '/variants/methodology/', label: 'Variants' },
  { href: '/clutch/methodology/', label: 'Clutch' },
  { href: '/defense/methodology/', label: 'Defense' },
  { href: '/postseason/methodology/', label: 'Postseason' },
  { href: '/offseason/methodology/', label: 'Offseason Monitor' },
  { href: '/coaches/methodology/', label: 'Coaches' },
];

export default function MethodologyHubPage() {
  const liveWp = loadLiveWpValidation();
  const standardScores = getStandardScores();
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
          Probabilistic 1,000-season Monte Carlo simulation results across all 15 teams and multi-model blend.
        </p>
        <p>
          Each team shows its <GlossaryTerm termKey="ensembleWins" /> (mean projected wins across 4 model variants),{' '}
          <GlossaryTerm termKey="playoffProb" />, and <GlossaryTerm termKey="titleProb" /> — all derived from 1,000
          simulated seasons. Switch to the table view for every franchise, or sort any column by clicking its header.
        </p>
      </MethodologySection>

      <MethodologySection id="season-status" title="Season status">
        <p>
          The 2026 WNBA season has concluded. Postseason simulation brackets, leverage paths, and championship run
          metrics are frozen at their final values for the offseason.
        </p>
      </MethodologySection>

      <MethodologySection id="win-distribution" title="Win distribution chart">
        <p>
          1,000-season Monte Carlo win distributions: Whiskers (p10–p90), Box (IQR p25–p75), Marker (p50 / Mean).
        </p>
      </MethodologySection>

      <MethodologySection id="standings" title="Standings">
        <p>
          Regular-season records, point differentials, and 44-game win pace compared against preseason ensemble
          projections.
        </p>
      </MethodologySection>

      <MethodologySection id="players" title="Players">
        <p>
          Projected Games, MPG, Points, Rebounds, Assists, and Statistical Outlier Badges (|z| &gt; 2.0).
        </p>
      </MethodologySection>

      {standardScores && (
        <MethodologySection id="standard-scores" title="Percentiles, z-scores and outliers">
          <StandardScoresMethodology data={standardScores} />
        </MethodologySection>
      )}

      <MethodologySection id="shots" title="Shots">
        <p>
          Dynamic half-court spatial analytics: Empirical Bayes shrinkage, Binomial z-scores, and thermal hot/cold
          classification across 260,000+ tracked WNBA shot attempts.
        </p>
      </MethodologySection>

      <MethodologySection id="series" title="Series simulator">
        <p>
          10,000-sim Monte Carlo playoff series simulator with 8-man rotation shortening (200 team-minute WNBA
          regulation scale), pairwise tactical mismatch adjustments, and complete historical bracket game logs.
        </p>
      </MethodologySection>

      <MethodologySection id="player-dna" title="Play Style">
        <p>
          Multivariate stylistic fingerprinting across 12 empirical PBP, box-score, defensive tracking, and ridge{' '}
          <GlossaryTerm termKey="rapm" /> skill percentiles with current-roster cosine similarity matching.
        </p>
        <p>
          Horizontal: Shot Creation &amp; Playmaking Hub ⟵ Spot-Up / Finisher
          <br />
          Vertical: Paint Anchor &amp; Rebound Engine ⟵ Perimeter Guard
        </p>
      </MethodologySection>

      <MethodologySection id="win-probability" title="In-game win probability">
        <LiveWpMethodology v={liveWp} />
      </MethodologySection>

      <MethodologySection id="gallery" title="Gallery">
        <p>
          High-resolution animated races, Elo trajectory bump charts, RAPM leader reveals, and playoff bracket
          progressions generated directly by the R analytical pipeline.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
