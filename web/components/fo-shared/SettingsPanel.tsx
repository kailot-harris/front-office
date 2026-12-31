'use client';

/**
 * The gear button and the settings panel (NBA_analytics#644): one place for the choices this
 * browser remembers. SiteSearchHeader puts the gear next to the search on every sport page.
 *
 * - Every control reads and writes through the settings store, window.foSettings
 *   (assets/fo-settings.js); followed teams go through myTeams.ts. No storage access here.
 * - Until the store has loaded the gear is hidden but keeps its space, so nothing moves.
 * - The panel is a modal dialog drawn outside the header: focus moves in, Tab stays in,
 *   Escape closes it and focus returns to the gear. The page keeps its scrollbar.
 * - Later settings get a row here only when they work; there are no disabled rows.
 *
 * KEEP IN STEP with assets/fo-settings-panel.js, the landing and guide pages' plain-JS twin
 * (same rows, words and classes). SETTINGS_CSS must equal the block between the settings-panel
 * markers in assets/site-header.css; tools/check_site_header_drift.mjs checks that.
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import React, { useCallback, useEffect, useId, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { loadTeamsIndex, type FollowedTeam, type FoSport } from './myTeams';
import type { FoSettingValues } from './settingsKeys';
import { useFoSetting } from './useFoSetting';
import { useMyTeams } from './useMyTeams';

const SETTINGS_CSS = `
.fo-set-gear{display:inline-flex;align-items:center;justify-content:center;flex:none;box-sizing:border-box;width:44px;height:44px;
  padding:0;border:1px solid var(--fo-border);border-radius:var(--fo-radius);background:var(--fo-surface-raised);
  color:var(--fo-text-muted);cursor:pointer}
.fo-set-gear[hidden]{display:inline-flex;visibility:hidden}
.fo-set-gear:hover{color:var(--fo-text);border-color:var(--fo-text-muted)}
.fo-set-gear svg{width:1.25rem;height:1.25rem;flex:none}
.fo-set-gear:focus-visible,.fo-set-panel :focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-accent);outline-offset:2px}
.fo-set-backdrop{position:fixed;inset:0;z-index:60}
.fo-set-backdrop,.fo-set-panel::backdrop{background:color-mix(in oklab,var(--fo-surface) 45%,transparent)}
.fo-set-panel{position:fixed;z-index:61;inset:var(--fo-space-4) var(--fo-space-4) auto auto;box-sizing:border-box;
  width:min(26rem,calc(100vw - 2rem));height:auto;max-width:none;max-height:calc(100dvh - 2rem);margin:0;overflow-y:auto;
  overscroll-behavior:contain;padding:0 var(--fo-space-4) var(--fo-space-4);background:var(--fo-surface-raised);color:var(--fo-text);
  border:1px solid var(--fo-border-strong);border-radius:var(--fo-radius-lg);
  font-family:var(--fo-font-sans);font-size:var(--fo-text-sm);line-height:1.5;text-align:left}
.fo-set-panel:focus{outline:none}
.fo-set-head{position:sticky;top:0;z-index:1;display:flex;align-items:center;justify-content:space-between;
  padding:var(--fo-space-3) 0 var(--fo-space-2);background:var(--fo-surface-raised)}
.fo-set-panel h2,.fo-set-panel h3,.fo-set-panel h4{margin:0;font-family:var(--fo-font-sans);color:var(--fo-text);letter-spacing:normal}
.fo-set-panel h2{font-size:var(--fo-text-lg);font-weight:var(--fo-weight-bold)}
.fo-set-panel h3{margin-top:var(--fo-space-3);padding-top:var(--fo-space-3);border-top:1px solid var(--fo-border);
  font-size:var(--fo-text-base);font-weight:var(--fo-weight-bold)}
.fo-set-panel h4,.fo-set-panel legend,.fo-set-temp label{padding:0;font-size:var(--fo-text-sm);font-weight:var(--fo-weight-medium)}
.fo-set-panel fieldset{min-width:0;margin:var(--fo-space-3) 0 0;padding:0;border:0}
.fo-set-panel p{margin:var(--fo-space-1) 0 0;color:var(--fo-text-muted)}
.fo-set-opts{display:grid;grid-template-columns:repeat(auto-fill,minmax(6.5rem,1fr));gap:var(--fo-space-2);margin-top:var(--fo-space-1)}
.fo-set-opts[data-cols="2"]{grid-template-columns:repeat(2,minmax(0,1fr))}
.fo-set-opt{display:flex;align-items:center;gap:var(--fo-space-2);box-sizing:border-box;min-height:44px;
  padding:0 var(--fo-space-2);border:1px solid var(--fo-border);border-radius:var(--fo-radius);background:var(--fo-surface);
  color:var(--fo-text);cursor:pointer}
.fo-set-opt:hover{border-color:var(--fo-text-muted)}
.fo-set-opt:has(input:checked){border-color:var(--fo-accent)}
.fo-set-opt input{flex:none;width:1rem;height:1rem;margin:0;accent-color:var(--fo-accent)}
.fo-set-name{min-width:0;overflow-wrap:anywhere}
.fo-set-swatch{flex:none;width:1.25rem;height:1.25rem;margin-left:auto;box-sizing:border-box;border:1px solid var(--fo-border-strong);
  border-radius:var(--fo-radius-sm);background:linear-gradient(135deg,var(--fo-surface) 0 50%,var(--fo-accent) 50% 100%)}
.fo-set-temp{margin-top:var(--fo-space-3)}
.fo-set-row{display:flex;align-items:center;gap:var(--fo-space-2)}
.fo-set-row input{flex:1;min-width:0;height:44px;margin:0;accent-color:var(--fo-accent)}
.fo-set-kelvin{min-width:4em;text-align:right;font-variant-numeric:tabular-nums}
.fo-set-btn{box-sizing:border-box;min-width:44px;min-height:44px;padding:0 var(--fo-space-3);border:1px solid var(--fo-border-strong);
  border-radius:var(--fo-radius);background:var(--fo-surface);color:var(--fo-text);font:inherit;cursor:pointer}
.fo-set-btn:hover{border-color:var(--fo-text)}
.fo-set-teams{margin-top:var(--fo-space-3)}
.fo-set-teams .fo-set-row p{flex:1;margin:0}
.fo-set-teams ul{list-style:none;margin:var(--fo-space-2) 0 0;padding:0}
.fo-set-teams li{display:flex;align-items:center;justify-content:space-between;gap:var(--fo-space-2);margin:0;
  padding:var(--fo-space-1) 0;border-top:1px solid var(--fo-border)}
.fo-set-foot{margin-top:var(--fo-space-4);padding-top:var(--fo-space-3);border-top:1px solid var(--fo-border)}
.fo-set-foot .fo-set-row{flex-wrap:wrap;margin-top:var(--fo-space-2)}
@media (max-width:640px){
  .fo-set-panel{inset:0;width:100vw;height:100dvh;max-height:none;border:0;border-radius:0}
  .fo-set-opt{gap:var(--fo-space-1);padding:0 var(--fo-space-1)}
}
`;

type SettingsStore = NonNullable<Window['foSettings']>;

interface Option<T extends string> {
  value: T;
  name: string;
}

const MODES: Option<FoSettingValues['fo-mode']>[] = [
  { value: 'light', name: 'Light' },
  { value: 'dark', name: 'Dark' },
  { value: '', name: 'System' },
];
const STYLES: Option<FoSettingValues['fo-theme']>[] = [
  { value: 'marquee', name: 'Marquee' },
  { value: 'vermilion', name: 'Vermilion' },
  { value: 'terracotta', name: 'Terracotta' },
  { value: 'amberpress', name: 'Amber Press' },
  { value: 'verdant', name: 'Verdant' },
  { value: 'lantern', name: 'Lantern' },
  { value: 'current', name: 'Teal Current' },
];
const MOTIONS: Option<FoSettingValues['fo-motion']>[] = [
  { value: '', name: 'On' },
  { value: 'off', name: 'Off' },
];
const ICONS: Option<'' | '2' | 'off'>[] = [
  { value: '', name: 'Set 1' },
  { value: '2', name: 'Set 2' },
  { value: 'off', name: 'Off' },
];
const SCORE_VIEWS: Option<FoSettingValues['fo:score-view']>[] = [
  { value: 'raw', name: 'Raw' },
  { value: 'percentile', name: 'Percentile' },
  { value: 'z', name: 'Z-score' },
];

const NEUTRAL_KELVIN = 6500;
const kelvinText = (k: number) =>
  `${k} kelvin, ${k === NEUTRAL_KELVIN ? 'neutral' : k < NEUTRAL_KELVIN ? 'warmer' : 'cooler'}`;

function GearIcon(): JSX.Element {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="3" />
      <path d="M12 2v3M12 19v3M2 12h3M19 12h3M4.9 4.9l2.2 2.2M16.9 16.9l2.2 2.2M4.9 19.1l2.2-2.2M16.9 7.1l2.2-2.2" />
      <circle cx="12" cy="12" r="7" />
    </svg>
  );
}

function Choice<T extends string>({ legend, options, value, onPick, cols = 3, swatchMode }: {
  legend: string;
  options: Option<T>[];
  value: T;
  onPick: (value: T) => void;
  cols?: 2 | 3;
  /** Set for the styles: draws each option's colors, in this light or dark mode. */
  swatchMode?: FoSettingValues['fo-mode'];
}): JSX.Element {
  const name = useId();
  return (
    <fieldset>
      <legend>{legend}</legend>
      <div className="fo-set-opts" data-cols={cols}>
        {options.map((o) => (
          <label key={o.value} className="fo-set-opt">
            <input type="radio" name={name} value={o.value} checked={o.value === value} onChange={() => onPick(o.value)} />
            <span className="fo-set-name">{o.name}</span>
            {swatchMode !== undefined && (
              <span className="fo-set-swatch" data-theme={o.value} data-mode={swatchMode || undefined} aria-hidden="true" />
            )}
          </label>
        ))}
      </div>
    </fieldset>
  );
}

function Teams({ siteBase }: { siteBase: string }): JSX.Element {
  const { teams, unfollow } = useMyTeams();
  const [managing, setManaging] = useState(false);
  const [names, setNames] = useState<Record<string, string>>({});
  const listId = useId();
  const listRef = useRef<HTMLUListElement>(null);
  const summaryRef = useRef<HTMLParagraphElement>(null);
  /** Row whose team was just removed: focus goes to the row now in its place. */
  const removedRow = useRef<number | null>(null);
  const showList = managing && teams.length > 0;
  const sports = Array.from(new Set(teams.map((t) => t.sport))).sort().join(',');

  useEffect(() => {
    if (!showList) return;
    let live = true;
    for (const sport of sports.split(',') as FoSport[]) {
      void loadTeamsIndex(sport, siteBase).then((rows) => {
        if (live) setNames((old) => ({ ...old, ...Object.fromEntries(rows.map((r) => [`${sport}:${r.team}`, r.name])) }));
      });
    }
    return () => { live = false; };
  }, [showList, sports, siteBase]);

  useEffect(() => {
    if (removedRow.current === null) return;
    const buttons = listRef.current?.querySelectorAll('button') ?? [];
    const next = buttons[Math.min(removedRow.current, buttons.length - 1)] ?? summaryRef.current;
    removedRow.current = null;
    next?.focus();
  }, [teams]);

  const nameOf = (t: FollowedTeam) => names[`${t.sport}:${t.team}`] ?? t.team;
  return (
    <div className="fo-set-teams">
      <h4>My teams</h4>
      <div className="fo-set-row">
        <p ref={summaryRef} tabIndex={-1}>
          {teams.length === 0 ? 'You are not following any teams.' : `You follow ${teams.length} team${teams.length === 1 ? '' : 's'}.`}
        </p>
        {teams.length > 0 && (
          <button type="button" className="fo-set-btn" aria-expanded={showList} aria-controls={showList ? listId : undefined} onClick={() => setManaging(!managing)}>
            Manage
          </button>
        )}
      </div>
      {showList && (
        <ul id={listId} ref={listRef}>
          {teams.map((t, i) => (
            <li key={`${t.sport}:${t.team}`}>
              <span>{`${nameOf(t)} (${t.sport.toUpperCase()})`}</span>
              <button
                type="button"
                className="fo-set-btn"
                aria-label={`Stop following ${nameOf(t)} (${t.sport.toUpperCase()})`}
                onClick={() => {
                  removedRow.current = i;
                  unfollow(t.sport, t.team);
                }}
              >
                Remove
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

/** Reset in two questions: the settings first, then (only if there are any) the followed teams. */
function Reset({ store }: { store: SettingsStore }): JSX.Element {
  const { teams, setTeams } = useMyTeams();
  const [step, setStep] = useState<'start' | 'settings' | 'teams'>('start');
  const [status, setStatus] = useState('');
  const questionId = useId();
  const resetRef = useRef<HTMLButtonElement>(null);
  const safeRef = useRef<HTMLButtonElement>(null);
  const moved = useRef(false);

  // Each step swaps the buttons, so focus moves to the one that changes nothing.
  useEffect(() => {
    if (!moved.current) return;
    (step === 'start' ? resetRef : safeRef).current?.focus();
  }, [step]);

  const go = (next: typeof step, message = '') => {
    moved.current = true;
    setStep(next);
    setStatus(message);
  };
  return (
    <>
      {step === 'start' && (
        <div className="fo-set-row">
          <button ref={resetRef} type="button" className="fo-set-btn" onClick={() => go('settings')}>Reset everything</button>
        </div>
      )}
      {step === 'settings' && (
        <>
          <p id={questionId}>Put every setting back to its default?</p>
          <div className="fo-set-row">
            <button
              type="button"
              className="fo-set-btn"
              onClick={() => {
                store.reset();
                if (teams.length > 0) go('teams', 'Settings reset.');
                else go('start', 'Settings reset.');
              }}
            >
              Reset settings
            </button>
            <button ref={safeRef} type="button" className="fo-set-btn" aria-describedby={questionId} onClick={() => go('start')}>Cancel</button>
          </div>
        </>
      )}
      {step === 'teams' && (
        <>
          <p id={questionId}>{`Also stop following your ${teams.length === 1 ? 'team' : `${teams.length} teams`}?`}</p>
          <div className="fo-set-row">
            <button
              type="button"
              className="fo-set-btn"
              onClick={() => {
                setTeams([]);
                go('start', 'Settings reset. You no longer follow any teams.');
              }}
            >
              Stop following all
            </button>
            <button key="keep" ref={safeRef} type="button" className="fo-set-btn" aria-describedby={questionId} onClick={() => go('start', 'Settings reset. Your teams are kept.')}>
              Keep my teams
            </button>
          </div>
        </>
      )}
      <p role="status">{status}</p>
    </>
  );
}

function Panel({ id, siteBase, store, onClose }: {
  id: string;
  siteBase: string;
  store: SettingsStore;
  onClose: () => void;
}): JSX.Element {
  const mode = useFoSetting('fo-mode');
  const theme = useFoSetting('fo-theme');
  const motion = useFoSetting('fo-motion');
  const icons = useFoSetting('fo-icons');
  const kelvin = useFoSetting('fo-temp');
  const scoreView = useFoSetting('fo:score-view');
  const titleId = useId();
  const tempId = useId();
  const panelRef = useRef<HTMLDivElement>(null);
  const closeRef = useRef<HTMLButtonElement>(null);

  useEffect(() => closeRef.current?.focus(), []);

  const onKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      onClose();
      return;
    }
    if (e.key !== 'Tab' || !panelRef.current) return;
    // The panel's first and last stops are always buttons, so buttons are enough here.
    const buttons = panelRef.current.querySelectorAll('button');
    const first = buttons[0];
    const last = buttons[buttons.length - 1];
    const at = document.activeElement;
    if (e.shiftKey && (at === first || at === panelRef.current)) {
      e.preventDefault();
      last.focus();
    } else if (!e.shiftKey && at === last) {
      e.preventDefault();
      first.focus();
    }
  };

  return (
    <>
      <div className="fo-set-backdrop" data-testid="settings-backdrop" onClick={onClose} />
      <div ref={panelRef} id={id} className="fo-set-panel" role="dialog" aria-modal="true" aria-labelledby={titleId} tabIndex={-1} onKeyDown={onKeyDown}>
        <div className="fo-set-head">
          <h2 id={titleId}>Settings</h2>
          <button ref={closeRef} type="button" className="fo-set-btn" onClick={onClose}>Close</button>
        </div>
        <h3>Appearance</h3>
        <Choice legend="Mode" options={MODES} value={mode} onPick={(v) => store.set('fo-mode', v)} />
        <Choice legend="Style" options={STYLES} value={theme} onPick={(v) => store.set('fo-theme', v)} cols={2} swatchMode={mode} />
        <Choice legend="Motion" options={MOTIONS} value={motion} onPick={(v) => store.set('fo-motion', v)} />
        <Choice legend="Icons" options={ICONS} value={icons === 'on' ? '' : icons} onPick={(v) => store.set('fo-icons', v)} />
        <div className="fo-set-temp">
          <label htmlFor={tempId}>Color temperature</label>
          <div className="fo-set-row">
            <input
              id={tempId}
              type="range"
              min={1000}
              max={10000}
              step={50}
              value={kelvin}
              aria-valuetext={kelvinText(kelvin)}
              onChange={(e) => store.set('fo-temp', Number(e.target.value))}
            />
            <span className="fo-set-kelvin" aria-hidden="true">{`${kelvin}K`}</span>
            <button type="button" className="fo-set-btn" aria-label="Reset color temperature" onClick={() => store.set('fo-temp', NEUTRAL_KELVIN)}>Reset</button>
          </div>
        </div>
        <h3>Behavior</h3>
        <Choice legend="Score view" options={SCORE_VIEWS} value={scoreView} onPick={(v) => store.set('fo:score-view', v)} />
        <Teams siteBase={siteBase} />
        <div className="fo-set-foot">
          <p>Saved in this browser only. No account.</p>
          <Reset store={store} />
        </div>
      </div>
    </>
  );
}

export interface SettingsButtonProps {
  /** Site root without the sport: process.env.PAGES_BASE_PATH ?? ''. Used to load team names. */
  siteBase?: string;
}

export function SettingsButton({ siteBase = '' }: SettingsButtonProps): JSX.Element {
  const [store, setStore] = useState<SettingsStore | null>(null);
  const [open, setOpen] = useState(false);
  const gearRef = useRef<HTMLButtonElement>(null);
  const panelId = useId();

  // The store announces itself when it loads, which can be after this page starts.
  useEffect(() => {
    const look = () => setStore(window.foSettings ?? null);
    look();
    window.addEventListener('fo-settings-change', look);
    return () => window.removeEventListener('fo-settings-change', look);
  }, []);

  const close = useCallback(() => {
    setOpen(false);
    gearRef.current?.focus();
  }, []);

  return (
    <>
      <style dangerouslySetInnerHTML={{ __html: SETTINGS_CSS }} />
      <button
        ref={gearRef}
        type="button"
        className="fo-set-gear"
        aria-label="Settings"
        aria-haspopup="dialog"
        aria-expanded={open}
        aria-controls={open ? panelId : undefined}
        hidden={!store}
        onClick={() => setOpen(true)}
      >
        <GearIcon />
      </button>
      {open && store && createPortal(<Panel id={panelId} siteBase={siteBase} store={store} onClose={close} />, document.body)}
    </>
  );
}
