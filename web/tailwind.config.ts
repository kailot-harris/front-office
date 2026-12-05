import fs from 'fs';
import path from 'path';
import type { Config } from 'tailwindcss';
import plugin from 'tailwindcss/plugin';
import { themedColors, themedVariables, lucideIconRules } from './lib/themePalette';

const foThemesCss = fs.readFileSync(path.join(__dirname, 'app', 'fo-themes.css'), 'utf8');

/** A Tailwind color backed by a design token, with opacity-modifier support. */
const token = (name: string) =>
  `color-mix(in srgb, var(${name}) calc(<alpha-value> * 100%), transparent)`;

const config: Config = {
  content: [
    './pages/**/*.{js,ts,jsx,tsx,mdx}',
    './components/**/*.{js,ts,jsx,tsx,mdx}',
    './app/**/*.{js,ts,jsx,tsx,mdx}',
  ],
  theme: {
    extend: {
      fontFamily: {
        // Each Front Office theme sets its own families (app/fo-themes.css).
        sans: ['var(--fo-font-sans)'],
        mono: ['var(--fo-font-mono)'],
        display: ['var(--fo-font-display, var(--fo-font-sans))'],
      },
      // The theme's corner radii. Pills and circles (rounded-full) stay round.
      borderRadius: {
        sm: 'var(--fo-radius-sm)',
        DEFAULT: 'var(--fo-radius)',
        md: 'var(--fo-radius)',
        lg: 'var(--fo-radius-lg)',
        xl: 'var(--fo-radius-lg)',
        '2xl': 'var(--fo-radius-lg)',
        '3xl': 'var(--fo-radius-lg)',
      },
      colors: {
        // Every shade follows the visitor's theme and mode; see lib/themePalette.ts.
        ...themedColors(),
        // Only the modal backdrop uses black: the page colour, so it dims in both modes.
        black: token('--fo-surface'),
        background: 'var(--background)',
        foreground: 'var(--foreground)',
        // Mapped to the shared --fo-* tokens (app/fo-themes.css over design-tokens.css).
        // color-mix keeps Tailwind's opacity modifiers (bg-surface-raised/50) working.
        surface: token('--fo-surface'),
        'surface-raised': token('--fo-surface-raised'),
        'fo-text': token('--fo-text'),
        'fo-muted': token('--fo-text-muted'),
        'fo-accent': token('--fo-accent'),
        'on-accent': token('--fo-on-accent'),
      },
      // The Studio ramps give a shade one role (lib/themePalette.ts): neutral 800 is
      // the border colour, a mid tone that body text cannot sit on. As a background
      // that shade is the theme's second raised surface instead, since chips and
      // table pills put text on it. Accent 600 and 700 fills carry text (active nav,
      // buttons), so they use the accent-text tone, which on-accent text clears.
      backgroundColor: {
        ...Object.fromEntries(
          ['slate', 'gray', 'zinc', 'neutral', 'stone'].map((f) => [f, { 800: token('--fo-surface-raised-2') }]),
        ),
        accent: { 600: token('--fo-accent-text'), 700: token('--fo-accent-text') },
        // bg-fo-accent holds on-accent text (active nav, skip link), so it is the text tone too.
        'fo-accent': token('--fo-accent-text'),
      },
      // Accent as text uses the theme's text-safe accent, not the 3:1 fill.
      textColor: {
        'fo-accent': token('--fo-accent-text'),
      },
    },
  },
  plugins: [
    plugin(({ addBase }) => {
      addBase(themedVariables());
      addBase(lucideIconRules(foThemesCss));
    }),
  ],
};
export default config;
