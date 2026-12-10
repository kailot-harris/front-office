// @vitest-environment jsdom
import React from 'react';
import { afterEach, describe, expect, it } from 'vitest';
import { cleanup, render, screen } from '@testing-library/react';
import { WpSparkline, WP_SPARKLINE_CSS, sparklinePath } from '../../components/fo-shared/WpSparkline';
import { appendPoint, describe as describeHistory, readHistory } from '../../components/fo-shared/live/wpHistory';

/**
 * Win-probability sparkline (front-office#353). SYNCED FILE: source
 * front-office/shared-ui/_test/, copied by front-office/tools/sync-fo-shared-ui.mjs.
 * Never edit a sport repo copy.
 */
afterEach(() => cleanup());

const T0 = Date.UTC(2026, 11, 10, 1, 0, 0);
const pts = (...wps: number[]) => wps.map((wp, i) => ({ t: T0 + i * 300_000, wp }));

describe('WpSparkline', () => {
  it('shows "collecting…" and no line under 3 points', () => {
    for (const points of [[], pts(0.54), pts(0.54, 0.6)]) {
      render(<WpSparkline points={points} teamLabel="BOS" />);
      const box = screen.getByTestId('wp-sparkline');
      expect(box.getAttribute('data-state')).toBe('collecting');
      expect(screen.getByTestId('wp-sparkline-collecting').textContent).toContain('collecting…');
      expect(box.querySelector('svg')).toBeNull();
      expect(screen.queryByRole('img')).toBeNull();
      cleanup();
    }
  });

  it('draws an SVG line with an accessible text label at 3 points or more', () => {
    const points = pts(0.54, 0.6, 0.712);
    render(<WpSparkline points={points} teamLabel="BOS" />);
    const text = 'BOS win probability moved from 54% to 71% over the last 10 min';
    expect(describeHistory(points, 'BOS')).toBe(text);
    const img = screen.getByRole('img', { name: text });
    expect(img.tagName.toLowerCase()).toBe('svg');
    expect(screen.getByTestId('wp-sparkline').getAttribute('data-state')).toBe('line');
    // The same text is in the document for screen readers.
    expect(screen.getByTestId('wp-sparkline-text').textContent).toBe(text);
    const line = img.querySelector('polyline');
    expect(line?.getAttribute('points')).toBe(sparklinePath(points, 96, 24));
    expect(line?.getAttribute('points')?.split(' ')).toHaveLength(3);
  });

  it('plots the recorded probabilities exactly: time across, probability up', () => {
    expect(sparklinePath(pts(0, 0.5, 1), 100, 20)).toBe('0,20 50,10 100,0');
  });

  it('draws what the history store kept', () => {
    const map = new Map<string, string>();
    const storage = { getItem: (k: string) => map.get(k) ?? null, setItem: (k: string, v: string) => void map.set(k, v), removeItem: (k: string) => void map.delete(k) };
    for (const p of pts(0.4, 0.45, 0.5)) appendPoint('nba', 'g1', p, { storage, now: () => p.t });
    const kept = readHistory('nba', 'g1', { storage, now: () => T0 + 600_000 });
    render(<WpSparkline points={kept} teamLabel="NYK" />);
    expect(screen.getByRole('img').getAttribute('aria-labelledby')).toBeTruthy();
    expect(screen.getByTestId('wp-sparkline-text').textContent).toBe('NYK win probability moved from 40% to 50% over the last 10 min');
  });

  it('uses only --fo-* colour tokens (and system colours in forced-colors mode)', () => {
    expect(WP_SPARKLINE_CSS).not.toMatch(/#[0-9a-f]{3,8}\b|rgba?\(|hsla?\(/i);
    for (const m of WP_SPARKLINE_CSS.matchAll(/(?:color|stroke|fill):([^;}]+)/g)) {
      expect(m[1].trim()).toMatch(/^(var\(--fo-[a-z0-9-]+\)|none|CanvasText|GrayText)$/);
    }
  });

  it('uses no betting words', () => {
    render(<WpSparkline points={pts(0.2, 0.3, 0.9)} teamLabel="KC" />);
    const all = document.body.textContent ?? '';
    expect(all).not.toMatch(/\b(odds|bets?|betting|wager\w*|stakes?|moneyline|parlay|sportsbook|bookmaker|vig|spreads?|gambl\w*)\b/i);
  });
});
