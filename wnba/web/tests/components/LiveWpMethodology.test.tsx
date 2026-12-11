import { describe, expect, it } from 'vitest';
import React from 'react';
import path from 'node:path';
import { render, screen } from '@testing-library/react';
import { LiveWpMethodology, binLabel } from '@/components/LiveWpMethodology';
import { loadLiveWpValidation, parseLiveWpValidation } from '@/lib/liveWpValidation';

// front-office#401: the in-game win probability's held-out validation on the methodology page.
const dataDir = path.join(__dirname, '..', '..', 'public', 'data');

describe('live win-probability validation', () => {
  it('loads the published file and shows its numbers', () => {
    const v = loadLiveWpValidation(dataDir);
    expect(v).not.toBeNull();
    render(<LiveWpMethodology v={v} />);
    expect(screen.getByText(v!.holdout.brier.live.toFixed(4))).toBeTruthy();
    expect(screen.getAllByText(v!.holdout.brier.pregame.toFixed(4)).length).toBeGreaterThan(0);
    expect(screen.getAllByRole('table')).toHaveLength(2);
  });

  it('shows no numbers when the file is missing or broken', () => {
    expect(loadLiveWpValidation(path.join(dataDir, 'no-such-dir'))).toBeNull();
    expect(parseLiveWpValidation(null)).toBeNull();
    expect(parseLiveWpValidation({ settings: {}, holdout: {} })).toBeNull();
    const v = loadLiveWpValidation(dataDir)!;
    expect(parseLiveWpValidation({ ...v, holdout: { ...v.holdout, brier: { live: null } } })).toBeNull();
    render(<LiveWpMethodology v={null} />);
    expect(screen.queryByRole('table')).toBeNull();
    expect(screen.getByText(/not available/)).toBeTruthy();
  });

  it('labels calibration bins as percentages', () => {
    expect(binLabel('[0,0.1]')).toBe('0–10%');
    expect(binLabel('(0.9,1]')).toBe('90–100%');
    expect(binLabel('other')).toBe('other');
  });
});
