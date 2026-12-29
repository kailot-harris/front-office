/**
 * Rolling shot quality view on the Momentum Board (front-office#327, MB-3).
 * Read from the published momentum_board.json: the gap is always drawn with its
 * interval, an interval that includes zero is read in words and shows no rank, the
 * shrinkage rules are stated on the 5- and 10-game windows, and the board's view
 * switch opens it.
 */
import React from 'react';
import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { MomentumClient } from '@/components/MomentumClient';
import {
  GapCell,
  SQ_NOT_DISTINGUISHABLE,
  SQ_NO_RANK,
  TeamShotQualityView,
  sortShotQualityRows,
} from '@/components/TeamShotQuality';
import type { MomentumPayload, TeamShotQualityBlock, TeamShotQualityEnd } from '@/lib/momentumTypes';
import { MISSING_PLAY_BY_PLAY, isBlankShotQualityRow } from '../helpers/shotQualityBlanks';

const DATA: MomentumPayload = JSON.parse(
  fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'momentum_board.json'), 'utf8'),
);
const SQ = DATA.team_shot_quality as TeamShotQualityBlock;
const METHODS = DATA.methods.team_shot_quality;

const rowEl = (team: string) => document.querySelector<HTMLElement>(`tr[data-team="${team}"]`)!;

const end = (over: Partial<TeamShotQualityEnd>): TeamShotQualityEnd => ({
  attempts: 450,
  xefg: 0.53,
  xefg_raw: 0.53,
  xefg_rank: 10,
  actual_efg: 0.55,
  gap: 0.02,
  gap_raw: 0.02,
  gap_low: -0.03,
  gap_high: 0.07,
  gap_se: 0.0255,
  gap_interval_includes_zero: true,
  gap_rank: null,
  gap_reading: SQ_NOT_DISTINGUISHABLE,
  shrinkage: null,
  null_reasons: null,
  ...over,
});

describe('GapCell', () => {
  it('draws the interval, says "not distinguishable from expected" and shows no rank when it includes zero', () => {
    render(<GapCell end={end({})} of={30} />);
    expect(screen.getByTestId('sq-interval-bar')).toBeInTheDocument();
    expect(screen.getByTestId('sq-gap-range').textContent).toBe('-3.0 to +7.0');
    expect(screen.getByTestId('sq-reading').textContent).toBe(SQ_NOT_DISTINGUISHABLE);
    expect(screen.getByTestId('sq-gap-rank').textContent).toBe(SQ_NO_RANK);
  });

  it('shows no rank even if a rank were present, when the interval includes zero', () => {
    render(<GapCell end={end({ gap_rank: 3 })} of={30} />);
    expect(screen.getByTestId('sq-gap-rank').textContent).toBe(SQ_NO_RANK);
  });

  it('shows the rank and the direction when the interval excludes zero', () => {
    render(
      <GapCell
        end={end({ gap: 0.08, gap_low: 0.03, gap_high: 0.13, gap_interval_includes_zero: false, gap_rank: 2, gap_reading: 'making more than expected' })}
        of={30}
      />,
    );
    expect(screen.getByTestId('sq-interval-bar')).toBeInTheDocument();
    expect(screen.getByTestId('sq-reading').textContent).toBe('making more than expected');
    expect(screen.getByTestId('sq-gap-rank').textContent).toBe('2nd of 30');
  });
});

describe('TeamShotQualityView', () => {
  it('shows every team for the default window, both ends, each gap with its interval', () => {
    render(<TeamShotQualityView block={SQ} methods={METHODS} />);
    expect(screen.getByRole('button', { name: SQ.by_window[SQ.default_window].label })).toHaveAttribute('aria-pressed', 'true');
    expect(document.querySelectorAll('tbody tr[data-team]')).toHaveLength(30);
    for (const r of SQ.by_window[SQ.default_window].rows) {
      if (isBlankShotQualityRow(r)) continue;
      const tr = rowEl(r.team);
      expect(within(tr).getAllByTestId('sq-interval-bar'), r.team).toHaveLength(2);
      expect(within(tr).getAllByTestId('sq-xefg')).toHaveLength(2);
      expect(within(tr).getAllByTestId('sq-actual')).toHaveLength(2);
    }
  });

  it('reads every interval that includes zero in words, with no rank (every window)', async () => {
    const user = userEvent.setup();
    render(<TeamShotQualityView block={SQ} methods={METHODS} />);
    for (const k of SQ.windows) {
      await user.click(screen.getByRole('button', { name: SQ.by_window[k].label }));
      for (const r of SQ.by_window[k].rows) {
        if (isBlankShotQualityRow(r)) continue;
        for (const e of ['offence', 'defence'] as const) {
          const cell = within(rowEl(r.team)).getByTestId(`sq-gap-${e}`);
          const zero = r[e].gap_low! <= 0 && r[e].gap_high! >= 0;
          expect(within(cell).getByTestId('sq-interval-bar')).toBeInTheDocument();
          const reading = within(cell).getByTestId('sq-reading').textContent;
          const rank = within(cell).getByTestId('sq-gap-rank').textContent;
          if (zero) {
            expect(reading, `${k} ${r.team} ${e}`).toBe(SQ_NOT_DISTINGUISHABLE);
            expect(rank).toBe(SQ_NO_RANK);
          } else {
            expect(reading).not.toBe(SQ_NOT_DISTINGUISHABLE);
          }
        }
      }
    }
  });

  it('shows the reason and draws nothing for a team whose row is blank, and lists it last', () => {
    const block: TeamShotQualityBlock = structuredClone(SQ);
    const k = block.default_window;
    const row = block.by_window[k].rows.find((r) => !isBlankShotQualityRow(r))!;
    const blank = end({
      attempts: null, xefg: null, xefg_raw: null, xefg_rank: null, actual_efg: null, gap: null, gap_raw: null,
      gap_low: null, gap_high: null, gap_se: null, gap_interval_includes_zero: null, gap_reading: null,
      null_reasons: { row: MISSING_PLAY_BY_PLAY },
    });
    Object.assign(row, { complete: false, offence: blank, defence: blank });
    // Only this team blank, whatever the published file holds.
    block.by_window[k].rows = block.by_window[k].rows.filter((r) => r === row || !isBlankShotQualityRow(r));
    render(<TeamShotQualityView block={block} methods={METHODS} />);
    const tr = rowEl(row.team);
    expect(within(tr).queryByTestId('sq-interval-bar')).toBeNull();
    expect(within(tr).queryByTestId('sq-gap-rank')).toBeNull();
    expect(tr.outerHTML).toContain(MISSING_PLAY_BY_PLAY);
    expect(tr.textContent).not.toMatch(/NaN|null|undefined/);
    const order = Array.from(document.querySelectorAll<HTMLElement>('tbody tr[data-team]')).map((r) => r.dataset.team);
    expect(order[order.length - 1]).toBe(row.team);
  });

  it('states the three shrinkage rules on the 5- and 10-game windows only', async () => {
    const user = userEvent.setup();
    render(<TeamShotQualityView block={SQ} methods={METHODS} />);
    for (const k of SQ.windows) {
      await user.click(screen.getByRole('button', { name: SQ.by_window[k].label }));
      const note = screen.queryByTestId('sq-shrink-note');
      if (k === '5' || k === '10') {
        expect(note, k).not.toBeNull();
        expect(note!.textContent).toMatch(/Defensive gap: toward zero/);
        expect(note!.textContent).toMatch(/Offensive gap: toward the team's own season gap/);
        expect(note!.textContent).toMatch(/Expected eFG%, both ends: toward the team's own season value/);
      } else {
        expect(note, k).toBeNull();
      }
    }
  });

  it('orders rows by expected eFG% rank on the chosen end', async () => {
    const user = userEvent.setup();
    render(<TeamShotQualityView block={SQ} methods={METHODS} />);
    const order = () => Array.from(document.querySelectorAll<HTMLElement>('tbody tr[data-team]')).map((r) => r.dataset.team);
    const rows = SQ.by_window[SQ.default_window].rows;
    expect(order()).toEqual(sortShotQualityRows(rows, 'defence').map((r) => r.team));
    await user.click(screen.getByRole('button', { name: 'Offense' }));
    expect(order()).toEqual(sortShotQualityRows(rows, 'offence').map((r) => r.team));
  });

  it('uses no betting terms or code identifiers in visible text', () => {
    render(<TeamShotQualityView block={SQ} methods={METHODS} />);
    const text = document.body.textContent ?? '';
    // Word boundaries: "between" is not "bet".
    expect(text).not.toMatch(/\b(odds|spread|spreads|bet|bets|betting|wager|parlay|sportsbook|moneyline)\b|\.R\b|[a-z]+_[a-z_]+/i);
  });
});

describe('MomentumClient view switch (shot quality)', () => {
  it('switches from the board to the shot quality view and back', async () => {
    const user = userEvent.setup();
    render(<MomentumClient data={DATA} />);
    expect(screen.getByRole('button', { name: 'Momentum board' })).toHaveAttribute('aria-pressed', 'true');
    await user.click(screen.getByRole('button', { name: 'Shot quality, both ends' }));
    expect(screen.getByTestId('team-shot-quality-view')).toBeInTheDocument();
    expect(screen.queryByTestId('momentum-scroll')).toBeNull();
    await user.click(screen.getByRole('button', { name: 'Momentum board' }));
    expect(screen.queryByTestId('team-shot-quality-view')).toBeNull();
  });
});
