/**
 * Team clutch exposure for team pages (front-office#326, MB-2), read at build time
 * from momentum_board.json's `team_clutch` block. Null when the block is missing.
 */
import fs from 'fs';
import path from 'path';
import type { MomentumPayload, TeamClutchBlock, TeamClutchMethods } from '@/lib/momentumTypes';

export interface TeamClutchData {
  block: TeamClutchBlock;
  methods?: TeamClutchMethods;
}

let cache: TeamClutchData | null | undefined;

export function readTeamClutch(): TeamClutchData | null {
  if (cache !== undefined) return cache;
  try {
    const raw = fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'momentum_board.json'), 'utf8');
    const data = JSON.parse(raw) as MomentumPayload;
    cache = data.team_clutch ? { block: data.team_clutch, methods: data.methods.team_clutch } : null;
  } catch {
    cache = null;
  }
  return cache;
}

/** True when the team has a row in at least one window. */
export function hasTeamClutch(data: TeamClutchData | null, team: string): data is TeamClutchData {
  return !!data && data.block.windows.some((k) => data.block.by_window[k]?.rows.some((r) => r.team === team));
}
