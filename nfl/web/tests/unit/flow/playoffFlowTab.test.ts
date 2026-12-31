// @vitest-environment jsdom
/** The archived Game flow tab for a playoff game that went to overtime (NFL_analytics#516): no number in overtime. */
import '@testing-library/jest-dom/vitest';
import React from 'react';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import regFixture from '../../fixtures/flow/espn_summary_car_tb_final.json';
import { summaryToArchive } from '@/lib/flow/nflArchive';
import { NflGameFlowTab } from '@/components/flow/NflGameFlowTab';
import { PLAYOFF_OT_TEXT } from '@/lib/live/playoffGames';

const r = summaryToArchive(regFixture, new Date('2026-12-05T00:00:00Z'), { margin: -2.5, sigma: 13.5, model: null });
if (!r.ok) throw new Error(r.error);
const OT = 6;
const n = r.archive.plays.length;
/** The real game with its last plays moved to a fifth period. */
const OT_ARCHIVE = { ...r.archive, periods: 5, plays: r.archive.plays.map((p, i) => (i >= n - OT ? { ...p, period: 5 } : p)) };

const show = async (archive: unknown, playoff: boolean) => {
  vi.stubGlobal('fetch', vi.fn(async () => ({ ok: true, status: 200, json: async () => archive })));
  render(React.createElement(NflGameFlowTab, { espnEventId: '1', playoff }));
  await waitFor(() => expect(screen.getByTestId('flow-replay')).toBeInTheDocument());
};
/** Points on the whole-game curve, without its starting point. */
const curve = () => screen.getByTestId('flow-curve-whole').getAttribute('d')!.split(' ').length - 1;
const text = () => screen.getByTestId('flow-replay').textContent ?? '';

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe('NflGameFlowTab, playoff overtime', () => {
  it('shows no number on an overtime play, stops the curve at the end of regulation and says why', async () => {
    await show(OT_ARCHIVE, true);
    expect(text()).not.toMatch(/win probability \d+%/);
    expect(curve()).toBe(n - OT);
    expect(text()).toContain(PLAYOFF_OT_TEXT);
    // Back in regulation the number returns.
    for (let k = 0; k < 4; k++) fireEvent.click(screen.getByRole('button', { name: 'Back one drive' }));
    expect(text()).toMatch(/win probability \d+%/);
  });

  it('leaves a regular-season overtime game as it was', async () => {
    await show(OT_ARCHIVE, false);
    expect(text()).toMatch(/win probability \d+%/);
    expect(curve()).toBe(n);
    expect(text()).not.toMatch(/playoff/i);
  });

  it('leaves a playoff game decided in regulation with its whole curve', async () => {
    await show(r.archive, true);
    expect(curve()).toBe(n);
    expect(text()).not.toContain(PLAYOFF_OT_TEXT);
  });
});
