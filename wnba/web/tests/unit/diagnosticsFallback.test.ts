import fs from 'fs';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { getDiagnostics } from '@/lib/data';
import { ModelDiagnosticsSchema } from '../contracts/schemas';

describe('getDiagnostics() with no payload file', () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('returns null metrics that satisfy the diagnostics schema', () => {
    // Only the lookup is mocked; the committed payload is never moved or edited.
    const exists = vi.spyOn(fs, 'existsSync').mockReturnValue(false);

    const diag = getDiagnostics();

    expect(exists).toHaveBeenCalledWith(expect.stringContaining('projections_diagnostics.json'));
    expect(diag).toMatchObject({
      totalResolvedGames: 0,
      overallAccuracy: null,
      brierScore: null,
      logLoss: null,
      homeWinRate: null,
      calibration: [],
      accuracyDrift: [],
      residualDistribution: [],
    });
    const parsed = ModelDiagnosticsSchema.safeParse(diag);
    expect(parsed.error?.issues ?? []).toEqual([]);
  });
});
