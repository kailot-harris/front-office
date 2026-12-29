'use client';

/**
 * useFoSetting(key): the visitor's current choice for one setting (NBA_analytics#643).
 *
 *   const density = useFoSetting('fo-density'); // '' or 'compact'
 *
 * Reads through window.foSettings (assets/fo-settings.js) and re-renders on its
 * `fo-settings-change` event, which covers this tab and other tabs. To change a setting call
 * window.foSettings?.set(key, value). The server render and the first client render see the
 * default, so the static export hydrates without a mismatch; the stored choice follows at once.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import { useSyncExternalStore } from 'react';
import { SETTINGS_KEYS, type FoSettingKey, type FoSettingValues } from './settingsKeys';

const EVENT = 'fo-settings-change';

function subscribe(onChange: () => void): () => void {
  window.addEventListener(EVENT, onChange);
  return () => window.removeEventListener(EVENT, onChange);
}

export function useFoSetting<K extends FoSettingKey>(key: K): FoSettingValues[K] {
  const fallback = () => SETTINGS_KEYS[key].default as FoSettingValues[K];
  return useSyncExternalStore(subscribe, () => window.foSettings?.get(key) ?? fallback(), fallback);
}

export default useFoSetting;
