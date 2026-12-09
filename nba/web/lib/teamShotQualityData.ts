/**
 * Rolling shot quality (front-office#327, MB-3), read at build time from
 * momentum_board.json's `team_shot_quality` block. Null when the block is missing.
 */
import fs from 'fs';
import path from 'path';
import type { MomentumPayload, TeamShotQualityBlock, TeamShotQualityMethods } from '@/lib/momentumTypes';

export interface TeamShotQualityData {
  block: TeamShotQualityBlock;
  methods?: TeamShotQualityMethods;
}

let cache: TeamShotQualityData | null | undefined;

export function readTeamShotQuality(): TeamShotQualityData | null {
  if (cache !== undefined) return cache;
  try {
    const raw = fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'momentum_board.json'), 'utf8');
    const data = JSON.parse(raw) as MomentumPayload;
    cache = data.team_shot_quality
      ? { block: data.team_shot_quality, methods: data.methods.team_shot_quality }
      : null;
  } catch {
    cache = null;
  }
  return cache;
}
