/**
 * The Diagnostics page's three interactive pieces: the calibration axes'
 * numeric ticks, the residual bars as disclosures over the games behind them,
 * and the confusion-matrix card that replaced the home-court-advantage one.
 */
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen, within } from '@testing-library/react';
import { DiagnosticsClient, residualGameHref } from '@/components/DiagnosticsClient';
import type { ModelDiagnostics, ResidualGame } from '@/lib/types';

const game = (over: Partial<ResidualGame> = {}): ResidualGame => ({
  gameId: '401909450',
  date: '2026-12-04',
  homeTeam: 'Pistons',
  awayTeam: 'Celtics',
  predictedHomeWinProb: 0.73,
  actualWinner: 'Celtics',
  residual: 0.73,
  ...over,
});

const diagnostics = (over: Partial<ModelDiagnostics> = {}): ModelDiagnostics =>
  ({
    totalResolvedGames: 10,
    overallAccuracy: 0.6,
    brierScore: 0.21,
    logLoss: 0.6,
    homeWinRate: 0.55,
    calibration: [
      { bin: '0.7-0.8', midpoint: 0.75, count: 4, meanPredictedProb: 0.74, empiricalWinRate: 0.75 },
    ],
    accuracyDrift: [{ season: '2026', games: 10, accuracy: 0.6, brierScore: 0.21 }],
    residualDistribution: [
      { bucket: '< -0.4', count: 0, label: 'Large Under-forecast', topGames: [] },
      { bucket: '0.0 to 0.2', count: 3, label: 'Slight Over-forecast' },
      {
        bucket: '> 0.4',
        count: 7,
        label: 'Large Over-forecast',
        topGames: [game(), game({ gameId: null, date: '2026-10-21', homeTeam: 'Knicks', residual: 0.61 })],
      },
    ],
    classification: {
      games: 10,
      excluded: 0,
      matrix: { tp: 5, fp: 2, fn: 1, tn: 2 },
      metrics: {
        accuracy: 0.7,
        precision: 0.71,
        recall: 0.83,
        specificity: 0.5,
        f1: 0.77,
        precisionAwayForecast: 0.67,
      },
      breakdowns: { confidence: [], side: [], team: [], period: [] },
    },
    ...over,
  }) as ModelDiagnostics;

describe('DiagnosticsClient calibration axes', () => {
  it('labels both axes every 20 points so a bin can be read off the chart', () => {
    const { container } = render(<DiagnosticsClient diagnostics={diagnostics()} />);
    const svg = container.querySelector('svg[viewBox="0 0 400 400"]') as SVGSVGElement;
    const labels = Array.from(svg.querySelectorAll('text')).map((t) => t.textContent?.trim());
    for (const tick of ['0%', '20%', '40%', '60%', '80%', '100%']) {
      // One on each axis.
      expect(labels.filter((l) => l === tick)).toHaveLength(2);
    }
  });

  it('places a horizontal grid line at the same height the data uses for that value', () => {
    const { container } = render(<DiagnosticsClient diagnostics={diagnostics()} />);
    const svg = container.querySelector('svg[viewBox="0 0 400 400"]') as SVGSVGElement;
    // 80% maps to y = 360 - 0.8 * 320 = 104, which is where the bin at an
    // empirical 80% win rate would be drawn.
    const ys = Array.from(svg.querySelectorAll('line'))
      .filter((l) => l.getAttribute('x1') === '40' && l.getAttribute('x2') === '360')
      .map((l) => l.getAttribute('y1'));
    expect(ys).toContain('104');
  });
});

describe('DiagnosticsClient residual bars', () => {
  it('hides the game list until the bar is opened, then lists the games largest miss first', () => {
    render(<DiagnosticsClient diagnostics={diagnostics()} />);
    expect(screen.queryByText(/Largest 2 of 7 misses/)).not.toBeInTheDocument();

    const bar = screen.getByRole('button', { name: /> 0\.4/ });
    expect(bar).toHaveAttribute('aria-expanded', 'false');
    fireEvent.click(bar);

    expect(bar).toHaveAttribute('aria-expanded', 'true');
    const panel = document.getElementById(bar.getAttribute('aria-controls') as string) as HTMLElement;
    expect(within(panel).getByText('Largest 2 of 7 misses in this bucket')).toBeInTheDocument();
    expect(within(panel).getByText('Celtics @ Pistons')).toBeInTheDocument();

    fireEvent.click(bar);
    expect(screen.queryByText(/Largest 2 of 7 misses/)).not.toBeInTheDocument();
  });

  it('sends a listed game to its own replay', () => {
    render(<DiagnosticsClient diagnostics={diagnostics()} />);
    fireEvent.click(screen.getByRole('button', { name: /> 0\.4/ }));
    const link = screen.getByRole('link', { name: /Celtics @ Pistons/ });
    expect(link).toHaveAttribute('href', '/matchups?game=401909450&section=flow');
    expect(residualGameHref('401909450')).toBe('/matchups?game=401909450&section=flow');
  });

  it('lists a game with no event id without linking it nowhere', () => {
    render(<DiagnosticsClient diagnostics={diagnostics()} />);
    fireEvent.click(screen.getByRole('button', { name: /> 0\.4/ }));
    expect(screen.getByText('Celtics @ Knicks')).toBeInTheDocument();
    expect(screen.queryByRole('link', { name: /Celtics @ Knicks/ })).not.toBeInTheDocument();
  });

  it('leaves a bar with no published games as a plain bar, not an empty dropdown', () => {
    render(<DiagnosticsClient diagnostics={diagnostics()} />);
    // An empty bucket, and a bucket from a file published before topGames existed.
    expect(screen.queryByRole('button', { name: /< -0\.4/ })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: /0\.0 to 0\.2/ })).not.toBeInTheDocument();
    expect(screen.getByText('< -0.4')).toBeInTheDocument();
  });
});

describe('DiagnosticsClient headline cards', () => {
  it('shows the four confusion-matrix counts in place of the home court advantage card', () => {
    render(<DiagnosticsClient diagnostics={diagnostics()} />);
    expect(screen.queryByText(/Home Court Advantage/i)).not.toBeInTheDocument();
    const card = screen.getByText('Forecast Confusion Matrix').closest('div')
      ?.parentElement as HTMLElement;
    for (const count of ['5', '2', '1']) {
      expect(within(card).getAllByText(count).length).toBeGreaterThan(0);
    }
    expect(within(card).queryByText(/graded games/)).not.toBeInTheDocument();
  });

  it('states the record once, with no baseline or Track record link, instead of three cards', () => {
    render(<DiagnosticsClient diagnostics={diagnostics()} />);
    expect(screen.queryByText(/Overall Win Rate Accuracy/i)).not.toBeInTheDocument();
    expect(screen.queryByText(/Log-Loss Reliability/i)).not.toBeInTheDocument();
    const summary = screen.getByTestId('diagnostics-summary');
    expect(summary.textContent).toMatch(/Picked the winner/);
    expect(summary.textContent).not.toMatch(/simple rule|Track record/);
    expect(within(summary).queryByRole('link')).toBeNull();
  });

  it('says so rather than showing an empty grid when nothing has been graded', () => {
    render(<DiagnosticsClient diagnostics={diagnostics({ classification: undefined })} />);
    expect(screen.getByText(/nothing to classify/)).toBeInTheDocument();
  });
});

describe('DiagnosticsClient cadence split (#515 Q4)', () => {
  it('auto-hides the cadence split when cadenceSplit is null or has 0 game-day rows', () => {
    const { rerender } = render(<DiagnosticsClient diagnostics={diagnostics({ cadenceSplit: null })} />);
    expect(screen.queryByTestId('diagnostics-cadence-split')).toBeNull();

    rerender(
      <DiagnosticsClient
        diagnostics={diagnostics({
          cadenceSplit: {
            cutoverDate: '2027-01-15',
            weekly: { games: 120, overallAccuracy: 0.625, brierScore: 0.228, logLoss: 0.651 },
            gameDay: { games: 0, overallAccuracy: 0, brierScore: 0, logLoss: 0 },
          },
        })}
      />,
    );
    expect(screen.queryByTestId('diagnostics-cadence-split')).toBeNull();
  });

  it('renders both weekly and game-day cadence summaries when post-cutover rows exist', () => {
    render(
      <DiagnosticsClient
        diagnostics={diagnostics({
          cadenceSplit: {
            cutoverDate: '2027-01-15',
            weekly: { games: 90, overallAccuracy: 0.611, brierScore: 0.231, logLoss: 0.658 },
            gameDay: { games: 30, overallAccuracy: 0.667, brierScore: 0.219, logLoss: 0.632 },
          },
        })}
      />,
    );

    const block = screen.getByTestId('diagnostics-cadence-split');
    expect(block).toBeInTheDocument();
    expect(block).toHaveTextContent('Logging cadence switched to game-day on 2027-01-15');
    expect(block).toHaveTextContent('Weekly cadence (before 2027-01-15): 61.1% (90 games · Brier 0.231)');
    expect(block).toHaveTextContent('Game-day cadence (from 2027-01-15): 66.7% (30 games · Brier 0.219)');
  });
});
