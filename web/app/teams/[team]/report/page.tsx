import React from 'react';
import { notFound } from 'next/navigation';
import { TeamReportSheet } from '@/components/teamReport/TeamReportSheet';
import { readCrosswalkTeams } from '@/lib/teamPageData';
import { readTeamReport } from '@/lib/teamReport';
import { NBA_TEAMS_METADATA } from '@/lib/teams';

// Static export: one report per team in team_crosswalk.json.
export const dynamicParams = false;

export function generateStaticParams(): { team: string }[] {
  return readCrosswalkTeams().map((t) => ({ team: t.team.toUpperCase() }));
}

const teamFullName = (team: string): string => NBA_TEAMS_METADATA[team]?.fullName ?? team;

export function generateMetadata({ params }: { params: { team: string } }) {
  const name = teamFullName(params.team.toUpperCase());
  return {
    title: `${name}: Printable report`,
    description: `${name}: nine published figures on one printable page, with the data dates.`,
  };
}

export default function TeamReportPage({ params }: { params: { team: string } }) {
  const team = params.team.toUpperCase();
  if (!readCrosswalkTeams().some((t) => t.team.toUpperCase() === team)) notFound();
  return <TeamReportSheet report={readTeamReport(team)} teamName={teamFullName(team)} />;
}
