/**
 * Build-time reader for the team defensive shot chart files (front-office#337).
 * A missing or unreadable file comes back null; pages show an "unavailable" note.
 */
import fs from 'fs';
import path from 'path';
import type { TeamShotDefenceFile, TeamShotDefenceIndex } from '@/lib/teamShotDefenceTypes';

const dir = (): string => path.join(process.cwd(), 'public', 'data', 'team_shot_defence');

function readOrNull<T>(file: string): T | null {
  const p = path.join(dir(), file);
  if (!fs.existsSync(p)) return null;
  try {
    return JSON.parse(fs.readFileSync(p, 'utf-8')) as T;
  } catch {
    return null;
  }
}

export function readTeamShotDefenceIndex(): TeamShotDefenceIndex | null {
  return readOrNull<TeamShotDefenceIndex>('index.json');
}

export function readTeamShotDefence(team: string): TeamShotDefenceFile | null {
  if (!/^[A-Za-z]{3}$/.test(team)) return null;
  return readOrNull<TeamShotDefenceFile>(`${team.toLowerCase()}.json`);
}

/** Every team file the index lists, keyed by team code. */
export function readAllTeamShotDefence(index: TeamShotDefenceIndex | null): Record<string, TeamShotDefenceFile> {
  const out: Record<string, TeamShotDefenceFile> = {};
  for (const t of index?.teams ?? []) {
    const f = readOrNull<TeamShotDefenceFile>(t.file);
    if (f) out[t.team] = f;
  }
  return out;
}
