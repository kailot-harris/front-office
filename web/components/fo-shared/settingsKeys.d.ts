// Types for settingsKeys.js and for the store, window.foSettings (assets/fo-settings.js).
// Keep in step with the JS files (NBA_analytics#643).

/** What foSettings.get returns for each setting. '' means "not set" (see settingsKeys.js). */
export interface FoSettingValues {
  'fo-theme': 'marquee' | 'vermilion' | 'terracotta' | 'amberpress' | 'verdant' | 'lantern' | 'current';
  'fo-mode': '' | 'light' | 'dark';
  'fo-motion': '' | 'off';
  'fo-icons': '' | 'on' | '2' | 'off';
  'fo-temp': number;
  'fo:score-view': 'raw' | 'percentile' | 'z';
  'fo-text': '' | 's' | 'l';
  'fo-density': '' | 'compact';
  'fo-rg': '' | 'safe';
  'fo-live': '' | 'off';
  'fo-tz': '' | 'et';
  'fo-clock': '' | '24';
  'fo-hide-scores': '' | 'on';
  'fo-revealed': string;
}

export type FoSettingKey = keyof FoSettingValues;

export interface SettingsKeyEntry {
  default: string | number;
  reset: boolean;
  values?: readonly string[];
  min?: number;
  max?: number;
  attr?: string;
  external?: boolean;
}

export declare const SETTINGS_KEYS: Readonly<
  Record<FoSettingKey, SettingsKeyEntry> & Record<string, SettingsKeyEntry>
>;

/** detail of the `fo-settings-change` event on window; key null means any setting may have changed. */
export interface FoSettingsChange {
  key: FoSettingKey | null;
  value: string | number | null;
}

export interface FoSettingsStore {
  get<K extends FoSettingKey>(key: K): FoSettingValues[K];
  /** '', null or the default value itself removes the stored value. Throws on an unknown key or value. */
  set<K extends FoSettingKey>(key: K, value: FoSettingValues[K] | '' | null): void;
  /** Clears the keys marked `reset` in SETTINGS_KEYS, and nothing else. */
  reset(): void;
}

declare global {
  interface Window {
    foSettings?: FoSettingsStore;
  }
}
