import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import { ensembleFacts } from '@/lib/ensembleFacts';

const SOURCE =
  'Primary 4-Model Ensemble Blend (35% BPM, 25% RAPM, 20% Shot Quality/Fatigue, 20% Embeddings) + 2.40 HCA + ' +
  'fatigue_travel_engine.R schedule drag (rest, back-to-backs, haversine travel, circadian shift, DEN/UTA altitude), ' +
  'pnorm(margin / sqrt(11.8^2 + home rating-disagreement SD^2 + away SD^2))';

describe('ensembleFacts', () => {
  it('reads the weights, home-court points and margin spread from ratings_source', () => {
    expect(ensembleFacts(SOURCE)).toEqual({
      bpmPct: 35, rapmPct: 25, shotQualityPct: 20, embeddingsPct: 20, hcaPoints: '2.40', sigmaPoints: '11.8',
    });
  });

  it('returns null when the string changes shape, so the page falls back to the string itself', () => {
    expect(ensembleFacts('Primary 4-Model Ensemble Blend')).toBeNull();
    expect(ensembleFacts(undefined)).toBeNull();
  });

  it('parses the published matchups_slates.json', () => {
    const d = JSON.parse(fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'matchups_slates.json'), 'utf-8'));
    const f = ensembleFacts(d.ratings_source);
    expect(f).not.toBeNull();
    expect(f!.bpmPct + f!.rapmPct + f!.shotQualityPct + f!.embeddingsPct).toBe(100);
  });
});
