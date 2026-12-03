# Follow-up: older "odds" and "spread" wording

Owner decision, 2026-12-03: "odds" and "point spreads" are covered by the betting-terms ban.
New instances added by the `fix/remove-typed-figures` branches are removed on those branches.
The copy below predates them and is cleaned up separately, after those branches merge.

Replacement wording: "win probability" and "projected margin".

Lines below are every whole-word match on each sport's fix branch (web/app, web/components,
web/lib) and in the aggregator's own pages. They include code identifiers and ordinary English
("how spread out"), which need judging one by one. Line numbers may move. Not inventoried: R code,
published JSON text and field names, Markdown inside the sport repos.

## mlb

- [ ] `web/app/page.tsx:80`
- [ ] `web/app/postseason/page.tsx:33`
- [ ] `web/components/RetrospectiveClient.tsx:260`
- [ ] `web/components/RetrospectiveClient.tsx:428`
- [ ] `web/components/SeriesProbRing.tsx:117`
- [ ] `web/components/VariantsClient.tsx:119`
- [ ] `web/components/VariantsClient.tsx:134`
- [ ] `web/components/VariantsClient.tsx:165`
- [ ] `web/components/VariantsClient.tsx:184`
- [ ] `web/components/VariantsClient.tsx:288`
- [ ] `web/components/VariantsClient.tsx:319`
- [ ] `web/components/VariantsClient.tsx:355`
- [ ] `web/components/VariantsClient.tsx:357`
- [ ] `web/components/VariantsClient.tsx:362`

## nba

- [ ] `web/app/variants/page.tsx:48`
- [ ] `web/components/DefenseClient.tsx:88`
- [ ] `web/components/VariantsClient.tsx:170`
- [ ] `web/components/VariantsClient.tsx:187`
- [ ] `web/components/VariantsClient.tsx:224`
- [ ] `web/components/VariantsClient.tsx:241`
- [ ] `web/components/VariantsClient.tsx:252`
- [ ] `web/components/VariantsClient.tsx:380`
- [ ] `web/components/VariantsClient.tsx:438`
- [ ] `web/components/VariantsClient.tsx:452`
- [ ] `web/components/VariantsClient.tsx:453`
- [ ] `web/components/VariantsClient.tsx:496`

## nfl

- [ ] `web/app/page.tsx:15`
- [ ] `web/app/page.tsx:65`
- [ ] `web/app/playoffs/page.tsx:58`
- [ ] `web/app/playoffs/page.tsx:60`
- [ ] `web/components/GameDetailModal.tsx:521`
- [ ] `web/components/Glossary.tsx:36`

## wnba

- [ ] `web/app/page.tsx:11`
- [ ] `web/app/variants/page.tsx:10`
- [ ] `web/app/variants/page.tsx:38`
- [ ] `web/components/DefenseClient.tsx:81`
- [ ] `web/components/GlossaryTerm.tsx:30`
- [ ] `web/components/GlossaryTerm.tsx:48`
- [ ] `web/components/VariantsClient.tsx:89`
- [ ] `web/components/VariantsClient.tsx:116`
- [ ] `web/components/VariantsClient.tsx:131`
- [ ] `web/components/VariantsClient.tsx:162`
- [ ] `web/components/VariantsClient.tsx:179`
- [ ] `web/components/VariantsClient.tsx:190`
- [ ] `web/components/VariantsClient.tsx:285`
- [ ] `web/components/VariantsClient.tsx:346`
- [ ] `web/components/VariantsClient.tsx:360`
- [ ] `web/components/VariantsClient.tsx:361`
- [ ] `web/components/VariantsClient.tsx:412`

## aggregator

- [ ] `README.md:22`
- [ ] `assets/guide/examples.js:144`
- [ ] `how-it-works/index.html:70`
- [ ] `how-it-works/index.html:71`
- [ ] `how-it-works/index.html:83`
- [ ] `how-it-works/index.html:120`
