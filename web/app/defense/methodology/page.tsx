import React from 'react';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { AdjustedDefenceStudySection } from '@/components/AdjustedDefenceStudySection';
import { PageStandardScoresSection, readStandardScoresBlock } from '@/components/PageStandardScoresSection';
import { ClutchReliabilitySection, readClutchReliability } from '@/components/ClutchReliabilitySection';
import { DEFENSE_SCORE_STATS } from '@/lib/standardScoreDisplay';

export const metadata = {
  title: 'Defense Methodology | NBA Quantitative Analytics',
  description:
    'How the NBA defense page measures switching range, screen navigation and rim protection.',
};

export default async function DefenseMethodologyPage() {
  const standardScores = await readStandardScoresBlock('defensive_metrics.json');
  const reliability = await readClutchReliability();
  return (
    <MethodologyPage title="Defense: methodology" backHref="/defense/" backLabel="Back to Defense">
      <MethodologySection id="overview" title="What the page measures">
        <p>
          How widely defensive assignments range across positions (1-through-5 switch entropy), point-of-attack screen navigation, where
          opponents shot while each player was on the floor (rim shot share shift), and D-RAPM.
        </p>
      </MethodologySection>
      <MethodologySection id="metric-cards" title="Metric cards">
        <p>
          <span className="text-slate-200 font-semibold">Rim shot share shift:</span> the share of opponent
          field-goal attempts taken at the rim (a 2-point shot within 4 ft of the hoop) while the player is on the
          floor, minus the same share while he is off the floor, counted only in the games he played, in percentage
          points. Negative means a smaller share of the opponents&rsquo; shots came at the rim while he was on the
          floor. It uses the same play-by-play shots and zones as the team shot chart below, and each shot is matched
          to the five defenders on the floor through the game&rsquo;s stints. It describes what happened against this
          defense with him on the floor, not why: his teammates and the opponents he faced shape it too.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">D-RAPM:</span> the defensive half of ridge RAPM, from
          the current season&rsquo;s fit (the same fit as the Leaders page).
        </p>
        <p>
          <span className="text-slate-200 font-semibold">Reliability rule:</span> both numbers follow the owner&rsquo;s
          rule, with the split-half figures of the existing studies (the defensive reliability study for the rim shift,
          in opponent shots faced on the floor; the leader study for D-RAPM, in possessions). At 0.7 or more a value
          is shown and ranked; from 0.5 to 0.7 it is shown grayed as an early read with its sample; below 0.5 it is
          not shown and the page reads &ldquo;Not enough data yet this season&rdquo;. In one season the player rim
          shift reaches at most 0.44 and D-RAPM at most 0.42, so this season both are hidden for every player.
          Nothing else is shown in their place.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">Defensive role:</span> the &ldquo;Primary Rim Anchor&rdquo;
          role still uses the earlier box-score rim formula (blocks, defensive rebounds and frontcourt matchup share),
          which is no longer shown as a number, until its replacement is decided (front-office#336).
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
          X: Shannon Entropy H<sub>vers</sub> (switch range). Y: rim shot share shift in percentage points, with a
          smaller opponent rim share while on the floor at the top. Only players whose rim shift passes the reliability
          rule are plotted (early reads in gray); while none does, the chart reads &ldquo;Not enough data yet this
          season&rdquo;.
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
          <span className="text-slate-200 font-semibold">Under review:</span> rim and paint shot shares, and opponents&rsquo;
          accuracy at the rim, are not shown for now. In an early check, the home team&rsquo;s own shots moved between rim and paint in the same way as its
          opponents&rsquo;, which suggests that home arenas record shot distance differently. The odd and even games
          behind the tiers cannot show this, because both halves include the same home arena. Accuracy at the rim depends on
          which shots are recorded as rim shots, and in past seasons it agreed less between a defense&rsquo;s home and
          road games than between its odd and even games.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">What it does not do:</span> it does not account for the
          opponents&rsquo; own tendencies (a defense that met many rim-attacking teams shows more rim shots against
          it), and it does not say why a pattern appears. Only current-season games are used. Player-level versions
          wait until a player measure passes the reliability rule.
        </p>
        <p>
          <span className="text-slate-200 font-semibold">Test of two ideas:</span> the scatter (not shown while rim share is under
          review) plots each defense&rsquo;s rim share shift against its 3-point share shift. If rim protection pushes shots outward, the two should be
          negatively correlated; if perimeter defense pushes shooters into the mid-range, the 3-point and mid-range
          shifts should be. Because shares add up to 100%, some negative association is built in, so the result is a
          test, not proof. The combined 3-point share takes the lower tier of its two zones (proposed).
        </p>
      </MethodologySection>
      <MethodologySection id="adjusted-defence-study" title="Adjusted deterrence and contest: study result">
        <AdjustedDefenceStudySection />
      </MethodologySection>
      <ClutchReliabilitySection
        study={reliability}
        group="Defense"
        block={standardScores}
        note={
          <p>
            The sample is the blocks, steals and fouls a player was credited with against an identified opponent. The position-based
            starting estimate, and the D-RAPM part of screen navigation, were left out of both halves, because a figure
            common to both halves would raise their agreement without measuring the player.
          </p>
        }
      />
      <PageStandardScoresSection stats={DEFENSE_SCORE_STATS} block={standardScores} study={reliability} pageName="Defense" />
    </MethodologyPage>
  );
}
