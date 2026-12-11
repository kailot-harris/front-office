import React from 'react';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { AdjustedDefenceStudySection } from '@/components/AdjustedDefenceStudySection';
import { PageStandardScoresSection, readStandardScoresBlock } from '@/components/PageStandardScoresSection';
import { DEFENSE_SCORE_STATS } from '@/lib/standardScoreDisplay';

export const metadata = {
  title: 'Defense Methodology | NBA Quantitative Analytics',
  description:
    'How the NBA defense page measures switching range, screen navigation and rim protection.',
};

export default async function DefenseMethodologyPage() {
  const standardScores = await readStandardScoresBlock('defensive_metrics.json');
  return (
    <MethodologyPage title="Defense: methodology" backHref="/defense/" backLabel="Back to Defense">
      <MethodologySection id="overview" title="What the page measures">
        <p>
          Quantifying defensive assignment difficulty, 1-through-5 switch entropy, point-of-attack screen
          navigation, and expected field goal suppression at the rim.
        </p>
      </MethodologySection>
      <MethodologySection id="metric-cards" title="Metric cards">
        <p>
          <span className="text-slate-200 font-semibold">Rim Deterrence Index:</span> Measures how drastically
          opponents abandon paint attacks when this defender is active on court vs on bench.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">Screen Navigation:</span> Rates avoidance of
          screen-contact stalls, direct drive recovery, and blow-by prevention on initial ball containment.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">
            Shannon Entropy (H<sub>v</sub>):
          </span>{' '}
          A score of 100 indicates perfect 20% parity defending all 5 positions without team defensive
          rotation compromises.
        </p>
      </MethodologySection>
      <MethodologySection id="scatter" title="Versatility scatter axes">
        <p>
          X: Shannon Entropy H<sub>vers</sub> (Switch Range) ⟵ Single Positional Anchor. Y: Rim DFG% Delta
          (Top = Elite Rim Fortress &amp; Suppression).
        </p>
      </MethodologySection>
      <MethodologySection id="team-shot-defence" title="Team shot defense (against this defense)">
        <p>
          For each team&rsquo;s defense, every opponent field-goal attempt of the current regular season is placed in one
          of five zones (rim, paint outside the rim area, mid-range, corner 3, above-the-break 3), using the same zone
          rules as the defensive reliability study. The play-by-play carries both teams of each game, so each shot is
          matched to the defense it was taken against in the data pipeline.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">Shot share shift:</span> the share of opponents&rsquo; shots in
          the zone against this defense minus the league&rsquo;s share, in percentage points.{' '}
          <span className="text-slate-200 font-semibold">Contest difference:</span> opponents&rsquo; accuracy in the zone
          against this defense minus the league&rsquo;s. Each team rate is pulled toward the league rate with the shot
          charts&rsquo; empirical-Bayes rule (15 pseudo-shots), and the 95% interval is the matching beta
          distribution&rsquo;s central range. The league rate is treated as known.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">Tiers:</span> the defensive reliability study (front-office#335)
          measured, over nine seasons, how many opponent shots a defense must face before its numbers agree between
          odd and even games. A number is ranked, with a percentile among ranked defenses (z-score in the detail), from
          the shot count where that agreement reaches 0.7; from 0.5 it is shown grayed as an early read with its count;
          below that, or where the study found no such count in one season (accuracy outside the rim), it is not
          published. The study measured on NBA Stats shots; this chart uses ESPN play-by-play shots with the same zone
          rules. The minimums are the study&rsquo;s recommendations, pending owner confirmation.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">What it does not do:</span> it does not account for the
          opponents&rsquo; own tendencies (a defense that met many rim-attacking teams shows more rim shots against
          it), and it does not say why a pattern appears. Only current-season games are used. Player-level versions
          wait until a player measure passes the reliability rule.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">Test of two ideas:</span> the scatter plots each defense&rsquo;s
          rim share shift against its 3-point share shift. If rim protection pushes shots outward, the two should be
          negatively correlated; if perimeter defense pushes shooters into the mid-range, the 3-point and mid-range
          shifts should be. Because shares add up to 100%, some negative association is built in, so the result is a
          test, not proof. The combined 3-point share takes the lower tier of its two zones (proposed).
        </p>
      </MethodologySection>
      <MethodologySection id="adjusted-defence-study" title="Adjusted deterrence and contest: study result">
        <AdjustedDefenceStudySection />
      </MethodologySection>
      <PageStandardScoresSection stats={DEFENSE_SCORE_STATS} block={standardScores} pageName="Defense" />
    </MethodologyPage>
  );
}
