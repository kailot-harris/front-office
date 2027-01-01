import { render, screen } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import { TeamReportSheet } from '@/components/teamReport/TeamReportSheet';
import type { ReportFigure, ReportStandout, TeamReport } from '@/lib/teamReport';

const figures: ReportFigure[] = Array.from({ length: 9 }, (_, i) => ({
  key: 'ortg',
  label: `Figure ${i + 1}`,
  value: `${i + 1}.0`,
  sample: 'last 18 games',
  position: i === 0 ? { position: 2, of: 30 } : null,
  note: null,
}));

const standout = (position: number, end: 'highest' | 'lowest'): ReportStandout => ({
  key: 'ortg',
  label: `Standout ${position}`,
  value: '120.0',
  sample: 'last 18 games',
  position,
  of: 30,
  end,
});

const report = (over: Partial<TeamReport> = {}): TeamReport => ({
  team: 'AAA',
  record: { wins: 20, losses: 14 },
  recordNote: null,
  uncountedGameNote: false,
  figures,
  standouts: [standout(1, 'highest'), standout(2, 'lowest'), standout(3, 'highest')],
  dates: [
    { label: 'Ratings and clutch games', date: '2026-12-30' },
    { label: 'Opponent shots', date: '2026-12-29' },
  ],
  ...over,
});

const show = (r: TeamReport) => render(<TeamReportSheet report={r} teamName="Test Team" />);

describe('TeamReportSheet', () => {
  it('puts name and record first, then nine figures, standouts and the method note', () => {
    const { container } = show(report());
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('Test Team');
    expect(screen.getByTestId('team-report')).toHaveTextContent('20-14');
    expect(screen.getAllByTestId('report-figure')).toHaveLength(9);
    const order = Array.from(container.querySelectorAll('[data-testid]'))
      .map((n) => n.getAttribute('data-testid'))
      .filter((id) => ['report-figure', 'report-standouts', 'report-method'].includes(id as string));
    expect(order).toEqual([...Array(9).fill('report-figure'), 'report-standouts', 'report-method']);
  });

  it('words each standout with its end, position and sample', () => {
    show(report());
    const items = screen.getAllByTestId('report-standout');
    expect(items).toHaveLength(3);
    expect(screen.getByTestId('report-standouts')).toHaveTextContent('Stands out');
    expect(items[0]).toHaveTextContent('1st highest of 30');
    expect(items[1]).toHaveTextContent('2nd lowest of 30');
    expect(items[2]).toHaveTextContent('3rd highest of 30');
    expect(items[2]).toHaveTextContent('last 18 games');
  });

  it('shows no strip when there are no standouts', () => {
    show(report({ standouts: [] }));
    expect(screen.queryByTestId('report-standouts')).toBeNull();
  });

  it('shows why a figure is missing, and the record when there is none', () => {
    const missing = figures.map((f, i) => (i === 4 ? { ...f, value: null, note: 'No clutch games yet' } : f));
    show(report({ figures: missing, record: null, recordNote: 'No games played yet' }));
    expect(screen.getAllByTestId('report-figure')[4]).toHaveTextContent('No clutch games yet');
    expect(screen.getByTestId('team-report')).toHaveTextContent('No games played yet');
  });

  it('shows both data dates and uses no banned word', () => {
    show(report());
    const dates = screen.getByTestId('report-dates');
    expect(dates).toHaveTextContent('2026-12-30');
    expect(dates).toHaveTextContent('2026-12-29');
    expect(screen.getByTestId('team-report').textContent).not.toMatch(
      /strength|weakness|\b(bet|bets|betting|wager|spread|moneyline|parlay)\b/i,
    );
  });

  // NBA_analytics#710 review: two teams' clutch counts run one game past their record.
  it('prints the reason it is given when there is no record', () => {
    show(report({ record: null, recordNote: 'Not published' }));
    expect(screen.getByTestId('team-report')).toHaveTextContent('Record: Not published');
    expect(screen.getByTestId('team-report')).not.toHaveTextContent('No games played yet');
  });

  it('leaves out the NBA Cup sentence when the game counts agree', () => {
    show(report());
    expect(screen.getByTestId('report-method')).not.toHaveTextContent('NBA Cup');
  });

  it('says the record leaves out the NBA Cup championship and the other figures count it', () => {
    show(report({ uncountedGameNote: true }));
    expect(screen.getByTestId('report-method')).toHaveTextContent(
      'The record and point difference follow the official standings, which leave out the NBA Cup championship game; the clutch and opponent-shot figures count it, and so do the ratings when it is among the games they cover.',
    );
  });

  it('says the reliability of the two ordered figures comes from earlier seasons', () => {
    show(report());
    expect(screen.getByTestId('report-method')).toHaveTextContent(
      'in studies of earlier seasons, each agreed with itself (0.7 or higher) between a team’s odd and even games',
    );
  });
});
