/**
 * Look-ahead schedule difficulty (front-office#328, MB-4), read at build time from
 * momentum_board.json's `schedule_difficulty` block. Null when the block is missing.
 */
import fs from 'fs';
import path from 'path';
import type { MomentumPayload, ScheduleDifficultyBlock, ScheduleDifficultyMethods } from '@/lib/momentumTypes';

export interface ScheduleDifficultyData {
  block: ScheduleDifficultyBlock;
  methods?: ScheduleDifficultyMethods;
}

let cache: ScheduleDifficultyData | null | undefined;

export function readScheduleDifficulty(): ScheduleDifficultyData | null {
  if (cache !== undefined) return cache;
  try {
    const raw = fs.readFileSync(path.join(process.cwd(), 'public', 'data', 'momentum_board.json'), 'utf8');
    const data = JSON.parse(raw) as MomentumPayload;
    cache = data.schedule_difficulty
      ? { block: data.schedule_difficulty, methods: data.methods.schedule_difficulty }
      : null;
  } catch {
    cache = null;
  }
  return cache;
}
