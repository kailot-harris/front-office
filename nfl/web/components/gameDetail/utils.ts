/** Shared helpers and types for the NFL game detail content. */
import type { GameDetailEnvelope, NflEfficiencyFactorItem, NflGameDetailPayload } from '@/lib/gameDetailTypes';

export type DetailTab = 'overview' | 'comparison' | 'box_score' | 'flow' | 'attribution';

export type SortDirection = 'asc' | 'desc';

export function isFiniteNum(value: unknown): value is number {
  return typeof value === 'number' && Number.isFinite(value);
}

export function unwrapEnvelope(raw: unknown): NflGameDetailPayload | null {
  if (raw && typeof raw === 'object' && 'data' in raw) {
    const candidate = (raw as GameDetailEnvelope).data;
    if (candidate && typeof candidate === 'object' && 'game_id' in candidate) {
      return candidate;
    }
  }
  if (raw && typeof raw === 'object' && 'game_id' in raw) {
    return raw as NflGameDetailPayload;
  }
  return null;
}

export function formatFactorValue(val: number | null | undefined, unit: NflEfficiencyFactorItem['unit']): string {
  if (!isFiniteNum(val)) return '—';
  if (unit === 'pct') return `${val.toFixed(1)}%`;
  if (unit === 'yards') return `${val.toFixed(1)} yds`;
  return `${val > 0 ? '+' : ''}${val.toFixed(2)}`;
}

export function getFactorAdvantage(item: NflEfficiencyFactorItem): 'away' | 'home' | 'even' {
  if (!isFiniteNum(item.away_value) || !isFiniteNum(item.home_value)) return 'even';
  if (item.away_value === item.home_value) return 'even';
  const awayHigher = item.away_value > item.home_value;
  if (item.higher_is_better) {
    return awayHigher ? 'away' : 'home';
  }
  return awayHigher ? 'home' : 'away';
}

/**
 * True when the URL asks for the Game flow tab (?section=flow). Removes the param so it
 * applies only to the game the link opened.
 */
export function consumeFlowSectionParam(): boolean {
  if (typeof window === 'undefined') return false;
  const url = new URL(window.location.href);
  if (url.searchParams.get('section') !== 'flow') return false;
  url.searchParams.delete('section');
  window.history.replaceState(window.history.state, '', url.toString());
  return true;
}
