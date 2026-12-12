/**
 * The ensemble's numbers, read from the dataset's `ratings_source` string
 * (build_matchups_dataset.R writes it from HCA_POINTS and MARGIN_SIGMA in config.R),
 * so the plain-English method on /matchups/methodology never drifts from the build.
 * Returns null when the string has changed shape; the page then shows the string alone.
 */
export interface EnsembleFacts {
  bpmPct: number;
  rapmPct: number;
  shotQualityPct: number;
  embeddingsPct: number;
  hcaPoints: string;
  sigmaPoints: string;
}

export function ensembleFacts(ratingsSource: string | null | undefined): EnsembleFacts | null {
  if (typeof ratingsSource !== 'string') return null;
  const w = /(\d+)% BPM, (\d+)% RAPM, (\d+)% Shot Quality\/Fatigue, (\d+)% Embeddings/.exec(ratingsSource);
  const hca = /\+ (\d+(?:\.\d+)?) HCA/.exec(ratingsSource);
  const sigma = /sqrt\((\d+(?:\.\d+)?)\^2/.exec(ratingsSource);
  if (!w || !hca || !sigma) return null;
  return {
    bpmPct: Number(w[1]),
    rapmPct: Number(w[2]),
    shotQualityPct: Number(w[3]),
    embeddingsPct: Number(w[4]),
    hcaPoints: hca[1],
    sigmaPoints: sigma[1],
  };
}
