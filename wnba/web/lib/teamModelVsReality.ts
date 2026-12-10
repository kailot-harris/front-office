/**
 * Build-time reader for the team page "Model vs reality" section (front-office#300, SB-7).
 * Every figure comes from the shared ledgerStats.ts; this only loads the WNBA ledger.
 * A missing or unreadable ledger, or a team under MODEL_VS_REALITY_MIN_GAMES finished
 * games, gives null and the section is left out.
 */
import fs from 'fs';
import path from 'path';
import {
  LEDGER_FILE,
  modelVsReality,
  type ForecastLedger,
  type ModelVsReality,
} from '@/components/fo-shared/ledgerStats';
import { gamePanelHref } from '@/components/gameDetail/gameContext';

export function readForecastLedger(dataDir = path.join(process.cwd(), 'public', 'data')): ForecastLedger | null {
  const p = path.join(dataDir, LEDGER_FILE);
  if (!fs.existsSync(p)) return null;
  try {
    const ledger = JSON.parse(fs.readFileSync(p, 'utf-8')) as ForecastLedger;
    return Array.isArray(ledger?.rows) ? ledger : null;
  } catch {
    return null;
  }
}

export function teamModelVsReality(team: string, ledger: ForecastLedger | null = readForecastLedger()): ModelVsReality | null {
  return ledger ? modelVsReality(ledger, team.toUpperCase()) : null;
}

/** The game's panel on the Matchups page, the same link the team schedule uses. */
export const ledgerGameHref = (gameId: string): string => gamePanelHref(gameId);
