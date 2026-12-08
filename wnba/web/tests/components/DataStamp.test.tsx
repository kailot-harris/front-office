import { describe, expect, it } from 'vitest';
import React from 'react';
import { render, screen } from '@testing-library/react';
import { DataStamp, formatGeneratedAt } from '@/components/DataStamp';
import { getPayloadGeneratedAt } from '@/lib/data';

// front-office#267 (D4): one freshness + source line, from the payload's own generated_at.
describe('DataStamp', () => {
  it('formats an ISO timestamp in UTC', () => {
    expect(formatGeneratedAt('2026-11-06T19:49:32Z')).toBe('2026-11-06 19:49 UTC');
    expect(formatGeneratedAt('2026-11-06')).toBe('2026-11-06');
    expect(formatGeneratedAt('')).toBeNull();
    expect(formatGeneratedAt(undefined)).toBeNull();
    expect(formatGeneratedAt('soon')).toBeNull();
  });

  it('renders "Updated DATE · Source: SOURCE" in one line', () => {
    render(<DataStamp generatedAt="2026-12-08T05:38:00Z" source="ESPN via wehoop" />);
    expect(screen.getByTestId('data-stamp').textContent).toBe('Updated 2026-12-08 05:38 UTC · Source: ESPN via wehoop');
  });

  it('renders nothing without generated_at', () => {
    const { container } = render(<DataStamp generatedAt={null} source="ESPN via wehoop" />);
    expect(container.innerHTML).toBe('');
  });

  it('reads generated_at only from object payloads, never inventing one', () => {
    expect(getPayloadGeneratedAt('projections_models_metadata.json')).toMatch(/^\d{4}-\d{2}-\d{2}/);
    expect(getPayloadGeneratedAt('projections_season_teams.json')).toBeNull(); // array payload
    expect(getPayloadGeneratedAt('does_not_exist.json')).toBeNull();
  });
});
