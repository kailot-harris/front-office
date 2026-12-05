import fs from "fs";
import path from "path";
import type { Config } from "tailwindcss";
import plugin from "tailwindcss/plugin";
import { themedColors, themedVariables, lucideIconRules } from "./lib/themePalette";

const foThemesCss = fs.readFileSync(path.join(__dirname, "app", "fo-themes.css"), "utf8");

/** A token as a Tailwind colour that keeps /opacity modifiers working. */
const mix = (token: string) => `color-mix(in srgb, var(${token}) calc(<alpha-value> * 100%), transparent)`;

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
        background: "var(--background)",
        foreground: "var(--foreground)",
        // Every shade follows the visitor's theme and mode; see lib/themePalette.ts.
        ...themedColors(),
        // Theme tokens (app/fo-themes.css over app/design-tokens.css).
        // color-mix keeps Tailwind's /opacity modifiers working on CSS variables.
        surface: "color-mix(in srgb, var(--fo-surface) calc(<alpha-value> * 100%), transparent)",
        "surface-raised": "color-mix(in srgb, var(--fo-surface-raised) calc(<alpha-value> * 100%), transparent)",
        fo: {
          text: "var(--fo-text)",
          muted: "var(--fo-text-muted)",
          border: "var(--fo-border)",
          accent: "var(--fo-accent)",
          "on-accent": "var(--fo-on-accent)",
          success: "var(--fo-success)",
          warning: "var(--fo-warning)",
          danger: "var(--fo-danger)",
        },
      },
      // The Studio ramps give a shade one role (lib/themePalette.ts): neutral 800 is
      // the border colour, a mid tone that body text cannot sit on. This app also
      // uses bg-{neutral}-800 for chips and table pills under text, so as a
      // background that shade is the theme's second raised surface instead. Accent
      // 600 and 700 fills carry text (active nav, buttons), so they use the darker
      // or lighter accent-text tone, which on-accent text clears in both modes.
      backgroundColor: {
        ...Object.fromEntries(
          ["slate", "gray", "zinc", "neutral", "stone"].map((f) => [f, { 800: mix("--fo-surface-raised-2") }]),
        ),
        accent: { 600: mix("--fo-accent-text"), 700: mix("--fo-accent-text") },
      },
      // Accent as text uses the theme's text-safe accent, not the 3:1 fill.
      textColor: {
        fo: { accent: "var(--fo-accent-text)" },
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
