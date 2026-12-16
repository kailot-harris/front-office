'use client';

/**
 * The one cached load of player_names.json (NFL_analytics#433). Every component that needs a
 * full name or an id crosswalk reads it through this hook, so the file is fetched once per page
 * load. Null while loading or when the file is unavailable; callers then show the name the data
 * already carries, and link nothing.
 */
import { useEffect, useState } from 'react';
import { BASE_PATH } from '@/lib/basePath';
import { playerNamesFromJson, type PlayerNames } from '@/lib/playerNames';

let pending: Promise<PlayerNames | null> | null = null;

function load(): Promise<PlayerNames | null> {
  if (!pending) {
    pending = fetch(`${BASE_PATH}/data/player_names.json`)
      .then((res) => (res.ok ? res.json() : null))
      .then((raw) => (raw ? playerNamesFromJson(raw) : null))
      .catch(() => null);
    // A failed load is not kept, so the next use tries again.
    pending.then((t) => {
      if (t === null) pending = null;
    });
  }
  return pending;
}

/** Test hook: forget the loaded table. */
export function clearPlayerNamesCache(): void {
  pending = null;
}

export function usePlayerNames(): PlayerNames | null {
  const [table, setTable] = useState<PlayerNames | null>(null);
  useEffect(() => {
    let cancelled = false;
    load().then((t) => {
      if (!cancelled) setTable(t);
    });
    return () => {
      cancelled = true;
    };
  }, []);
  return table;
}
