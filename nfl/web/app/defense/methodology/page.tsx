import React from 'react';
import { MethodologyLink, MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { GlossaryTerm } from '@/components/Glossary';

export const metadata = {
  title: 'Defense Methodology | NFL',
  description:
    'Where the NFL Defense page figures come from: defensive leader boards, coverage figures for corners and safeties, team defensive EPA and the against-each-defense view.',
};

export default function DefenseMethodologyPage() {
  return (
    <MethodologyPage title="Defense: methodology" backHref="/defense/" backLabel="Back to Defense">
      <MethodologySection id="overview" title="What the page measures">
        <p>
          The Defense page gathers the site&apos;s defensive figures in one place. Nothing on it is computed for the page:
          each section reads a file the daily pipeline already publishes, and a section whose file is missing says so
          instead of showing a number. Only the current regular season is used.
        </p>
      </MethodologySection>

      <MethodologySection id="leaders" title="Defensive leaders">
        <p>
          The four defense cards of the League Leaders boards on the Players page: sacks, tackles for loss and
          interceptions from nflverse player stats, and pressures from Pro Football Reference&apos;s weekly advanced
          defense stats, republished by nflverse. They are season totals. Each card shows its own through date, its source and the minimum a
          player needs to qualify.
        </p>
      </MethodologySection>

      <MethodologySection id="coverage" title="Coverage: corners and safeties">
        <p>
          Every corner and safety with a defensive snap this season is listed with his games, estimated pass snaps and
          targets. Picking one shows three figures: targets per 100 estimated pass snaps (deterrence), and completion
          rate and yards per target allowed (contest), each against the pooled norm for his position. Targets are Pro
          Football Reference&apos;s charting, one service&apos;s judgment of which defender a pass counts against.
        </p>
        <p>
          A figure is ranked only when his sample reaches the minimum where the split-half reliability check agrees at
          0.7; from 0.5 it is an early read, grayed and unranked; below that it is withheld and only the norm is shown.
          The minimums come from the data, not chosen by hand, and are still proposals awaiting the owner&apos;s
          confirmation. Full method: <MethodologyLink href="/methodology/#coverage-defenders" />
        </p>
      </MethodologySection>

      <MethodologySection id="team-defense" title="Team defense">
        <p>
          Each defense&apos;s <GlossaryTerm term="EPA" className="text-slate-300" /> per play and success rate allowed,
          early-down and third/fourth-down EPA allowed, explosive play rate allowed and red zone success allowed, over the
          same rolling window of recent games the Teams page uses (the window is stated above the table). Every column is
          an opponent figure, so lower is better and rank 1 is the lowest. They are not adjusted for the offenses faced.
        </p>
      </MethodologySection>

      <MethodologySection id="against-each-defense" title="Against each defense">
        <p>
          For a chosen defense, where opponents threw (three directions by two depths) and ran (seven lanes), and how
          those plays went, compared with what the same offenses did against every other defense. It is the same view as
          on the Spatial Charts page, with the same reliability tiers. Full method:{' '}
          <MethodologyLink href="/methodology/#defence-deterrence" />
        </p>
      </MethodologySection>

      <MethodologySection id="not-yet" title="Not on this page yet">
        <p>
          The NBA and WNBA Defense pages also show defender versatility (how many positions a defender guards)
          and rim protection. Football has no direct counterpart in the data the site loads: the play-by-play does not say
          where defenders lined up or whom they covered, and nflverse participation data for the current season is
          released only after the postseason. Run defense by player and pass rush rates per snap are also not shown, since
          no published file carries them yet.
        </p>
      </MethodologySection>
    </MethodologyPage>
  );
}
