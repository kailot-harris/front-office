/**
 * Build-time loaders for the rotation analysis files (NBA_analytics#294).
 * Server only: reads web/public/data/rotations/*.json with fs. A missing file
 * is normal until a team's first build publishes, so it returns null instead of throwing;
 * pages then render their shell with ROTATION_DATA_MISSING_MESSAGE.
 */
import { promises as fs } from 'fs';
import path from 'path';
import type {
  RotationCardsFile,
  RotationEstimatesFile,
  RotationIndex,
  RotationLeagueEstimatesFile,
  RotationMapFile,
} from '@/lib/types';
import { ROTATION_PILOT_TEAM_SLUGS_FALLBACK, rotationTeamSlug } from '@/lib/rotationsConfig';

export const rotationsDataDir = (): string =>
  path.join(process.cwd(), 'public', 'data', 'rotations');

async function readJsonOrNull<T>(filePath: string): Promise<T | null> {
  let raw: string;
  try {
    raw = await fs.readFile(filePath, 'utf8');
  } catch (err) {
    if ((err as NodeJS.ErrnoException).code === 'ENOENT') return null;
    throw err;
  }
  try {
    return JSON.parse(raw) as T;
  } catch (err) {
    console.error(`Failed to parse ${filePath}:`, err);
    return null;
  }
}

/** rotations/index.json, or null when it has not been published. */
export function readRotationIndex(dataDir: string = rotationsDataDir()): Promise<RotationIndex | null> {
  return readJsonOrNull<RotationIndex>(path.join(dataDir, 'index.json'));
}

/** rotations/league_estimates.json, or null when it has not been published. */
export function readRotationLeagueEstimates(
  dataDir: string = rotationsDataDir(),
): Promise<RotationLeagueEstimatesFile | null> {
  return readJsonOrNull<RotationLeagueEstimatesFile>(path.join(dataDir, 'league_estimates.json'));
}

/** rotations/<slug>_cards.json for one team only, or null when it has not been published. */
export function readRotationCards(
  slug: string,
  dataDir: string = rotationsDataDir(),
): Promise<RotationCardsFile | null> {
  if (!/^[a-z]{2,4}$/.test(slug)) return Promise.resolve(null);
  return readJsonOrNull<RotationCardsFile>(path.join(dataDir, `${slug}_cards.json`));
}

/** rotations/<slug>_estimates.json for one team only, or null when it has not been published. */
export function readRotationEstimates(
  slug: string,
  dataDir: string = rotationsDataDir(),
): Promise<RotationEstimatesFile | null> {
  if (!/^[a-z]{2,4}$/.test(slug)) return Promise.resolve(null);
  return readJsonOrNull<RotationEstimatesFile>(path.join(dataDir, `${slug}_estimates.json`));
}

/** rotations/<slug>_map.json for one team only, or null when it has not been published. */
export function readRotationMap(
  slug: string,
  dataDir: string = rotationsDataDir(),
): Promise<RotationMapFile | null> {
  if (!/^[a-z]{2,4}$/.test(slug)) return Promise.resolve(null);
  return readJsonOrNull<RotationMapFile>(path.join(dataDir, `${slug}_map.json`));
}

/**
 * Lower-case slugs of the teams with live rotation pages (`pilot_active` in
 * index.json, a name kept from the pilot): from index.json when present, else
 * the fallback.
 */
export function pilotSlugsFromIndex(index: RotationIndex | null): string[] {
  if (!index) return [...ROTATION_PILOT_TEAM_SLUGS_FALLBACK];
  return index.teams.filter((t) => t.pilot_active).map((t) => rotationTeamSlug(t.team));
}

export async function getRotationPilotSlugs(dataDir: string = rotationsDataDir()): Promise<string[]> {
  return pilotSlugsFromIndex(await readRotationIndex(dataDir));
}
