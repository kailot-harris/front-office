import React from 'react';
import { getPlayoffPicture } from '@/lib/data';
import { MethodologyPage, MethodologySection } from '@/components/MethodologyNotes';
import { DATA_SOURCES, generatedAtOf } from '@/lib/dataStamp';

export const metadata = {
  title: 'Playoffs Methodology | NFL Front Office',
  description: 'The NFL tiebreaker procedure used to seed the projected playoff field, and the steps it does not model.',
};

const TIEBREAKERS: { name: string; detail: string }[] = [
  { name: 'Head-to-Head', detail: 'Direct game sweeps' },
  { name: 'Division Record', detail: 'Within division' },
  { name: 'Common Games', detail: 'Min 4 common opponents' },
  { name: 'Conf Record', detail: 'Intra-conference' },
  { name: 'SOV', detail: 'Strength of victory' },
  { name: 'SOS', detail: 'Strength of schedule' },
];

export default function PlayoffsMethodologyPage() {
  const dataset = getPlayoffPicture();

  return (
    <MethodologyPage title="Playoffs: methodology" backHref="/playoffs/" backLabel="Back to Playoffs"
      generatedAt={generatedAtOf(dataset)}
      source={DATA_SOURCES.nflverse}
    >
      <MethodologySection id="tiebreakers" title="Official tiebreaker engine mechanics (nfl_tiebreakers.R)">
        <p>{dataset.seeding_method}</p>
        <ol className="list-decimal pl-5 space-y-0.5">
          {TIEBREAKERS.map((t) => (
            <li key={t.name}>
              <span className="text-slate-200 font-semibold">{t.name}</span>: {t.detail}
            </li>
          ))}
        </ol>
      </MethodologySection>
    </MethodologyPage>
  );
}
