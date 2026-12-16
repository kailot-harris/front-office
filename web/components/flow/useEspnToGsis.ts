'use client';

/**
 * Loads live_season_lines.json once per page load (the player panel reads the same file, so the
 * browser serves it from cache when the panel opens) and turns it into the ESPN -> GSIS map.
 * Null while loading or when the file is unavailable; callers then render names as plain text.
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import { espnToGsisFromSeasonLines, type EspnToGsis } from '@/lib/flow/espnToGsis';

let pending: Promise<EspnToGsis | null> | null = null;

function load(): Promise<EspnToGsis | null> {
  if (!pending) {
    pending = fetch(`${BASE_PATH}/data/live_season_lines.json`)
      .then((res) => (res.ok ? res.json() : null))
      .then((raw) => (raw ? espnToGsisFromSeasonLines(raw) : null))
      .catch(() => null);
    // A failed load is not kept, so the next tab open tries again.
    pending.then((m) => {
      if (m === null) pending = null;
    });
  }
  return pending;
}

/** Test hook: forget the loaded map. */
export function clearEspnToGsisCache(): void {
  pending = null;
}

export function useEspnToGsis(): EspnToGsis | null {
  const [map, setMap] = useState<EspnToGsis | null>(null);
  useEffect(() => {
    let cancelled = false;
    load().then((m) => {
      if (!cancelled) setMap(m);
    });
    return () => {
      cancelled = true;
    };
  }, []);
  return map;
}
