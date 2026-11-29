# Synthetic-Data Remediation Pattern

This document records the reference remediation pattern established in **#48** (`salary_cap_profiles.json`) and verified in **#68** (`front-office#92`).

## Core Rule

**Never publish generated, placeholder, or unbacked numbers as real team or player facts.**

When an upstream source does not provide a metric (or provides an ambiguous proxy), **remove the field or emit `null` with an explicit provenance reason** rather than seeding RNG (`runif()`, `rnorm()`), hardcoding fallback tables, or deriving estimates from unbacked inputs.

### Why Seeding + `synthetic: true` Was Rejected

- Adding `set.seed()` and a `synthetic: true` flag does **not** make fabricated figures acceptable for published team or player outputs: it still asserts invented numbers about real franchises and athletes that no input data supports, and downstream readers or UI cards rarely surface provenance flags prominently enough to prevent misreading.
- Fixed seeds only mask non-determinism across runs; the remediation standard is **removing unbacked fields or emitting `null` with an explicit unavailable reason**.

### Source Investigation Standard (#48 Reference)

- Before removing a field, verify whether the upstream package or feed genuinely lacks it rather than assuming a bug in the join:
  - In `#48`, `nflreadr` 1.5.1 `load_contracts()` was inspected and confirmed to expose no per-team dead-money or void-year charge.
  - Summing inactive contracts' nested `season_history$cap_number` yielded `$420M–$1.02B` per team—capturing every historical contract rather than release-triggered dead charges—so the fields were removed outright rather than approximated.

## Six-Step Lockstep Remediation Checklist

1. **Audit the R producer (`export_web_datasets.R` / `build_*.R`)**
   - Remove the unbacked field or synthetic fallback (do not "fix" an unbacked draw by adding `set.seed()`).
   - Leave a concise `# NOTE` explaining *why* the upstream source cannot support the field (e.g., `export_web_datasets.R` explains that `nflreadr::load_contracts()` exposes no dead-money or void-year charge, and summing inactive `season_history$cap_number` conflates expired contracts with release charges).

2. **Update TypeScript types (`web/lib/types.ts`)**
   - Remove the deleted property from the interface (or mark it nullable if a missing-with-reason state is kept) and add a brief comment pointing to the R `# NOTE` so future contributors do not re-add it.

3. **Update UI components (`web/components/*.tsx`)**
   - Remove any cards, columns, or badges that read the deleted field; if an unavailable state is shown, render an honest unavailable/not-reported message.

4. **Lock the Zod schemas & key-parity checks (`web/tests/contracts/schemas.ts`, `types-vs-data.test.ts`)**
   - Keep object schemas `.strict()` so an accidental reintroduction fails contract tests immediately.

5. **Pin a banned-field regression test (`web/tests/contracts/invariants.test.ts`)**
   - Add an explicit test asserting the removed keys are absent from every record in the published JSON (e.g., `const banned = ['dead_money', 'estimated_cap_space', 'cap_health_rating'];` in `invariants.test.ts`).

6. **Run the byte-identical determinism acceptance test**
   - Execute the exporter twice consecutively on unchanged inputs and verify that the generated JSON output is **byte-identical** across both runs with every `generated_at` field excluded (since the exporter stamps the run time), proving no unseeded RNG or hidden non-deterministic draws remain.

## Verification Record (#48 / #68)

- `export_web_datasets.R`: `dead_money`, `estimated_cap_space`, and `cap_health_rating` appear only in the explanatory `# NOTE (issue #48)` block; 0 RNG calls exist in `export_web_datasets.R`.
- `web/public/data/salary_cap_profiles.json`, `web/lib/types.ts`, `web/components/SalaryCapClient.tsx`, `web/tests/contracts/schemas.ts`, and `web/tests/contracts/types-vs-data.test.ts`: 0 payload/schema usages remain.
- `web/tests/contracts/invariants.test.ts`: enforces absence of all three banned keys across every team record.
