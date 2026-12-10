'use client';
/**
 * Percentile and z-score tooltip (ZS-2.1, front-office#382; convention
 * docs/zscore-convention.md 4.2 and 4.4).
 *
 * SYNCED FILE: source front-office/shared-ui/, copied by
 * front-office/tools/sync-fo-shared-ui.mjs. Never edit a sport repo copy.
 *
 * A real <button> opens it on hover, keyboard focus and tap (never hover only); Escape
 * and blur close it, and so does the pointer leaving the button and the tooltip unless the
 * button has focus. The tooltip stays in the DOM (hidden when closed) so the button's
 * aria-describedby always points at it; aria-expanded tells whether it is showing.
 *
 * Lines come from standardScoreLines(), in the order of convention 4.2: value and unit;
 * percentile and peer group with count and season; z with its type in words; sample and
 * minimum; the league line when the position group is the headline; the outlier sentence.
 * Early reads say why they are not ranked yet.
 *
 * Styles use only the --fo-* design tokens, in a scoped <style> block (front-office#370).
 */
import React, { useCallback, useEffect, useId, useRef, useState, type ReactNode } from 'react';
import { standardScoreLines, type StandardScoreData } from './standardScores';

export interface StandardScoreTooltipProps extends StandardScoreData {
  /** Visible content of the button. Default: a small "i" with the text "About this figure". */
  children?: ReactNode;
  /** aria-label for the button, when its content alone is not a good name. */
  triggerLabel?: string;
  /** data-testid prefix; the button is `${testId}-button`, the tooltip `${testId}-tooltip`. */
  testId?: string;
}

export const FO_SS_TOOLTIP_CSS = `
.fo-ss-tip-wrap{position:relative;display:inline-flex;align-items:center}
.fo-ss-tip-button{display:inline-flex;align-items:center;gap:var(--fo-space-2);min-height:24px;margin:0;padding:0 2px;
  border:0;border-radius:var(--fo-radius-sm);background:transparent;color:inherit;font:inherit;
  text-align:inherit;cursor:help}
.fo-ss-tip-button:focus-visible{outline:var(--fo-focus-width,2px) solid var(--fo-focus, var(--fo-accent));outline-offset:2px}
.fo-ss-tip-info{display:inline-flex;align-items:center;justify-content:center;width:1.1em;height:1.1em;
  border:1px solid currentColor;border-radius:var(--fo-radius-pill, 999px);font-size:var(--fo-text-xs);
  color:var(--fo-text-muted)}
.fo-ss-tip{display:block;position:absolute;z-index:40;top:calc(100% + var(--fo-space-1));left:0;min-width:16rem;max-width:22rem;
  margin:0;padding:var(--fo-space-2) var(--fo-space-3);list-style:none;text-align:left;white-space:normal;
  background:var(--fo-surface-raised);color:var(--fo-text);border:1px solid var(--fo-border-strong, var(--fo-border));
  border-radius:var(--fo-radius);box-shadow:var(--fo-shadow, none);
  font-family:var(--fo-font-sans);font-size:var(--fo-text-xs);font-weight:var(--fo-weight-regular,400);line-height:1.4}
.fo-ss-tip[hidden]{display:none}
.fo-ss-tip-line{display:block}
.fo-ss-tip-line+.fo-ss-tip-line{margin-top:var(--fo-space-1)}
.fo-ss-sr{position:absolute;width:1px;height:1px;margin:-1px;padding:0;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap;border:0}
@media print{.fo-ss-tip{display:none}}
@media (forced-colors: active){.fo-ss-tip{border:1px solid CanvasText}}
`;

export function StandardScoreTooltip({ children, triggerLabel, testId = 'standard-score', ...data }: StandardScoreTooltipProps) {
  const [open, setOpen] = useState(false);
  const buttonRef = useRef<HTMLButtonElement>(null);
  const tipId = `fo-ss-tip-${useId().replace(/:/g, '')}`;
  const lines = standardScoreLines(data);

  const close = useCallback(() => setOpen(false), []);

  useEffect(() => {
    if (!open) return undefined;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setOpen(false);
    };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [open]);

  return (
    <>
      <style dangerouslySetInnerHTML={{ __html: FO_SS_TOOLTIP_CSS }} />
      <span
        className="fo-ss-tip-wrap"
        onMouseEnter={() => setOpen(true)}
        onMouseLeave={() => {
          if (typeof document === 'undefined' || document.activeElement !== buttonRef.current) close();
        }}
      >
        <button
          ref={buttonRef}
          type="button"
          className="fo-ss-tip-button"
          aria-label={triggerLabel}
          aria-describedby={tipId}
          aria-expanded={open}
          data-testid={`${testId}-button`}
          onFocus={() => setOpen(true)}
          onBlur={close}
          onClick={() => setOpen(true)}
        >
          {children ?? (
            <>
              <span className="fo-ss-tip-info" aria-hidden="true">i</span>
              <span className="fo-ss-sr">About this figure</span>
            </>
          )}
        </button>
        <span id={tipId} role="tooltip" className="fo-ss-tip" hidden={!open} data-testid={`${testId}-tooltip`}>
          {lines.map((line, i) => (
            <span key={i} className="fo-ss-tip-line" data-line={i}>{line}</span>
          ))}
        </span>
      </span>
    </>
  );
}
