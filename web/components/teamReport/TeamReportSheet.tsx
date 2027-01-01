import React from 'react';
import type { ReportFigure, TeamReport } from '@/lib/teamReport';

/**
 * The printed team report (NBA_analytics#710): black on white in both themes,
 * one US Letter page. In print, everything outside the report is hidden.
 */
const CSS = `
.nba-report{background:#fff;color:#000;max-width:7.5in;margin:0 auto;padding:1rem;font-size:0.875rem;line-height:1.35}
.nba-report h1,.nba-report h2,.nba-report th,.nba-report td,.nba-report p,.nba-report li{color:#000}
.nba-report h1{font-size:1.5rem;font-weight:700;margin:0}
.nba-report h2{font-size:1rem;font-weight:700;margin:0.75rem 0 0.25rem}
.nba-report table{width:100%;border-collapse:collapse;margin-top:0.75rem}
.nba-report th,.nba-report td{border-bottom:1px solid #000;padding:0.25rem 0.5rem 0.25rem 0;text-align:left;vertical-align:top}
.nba-report th{font-weight:600}
.nba-report .nba-report-small{font-size:0.75rem}
.nba-report ul{margin:0;padding-left:1.1rem;list-style:disc}
@media print{
  @page{size:letter;margin:0.5in}
  html,body{background:#fff !important}
  body::before,body::after{display:none !important}
  body:has(.nba-report) > :not(:has(.nba-report)){display:none !important}
  body:has(.nba-report) :has(> main) > :not(main){display:none !important}
  main:has(.nba-report) > :not(.nba-report):not(:has(.nba-report)){display:none !important}
  main:has(.nba-report){padding:0 !important}
  .nba-report{max-width:none;padding:0;font-size:10.5pt}
}
`;

const ordinal = (n: number): string => {
  const suffix = n % 100 >= 11 && n % 100 <= 13 ? 'th' : (['th', 'st', 'nd', 'rd'][n % 10] ?? 'th');
  return `${n}${suffix}`;
};

function FigureRow({ f }: { f: ReportFigure }) {
  return (
    <tr data-testid="report-figure" data-figure={f.key}>
      <th scope="row">{f.label}</th>
      <td>{f.value ?? '—'}</td>
      <td className="nba-report-small">
        {[f.sample, f.position ? `${ordinal(f.position.position)} highest of ${f.position.of}` : null, f.note]
          .filter(Boolean)
          .join('. ')}
      </td>
    </tr>
  );
}

export function TeamReportSheet({ report, teamName }: { report: TeamReport; teamName: string }) {
  const { record, recordNote, uncountedGameNote, figures, standouts, dates } = report;
  return (
    <article className="nba-report" data-testid="team-report">
      <style dangerouslySetInnerHTML={{ __html: CSS }} />
      <h1>{teamName}</h1>
      <p>{record ? `Record ${record.wins}-${record.losses}` : `Record: ${recordNote}`}</p>
      <table>
        <thead>
          <tr>
            <th scope="col">Figure</th>
            <th scope="col">Value</th>
            <th scope="col">Sample</th>
          </tr>
        </thead>
        <tbody>
          {figures.map((f, i) => (
            // The keys are unique in a built report; the index keeps React quiet about any other list.
            <FigureRow key={`${f.key}-${i}`} f={f} />
          ))}
        </tbody>
      </table>
      {standouts.length > 0 ? (
        <section data-testid="report-standouts">
          <h2>Stands out</h2>
          <ul>
            {standouts.map((s, i) => (
              <li key={`${s.key}-${i}`} data-testid="report-standout">
                {`${s.label}: ${s.value}. ${ordinal(s.position)} ${s.end} of ${s.of}, ${s.sample}.`}
              </li>
            ))}
          </ul>
        </section>
      ) : null}
      <section data-testid="report-method" className="nba-report-small">
        <h2>How to read this</h2>
        <p>
          Ratings cover the team’s most recent games, up to 18. Point difference and the clutch figures cover the games
          played this season. Opponent shot shares are differences from the league share, in percentage points.
        </p>
        {uncountedGameNote ? (
          <p>
            The record and point difference follow the official standings, which leave out the NBA Cup championship game;
            the clutch and opponent-shot figures count it, and so do the ratings when it is among the games they cover.
          </p>
        ) : null}
        <p>
          Only offensive rating and the corner-three share are put in order: in studies of earlier seasons, each agreed
          with itself (0.7 or higher) between a team’s odd and even games. A figure stands out when it is in the highest
          or lowest three of that order.
        </p>
        <p>Figures describe games played; they are not forecasts.</p>
        {dates.length > 0 ? (
          <p data-testid="report-dates">
            {`Data through: ${dates.map((d) => `${d.label}, ${d.date}`).join('; ')}.`}
          </p>
        ) : null}
      </section>
    </article>
  );
}
