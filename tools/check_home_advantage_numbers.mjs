#!/usr/bin/env node
// tools/check_home_advantage_numbers.mjs  (WNBA_analytics#398)
//
// Fails (exit 1) when a number in the given markdown files is not backed by the
// home advantage study's results JSON. Every figure in the write-up and the PR
// body must come from docs/research/home_advantage_study_results.json.
//
// A number passes when it is:
//   - any numeric value in the results or supplement JSON (or an array length
//     there), written at 0-4 decimals, or x100 at 0-2 decimals (a percentage),
//     WITH its sign: "-0.12" passes only if -0.12 is there (a minus right
//     after a digit, as in "2021-2024", is read as a hyphen);
//   - a share in "k of n (x%)" form whose x equals k/n to the decimals shown
//     (k and n must themselves pass);
//   - a number written in the rules doc committed before any score
//     (docs/research/home_advantage_study_rules.md: grid values, bars, seasons);
//   - one of ALLOW below, each with its source.
// Skipped: code spans (`...`), link targets, dates (YYYY-MM-DD), issue and PR
// references (#123), and hex commit ids.
//
// Usage: node tools/check_home_advantage_numbers.mjs <file.md> [more.md ...]

import { readFileSync } from "node:fs";

const RESULTS = "docs/research/home_advantage_study_results.json";
const SUPPLEMENT = "docs/research/home_advantage_study_supplement.json";
const RULES = "docs/research/home_advantage_study_rules.md";
const ALLOW = {
  "20": "check count printed by tests/test_home_advantage.R",
  "907": "games count in the config.R comment above WNBA_HCA (quoted as a conflict)",
  "0.46": "standard error in the config.R comment above WNBA_HCA",
  "2.38": "estimate in the config.R comment above WNBA_HCA",
  "0.001": "the flat-region threshold in tools/home_advantage_study.R (h_within_0_001_log_loss_of_best)",
};

const ok = new Set(Object.keys(ALLOW));
const addNum = (v) => {
  for (let d = 0; d <= 4; d++) ok.add(v.toFixed(d));
  for (let d = 0; d <= 2; d++) ok.add((v * 100).toFixed(d));
  ok.add(String(v));
};
const walk = (x) => {
  if (Array.isArray(x)) { addNum(x.length); x.forEach(walk); }
  else if (x && typeof x === "object") Object.values(x).forEach(walk);
  else if (typeof x === "number") addNum(x);
  else if (typeof x === "string" && /^-?\d+(\.\d+)?$/.test(x)) ok.add(x);
};
walk(JSON.parse(readFileSync(RESULTS, "utf8")));
walk(JSON.parse(readFileSync(SUPPLEMENT, "utf8")));
const strip = (t) => t
  .replace(/```[\s\S]*?```/g, " ")
  .replace(/`[^`]*`/g, " ")
  .replace(/\]\([^)]*\)/g, "]")
  .replace(/https?:\/\/\S+/g, " ")
  .replace(/\d{4}-\d{2}-\d{2}/g, " ")
  .replace(/[\w-]*#\d+/g, " ")
  .replace(/\b[0-9a-f]{7,40}\b/g, (m) => (/[a-f]/.test(m) ? " " : m));
for (const m of strip(readFileSync(RULES, "utf8")).matchAll(/\d+(?:\.\d+)?/g)) ok.add(m[0]);

let bad = 0, seen = 0;
for (const file of process.argv.slice(2)) {
  const text = strip(readFileSync(file, "utf8")).replace(/(\d),(\d{3})/g, "$1$2");
  for (const m of text.matchAll(/(\d+) of (\d+) \((\d+(?:\.\d+)?)%/g)) {
    const [k, n, pct] = [Number(m[1]), Number(m[2]), m[3]];
    const dp = (pct.split(".")[1] || "").length;
    if ((100 * k / n).toFixed(dp) !== pct) { bad++; console.log(`[FAIL] ${file}: ${m[0]} -> k/n is ${(100 * k / n).toFixed(dp)}%`); }
    else ok.add(pct);
  }
  for (const m of text.matchAll(/(?<![\d.])([-\u2212+]?)(\d+(?:\.\d+)?)/g)) {
    seen++;
    const prev = text[m.index - 1] || " ";
    const neg = (m[1] === "-" || m[1] === "\u2212") && !/[\w)]/.test(prev);
    const tok = (neg ? "-" : "") + m[2];
    const zero = Number(m[2]) === 0;
    if (!ok.has(tok) && !(zero && ok.has(m[2]))) {
      bad++;
      const at = text.slice(Math.max(0, m.index - 40), m.index + 20).replace(/\s+/g, " ");
      console.log(`[FAIL] ${file}: ${tok} not in results JSON ... ${at} ...`);
    }
  }
}
console.log(`${seen} numbers checked, ${bad} not backed by ${RESULTS}`);
process.exit(bad ? 1 : 0);
