/**
 * /clutch/methodology: how the clutch metrics, three-lens c-dWPA, and
 * confidence intervals work, in plain language.
 */
import React from 'react';
import Link from 'next/link';
import { DataFreshness } from '@/components/DataFreshness';
import { DATA_SOURCES } from '@/lib/dataSources';
import { CLUTCH_METHODOLOGY } from '@/lib/clutchMethodology';
import type { SeasonWindow } from '@/lib/seasonWindow';

export interface ClutchMethodologyProps {
  seasonWindow?: SeasonWindow | null;
  minDefGames?: number | null;
  medianTeamGames?: number | null;
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section className="rounded-2xl border border-zinc-800 bg-zinc-900/60 p-5 space-y-2.5">
      <h2 className="text-lg font-semibold text-zinc-100">{title}</h2>
      <div className="space-y-2.5 text-sm leading-relaxed text-zinc-300">{children}</div>
    </section>
  );
}

export function ClutchMethodology({
  seasonWindow,
  minDefGames,
  medianTeamGames,
}: ClutchMethodologyProps) {
  const m = CLUTCH_METHODOLOGY;
  const activeDefFloor = minDefGames ?? m.floors.defMinGamesFloor;

  return (
    <article className="mx-auto max-w-4xl space-y-6 py-2">
      <header className="space-y-2">
        <p className="text-sm">
          <Link href="/clutch" className="font-medium text-indigo-400 hover:underline">
            &larr; Back to clutch index
          </Link>
        </p>
        <h1 className="text-2xl font-bold text-zinc-100">How the clutch metrics work</h1>
        <DataFreshness generatedAt={seasonWindow?.generatedAt} source={DATA_SOURCES.clutch} />
        <p className="text-sm text-zinc-300">
          Plain-language guide to the clutch window, offensive creation metrics, the three
          defensive win-probability lenses, and how uncertainty intervals are estimated.
        </p>
        {seasonWindow && (
          <p className="text-xs text-zinc-400">
            Season {seasonWindow.season} &middot; games through {seasonWindow.throughDate}
            {medianTeamGames ? ` · median team games: ${medianTeamGames} (defensive floor: ${activeDefFloor} clutch games)` : ''}
          </p>
        )}
      </header>

      <Section title="1. The clutch window and sample floors">
        <p>
          A play counts as clutch only when it occurs in the <strong>{m.window.minPeriod}th quarter or overtime</strong>,
          with <strong>{m.window.maxSecondsRemaining} seconds (5:00) or less</strong> on the clock, and a{' '}
          <strong>pre-play score margin of {m.window.maxPrePlayMargin} points or fewer</strong>.
          Using the score entering each play prevents survivorship bias (made shots that push a
          5-point lead to 8 stay counted, while shots taken from a 6-point lead are excluded).
        </p>
        <p>
          Offensive and defensive metrics use separate qualification floors so high-impact defenders
          with lower late-game shot volume are not hidden:
        </p>
        <ul className="list-disc pl-5 space-y-1">
          <li>
            <strong>Offensive floor ({m.floors.minClutchFga} clutch FGA):</strong> required for
            Clutch TS%, TS Delta, USCI, Unassisted FGM%, Turnover Fragility, USCI rank, and archetype.
          </li>
          <li>
            <strong>Defensive floor (max({m.floors.defMinGamesFloor}, round({m.floors.defSeasonShare * 100}% &times; median team games))):</strong>{' '}
            currently <strong>{activeDefFloor} clutch games</strong>. Keeps early-season 3-game noise out
            while scaling automatically as the 82-game season progresses (reaching 12 clutch games at 82 team games).
          </li>
        </ul>
      </Section>

      <Section title="2. Offensive creation, efficiency &amp; ball security">
        <ul className="list-disc pl-5 space-y-1.5">
          <li>
            <strong>Unassisted FGM%:</strong> percentage of clutch field-goal makes where no assisting
            player (`athlete_id_2`) is logged in ESPN/hoopR play-by-play.
          </li>
          <li>
            <strong>USCI (Unassisted Shot Creation Index):</strong>{' '}
            <code>(Unassisted FGM% / 100) &times; Clutch PPP &times; 100</code>, clamped to{' '}
            <code>{m.usci.min}–{m.usci.max}</code> (not a 0–100 percentage).
          </li>
          <li>
            <strong>Clutch TS% &amp; TS Delta:</strong> clutch True Shooting % minus the player&apos;s
            full-season regular-season TS% from box scores.
          </li>
          <li>
            <strong>Turnover Fragility:</strong> clutch turnover rate per possession used minus
            full-season turnover rate (percentage points; negative means better ball security in the clutch).
          </li>
        </ul>
      </Section>

      <Section title="3. Three-lens Clutch Defensive WPA (c-dWPA)">
        <p>
          Play-by-play win probability is evaluated before and after every play using the site-wide
          Stern-style normal-CDF model with conditional margin standard deviation{' '}
          <code>&sigma; = {m.wpModel.sigma}</code> points, home-court advantage{' '}
          <code>HCA = {m.wpModel.hcaPts.toFixed(2)}</code> points scaled by remaining game time{' '}
          <code>(t_rem / 2880)</code>, and a <code>&plusmn;{m.wpModel.possPts}</code> pt (
          <strong>{m.wpModel.possessionSwingPts}-pt possession swing</strong>):
        </p>
        <p className="font-mono text-xs bg-zinc-950/80 border border-zinc-800 rounded-lg p-3 text-zinc-200">
          WP_home = Phi((margin + poss_adj + {m.wpModel.hcaPts.toFixed(2)} * (t_rem / 2880)) / ({m.wpModel.sigma} * sqrt(t_rem / 2880)))
        </p>
        <p>
          Every play produces a defending-team win probability shift <code>&Delta;WP</code> (in percentage points).
          Because ESPN/hoopR play-by-play does not track unblocked shot contests or deflections, we publish
          all three complementary attribution lenses side by side:
        </p>
        <ul className="list-disc pl-5 space-y-1.5">
          <li>
            <strong>Hybrid ({m.wpModel.hybridEventWeight * 100}% Event / {(1 - m.wpModel.hybridEventWeight) * 100}% On-Court):</strong>{' '}
            on plays with a credited defender (steal, block, defensive rebound, or defensive foul),{' '}
            {m.wpModel.hybridEventWeight * 100}% of <code>&Delta;WP</code> goes to the credited player and{' '}
            {(1 - m.wpModel.hybridEventWeight) * 100}% is split evenly across the 5 on-court defenders.
            On uncredited stops and made shots, 100% of <code>&Delta;WP</code> is split evenly across the 5 defenders.
          </li>
          <li>
            <strong>Event-Credited:</strong> sums <code>&Delta;WP</code> on steals, blocks (credited with{' '}
            {m.wpModel.blockStopShare * 100}% of the resulting defensive rebound&apos;s stop value), defensive rebounds,
            and defensive fouls (carrying the <code>&Delta;WP</code> of their ensuing free throws).
          </li>
          <li>
            <strong>On-Court (5-Man):</strong> splits 100% of team defensive <code>&Delta;WP</code> evenly (1/5 each)
            across the 5 defending players reconstructed from <code>stint_lineups.rds</code>. Captures rim deterrence
            and perimeter containment, but teammates share credit when sharing clutch minutes.
          </li>
        </ul>
      </Section>

      <Section title="4. Confidence intervals &amp; Empirical Bayes shrinkage">
        <p>
          Plays within the same game are correlated, so <strong>clutch games</strong> (not individual plays) are
          treated as the independent sampling unit. For a player with <code>G</code> clutch games and per-game
          defensive <code>&Delta;WP</code> values <code>x_1, ..., x_G</code>:
        </p>
        <ul className="list-disc pl-5 space-y-1.5">
          <li>
            <strong>Empirical Bayes point estimate:</strong> shrunk toward <code>0</code> with a{' '}
            <code>k = {m.floors.ebPriorGames}</code>-game prior:{' '}
            <code>est = sum(x_g) / (G + {m.floors.ebPriorGames})</code>.
          </li>
          <li>
            <strong>Clustered posterior standard error:</strong>{' '}
            <code>SE_post = sqrt(G / (G + {m.floors.ebPriorGames})) * (sd(x_g) / sqrt(G))</code>.
          </li>
          <li>
            <strong>Confidence interval:</strong> defaults to <strong>{m.wpModel.defaultConfidenceLevel}%</strong>{' '}
            (<code>est &plusmn; 1.96 &times; SE_post</code>) and can be toggled between 90%, 95%, and 99% in the UI.
          </li>
        </ul>
      </Section>

      <Section title="5. Archetype rules &amp; data sources">
        <p>
          Qualified offensive players receive the first matching archetype in priority order:
          USCI &ge; {m.archetypes.closerUsciMin} (<em>Elite Late-Game Closer &amp; Iso Engine</em>),
          TS Delta &ge; +{m.archetypes.riserTsDeltaMin}% (<em>High-Pressure True Shooting Riser</em>),
          Hybrid c-dWPA &ge; +{m.archetypes.defAnchorDwpaMin}% (<em>Late-Game Defensive Anchor &amp; Lock</em>),
          Unassisted FGM% &le; {m.archetypes.spotUpUnassistedMax}% &amp; Clutch TS% &ge; {m.archetypes.spotUpTsMin}% (<em>Dead-Eye Spot-Up Release Valve</em>),
          else <em>Situational Rotation Finisher</em>.
        </p>
        <p>
          All figures are derived from current-season play-by-play (<code>nba_pbp_&lt;season&gt;.rds</code>),
          regular-season player box scores (<code>nba_player_box_&lt;season&gt;.rds</code>), and
          rotation stint lineups (<code>stint_lineups.rds</code>).
        </p>
      </Section>
    </article>
  );
}
