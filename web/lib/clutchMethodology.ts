/**
 * Typed clutch methodology constants synced with build_clutch_dataset.R and
 * R/clutch_dwpa.R. Tested by web/__tests__/clutchMethodology.test.ts.
 */
export const CLUTCH_METHODOLOGY = {
  window: {
    minPeriod: 4,
    maxSecondsRemaining: 300,
    maxPrePlayMargin: 5,
  },
  floors: {
    minClutchFga: 20,
    defMinGamesFloor: 5,
    defSeasonShare: 0.15,
    ebPriorGames: 8,
  },
  wpModel: {
    sigma: 11.8,
    hcaPts: 2.4,
    possPts: 0.55,
    possessionSwingPts: 1.1,
    hybridEventWeight: 0.5,
    blockStopShare: 0.5,
    defaultConfidenceLevel: 95 as const,
  },
  usci: {
    min: 0,
    max: 150,
  },
  archetypes: {
    closerUsciMin: 65.0,
    riserTsDeltaMin: 2.0,
    defAnchorDwpaMin: 1.5,
    spotUpUnassistedMax: 35.0,
    spotUpTsMin: 58.0,
  },
} as const;
