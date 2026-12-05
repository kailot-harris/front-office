import fs from "fs";
import path from "path";
import type { Config } from "tailwindcss";
import plugin from "tailwindcss/plugin";
import { themedColors, themedVariables, lucideIconRules } from "./lib/themePalette";

const foThemesCss = fs.readFileSync(path.join(__dirname, "app", "fo-themes.css"), "utf8");

/** A --fo-* token as a Tailwind colour that keeps /opacity modifiers working. */
const token = (v: string) => `color-mix(in srgb, var(${v}) calc(<alpha-value> * 100%), transparent)`;

/**
 * Colours follow the visitor's Front Office theme and mode (front-office#254, Phase 2).
 * Every Tailwind palette shade, white and the WNBA accent ramp read a --c-* variable that
 * lib/themePalette.ts sets per theme and mode from lib/fo-ramps.json (the Design Studio
 * ramps). The fo-* names read the theme tokens in app/fo-themes.css.
 */
const config: Config = {
  content: [
    "./pages/**/*.{js,ts,jsx,tsx,mdx}",
    "./components/**/*.{js,ts,jsx,tsx,mdx}",
    "./app/**/*.{js,ts,jsx,tsx,mdx}",
  ],
  theme: {
    extend: {
      fontFamily: {
        // Each Front Office theme sets its own families (app/fo-themes.css).
        sans: ["var(--fo-font-sans)"],
        mono: ["var(--fo-font-mono)"],
        display: ["var(--fo-font-display, var(--fo-font-sans))"],
      },
      // The theme's corner radii. Pills and circles (rounded-full) stay round.
      borderRadius: {
        sm: "var(--fo-radius-sm)",
        DEFAULT: "var(--fo-radius)",
        md: "var(--fo-radius)",
        lg: "var(--fo-radius-lg)",
        xl: "var(--fo-radius-lg)",
        "2xl": "var(--fo-radius-lg)",
        "3xl": "var(--fo-radius-lg)",
      },
      colors: {
        ...themedColors(),
        background: token("--fo-surface"),
        foreground: token("--fo-text"),
        surface: token("--fo-surface"),
        "surface-raised": token("--fo-surface-raised"),
        fo: {
          text: token("--fo-text"),
          muted: token("--fo-text-muted"),
          border: token("--fo-border"),
          accent: token("--fo-accent"),
          "on-accent": token("--fo-on-accent"),
        },
      },
      // The Studio ramps give a shade one role (lib/themePalette.ts): neutral 800 is
      // the border colour, a mid tone that body text cannot sit on. As a background
      // that shade is the theme's second raised surface instead, since chips and
      // table pills put text on it. Accent 600 and 700 fills carry text (active nav,
      // buttons), so they use the accent-text tone, which on-accent text clears.
      backgroundColor: {
        ...Object.fromEntries(
          ["slate", "gray", "zinc", "neutral", "stone"].map((f) => [f, { 800: token("--fo-surface-raised-2") }]),
        ),
        accent: { 600: token("--fo-accent-text"), 700: token("--fo-accent-text") },
        fo: { accent: token("--fo-accent-text") },
      },
      // Accent as text uses the theme's text-safe accent, not the 3:1 fill.
      textColor: {
        fo: { accent: token("--fo-accent-text") },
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
