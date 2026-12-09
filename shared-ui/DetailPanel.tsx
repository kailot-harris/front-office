'use client';
/**
 * Shared game/player detail panel (front-office spec 2026-12-08, decisions 6, 7, 9 and 17).
 *
 * - Desktop (>= 768px): a 480px panel that slides in from the right; the page stays
 *   visible behind it. An expand button widens it to min(1400px, 88vw) for a landscape
 *   view (presentations, big screens); the choice is remembered in localStorage
 *   ('fo-detail-wide') so every game and player opens at the same width.
 * - Mobile: a full-height sheet that slides up from the bottom. It is already full width,
 *   so the expand button is hidden there and the stored choice has no effect.
 * - Focus is trapped while open and returns to the element that opened it.
 * - Esc, the close button, a click on the page behind it, or the browser back button
 *   close it. The open state lives in the URL query (?game=<id> or ?player=<id>), pushed
 *   to history so links can be shared; useDetailQuery() below owns that state and works
 *   with the static export (it parses window.location on the client).
 *
 * Styles use only the --fo-* design tokens, in a scoped <style> block, so the file
 * works the same in all four sport apps whatever their Tailwind content globs are.
 *
 * SYNCED FILE: source front-office/fo-shared-ui/, copied by
 * front-office/scripts/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 */
import { useCallback, useEffect, useRef, useState, type ReactNode } from 'react';

/** What the panel shows; mirrors the URL query (?game=<id> or ?player=<id>). */
export type DetailTarget =
  | { kind: 'game'; id: string }
  | { kind: 'player'; id: string };

export type DetailKind = DetailTarget['kind'];

export interface DetailPanelProps {
  /** null means closed. */
  target: DetailTarget | null;
  /** Called on Esc, the close button, a click outside or browser back; must remove the query. */
  onClose: () => void;
  /** Accessible name for the dialog, and the visible heading. */
  title: string;
  /** Optional line under the title (date, team, status). */
  subtitle?: ReactNode;
  /** Element to focus on close. Defaults to whatever had focus when the panel opened. */
  returnFocusTo?: HTMLElement | null;
  children?: ReactNode;
}

const FOCUSABLE = [
  'a[href]',
  'button:not([disabled])',
  'input:not([disabled]):not([type="hidden"])',
  'select:not([disabled])',
  'textarea:not([disabled])',
  '[tabindex]:not([tabindex="-1"])',
].join(', ');

function focusables(root: HTMLElement): HTMLElement[] {
  return Array.from(root.querySelectorAll<HTMLElement>(FOCUSABLE)).filter((el) => {
    if (el.closest('[hidden], [inert]')) return false;
    const s = window.getComputedStyle(el);
    return s.display !== 'none' && s.visibility !== 'hidden';
  });
}

const PANEL_CSS = `
.fo-detail-backdrop{position:fixed;inset:0;z-index:60;background:rgba(0,0,0,.45)}
.fo-detail-panel{position:fixed;z-index:61;display:flex;flex-direction:column;
  background:var(--fo-surface-raised);color:var(--fo-text);border:1px solid var(--fo-border);
  font-family:var(--fo-font-sans);box-shadow:0 10px 40px rgba(0,0,0,.45);outline:none;
  left:0;right:0;bottom:0;top:0;border-radius:0;animation:fo-detail-up .2s ease-out}
.fo-detail-head{display:flex;align-items:flex-start;gap:var(--fo-space-3);
  padding:var(--fo-space-4);border-bottom:1px solid var(--fo-border)}
.fo-detail-title{margin:0;font-size:var(--fo-text-lg);font-weight:var(--fo-weight-bold);line-height:1.25}
.fo-detail-sub{margin-top:var(--fo-space-1);font-size:var(--fo-text-sm);color:var(--fo-text-muted)}
.fo-detail-actions{margin-left:auto;flex:none;display:flex;gap:var(--fo-space-2)}
.fo-detail-close{flex:none;min-width:44px;min-height:44px;display:inline-flex;
  align-items:center;justify-content:center;border-radius:var(--fo-radius);border:1px solid var(--fo-border);
  background:transparent;color:var(--fo-text);cursor:pointer;font-size:var(--fo-text-xl);line-height:1}
.fo-detail-close:focus-visible,.fo-detail-expand:focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-accent);outline-offset:2px}
.fo-detail-expand{display:none;flex:none;min-width:44px;min-height:44px;align-items:center;justify-content:center;
  border-radius:var(--fo-radius);border:1px solid var(--fo-border);background:transparent;color:var(--fo-text);cursor:pointer}
.fo-detail-expand svg{width:18px;height:18px}
.fo-detail-body{flex:1;overflow-y:auto;overscroll-behavior:contain;padding:var(--fo-space-4)}
@media (min-width:768px){
  .fo-detail-panel{left:auto;width:480px;max-width:100vw;border-radius:0;border-width:0 0 0 1px;
    animation:fo-detail-in .2s ease-out;transition:width .2s ease-out}
  .fo-detail-panel[data-wide="true"]{width:min(1400px,88vw)}
  .fo-detail-expand{display:inline-flex}
  .fo-detail-backdrop{background:rgba(0,0,0,.25)}
}
@keyframes fo-detail-in{from{transform:translateX(100%)}to{transform:none}}
@keyframes fo-detail-up{from{transform:translateY(100%)}to{transform:none}}
@media (prefers-reduced-motion:reduce){.fo-detail-panel{animation:none;transition:none}}
`;

const WIDE_KEY = 'fo-detail-wide';

function readWide(): boolean {
  try {
    return window.localStorage.getItem(WIDE_KEY) === '1';
  } catch {
    return false;
  }
}

function writeWide(wide: boolean): void {
  try {
    if (wide) window.localStorage.setItem(WIDE_KEY, '1');
    else window.localStorage.removeItem(WIDE_KEY);
  } catch {
    // Storage can be unavailable (private mode, file previews); the toggle still works for this page.
  }
}

/** The panel chrome. Renders nothing when target is null. */
export function DetailPanel({
  target,
  onClose,
  title,
  subtitle,
  returnFocusTo,
  children,
}: DetailPanelProps): JSX.Element | null {
  const panelRef = useRef<HTMLDivElement | null>(null);
  const closeRef = useRef<HTMLButtonElement | null>(null);
  const openerRef = useRef<HTMLElement | null>(null);
  const isOpen = target !== null;
  const titleId = 'fo-detail-panel-title';
  const [wide, setWide] = useState(false);

  // Read the remembered width once on the client (the static export renders narrow).
  useEffect(() => {
    setWide(readWide());
  }, []);

  const toggleWide = useCallback(() => {
    setWide((w) => {
      writeWide(!w);
      return !w;
    });
  }, []);

  // Remember the opener and move focus in; give focus back on close.
  useEffect(() => {
    if (!isOpen) return undefined;
    const active = document.activeElement;
    openerRef.current =
      returnFocusTo ?? (active instanceof HTMLElement && active !== document.body ? active : null);
    (closeRef.current ?? panelRef.current)?.focus();
    return () => {
      const back = openerRef.current;
      openerRef.current = null;
      if (back && back.isConnected) back.focus();
    };
    // Re-run only when the panel opens or closes, not when it switches item.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isOpen]);

  // Esc closes; Tab and Shift+Tab stay inside the panel.
  useEffect(() => {
    if (!isOpen) return undefined;
    const onKey = (e: KeyboardEvent) => {
      const el = panelRef.current;
      if (!el) return;
      if (e.key === 'Escape') {
        e.preventDefault();
        e.stopPropagation();
        onClose();
        return;
      }
      if (e.key !== 'Tab') return;
      const items = focusables(el);
      if (items.length === 0) {
        e.preventDefault();
        el.focus();
        return;
      }
      const first = items[0];
      const last = items[items.length - 1];
      const cur = document.activeElement;
      if (e.shiftKey) {
        if (cur === first || cur === el || !el.contains(cur)) {
          e.preventDefault();
          last.focus();
        }
      } else if (cur === last || !el.contains(cur)) {
        e.preventDefault();
        first.focus();
      }
    };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [isOpen, onClose]);

  // The page behind does not scroll while the panel is open.
  useEffect(() => {
    if (!isOpen) return undefined;
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      document.body.style.overflow = prev;
    };
  }, [isOpen]);

  if (!target) return null;
  return (
    <>
      <style dangerouslySetInnerHTML={{ __html: PANEL_CSS }} />
      <div className="fo-detail-backdrop" data-testid="detail-panel-backdrop" aria-hidden="true" onClick={onClose} />
      <div
        ref={panelRef}
        className="fo-detail-panel"
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        data-testid="detail-panel"
        data-detail-kind={target.kind}
        data-detail-id={target.id}
        data-wide={wide ? 'true' : 'false'}
      >
        <div className="fo-detail-head">
          <div>
            <h2 id={titleId} className="fo-detail-title">
              {title}
            </h2>
            {subtitle ? <div className="fo-detail-sub">{subtitle}</div> : null}
          </div>
          <div className="fo-detail-actions">
            <button
              type="button"
              className="fo-detail-expand"
              onClick={toggleWide}
              aria-pressed={wide}
              aria-label={wide ? 'Narrow the panel' : 'Widen the panel'}
              title={wide ? 'Narrow the panel' : 'Widen the panel'}
              data-testid="detail-panel-expand"
            >
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                {wide ? (
                  <path d="M4 14h6v6M20 10h-6V4M14 10l7-7M3 21l7-7" />
                ) : (
                  <path d="M15 3h6v6M9 21H3v-6M21 3l-7 7M3 21l7-7" />
                )}
              </svg>
            </button>
            <button
              ref={closeRef}
              type="button"
              className="fo-detail-close"
              onClick={onClose}
              aria-label="Close details"
              data-testid="detail-panel-close"
            >
              <span aria-hidden="true">×</span>
            </button>
          </div>
        </div>
        <div className="fo-detail-body">{children}</div>
      </div>
    </>
  );
}

function readQuery(): DetailTarget | null {
  if (typeof window === 'undefined') return null;
  const q = new URLSearchParams(window.location.search);
  const game = q.get('game');
  if (game) return { kind: 'game', id: game };
  const player = q.get('player');
  if (player) return { kind: 'player', id: player };
  return null;
}

/**
 * URL-backed panel state. open() pushes ?game=/?player= onto history (dropping the
 * other kind), close() goes back when the panel was opened on this page, else replaces
 * the URL without the query; the back button closes the panel through popstate.
 * Other query params (e.g. ?section=flow, ?season=) are kept as they are.
 */
export function useDetailQuery(): {
  target: DetailTarget | null;
  open: (next: DetailTarget) => void;
  close: () => void;
} {
  const [target, setTarget] = useState<DetailTarget | null>(null);
  const pushedRef = useRef(false);

  useEffect(() => {
    setTarget(readQuery());
    const onPop = () => {
      pushedRef.current = false;
      setTarget(readQuery());
    };
    window.addEventListener('popstate', onPop);
    return () => window.removeEventListener('popstate', onPop);
  }, []);

  const open = useCallback((next: DetailTarget) => {
    const url = new URL(window.location.href);
    url.searchParams.delete('game');
    url.searchParams.delete('player');
    url.searchParams.set(next.kind, next.id);
    // Switching item inside an open panel replaces the entry, so one Back closes it.
    if (pushedRef.current) window.history.replaceState(window.history.state, '', url.toString());
    else window.history.pushState(window.history.state, '', url.toString());
    pushedRef.current = true;
    setTarget(next);
  }, []);

  const close = useCallback(() => {
    if (pushedRef.current) {
      pushedRef.current = false;
      window.history.back();
      return;
    }
    const url = new URL(window.location.href);
    url.searchParams.delete('game');
    url.searchParams.delete('player');
    window.history.replaceState(window.history.state, '', url.toString());
    setTarget(null);
  }, []);

  return { target, open, close };
}

export default DetailPanel;
