# Hand-check packs (held locally, not published)

The blind hand-check of kailot-harris/NBA_analytics#569 gave each reader one "pack" per game:
`plays.csv` (ESPN play text), `box.csv` (player box score) and `roster.csv` (box-based regulars),
for 60 seeded games (30 of 2023-24, 30 of 2026-27): 180 files.

The packs hold about 29,000 rows of ESPN play text. Everything tracked reaches the public repo and
the terms for that text are not settled, so on 2026-12-20 the owner decided they come out of the
pull request ("Yes, move them out and commit the manifest"). They are held outside every git
checkout, in the workspace folder `audit/held-data/nba-573-absence-handcheck-packs/` and in the
backup root's `held-data/nba-573-absence-handcheck-packs/`, laid out as `<season>/<game_id>/<file>`.

`packs_manifest.csv` lists every file: season folder, game id, file name, CSV rows after the header,
byte size and sha256. Hashes and sizes are over the content exactly as committed at b5525f84
(LF line endings). It holds no play text, names or scores.

To verify a copy: for each manifest row, compute sha256 of `<copy>/<season_folder>/<game_id>/<file>`
and compare with `sha256` and `bytes` (all 180 must match). A copy with CRLF line endings will not
match; compare the LF content.

`tools/absence_forecast_handcheck_prep.R` can rebuild the packs from the play-by-play cache into
`$ABS_PACK_DIR` (default `cache/absence/handcheck_packs`, untracked). A rebuild may differ from the
manifest if the provider has re-issued data since 2026-12-18.

## Reader records

The committed `reader_2024.csv` and `reader_2027.csv` no longer quote play text (owner, 2026-12-20: "Yes").
Their column `example_play_ref` points at the play instead: `<game_id> plays.csv row <n> (period <p> <clock>)`,
where `row <n>` is the n-th data row (after the header) of that game's `plays.csv` pack. `none` stays `none`.
A reference is left empty where the quoted play did not match exactly one pack row: 1 row of 2024 (the quote was
cut short) and 3 rows of 2027 (the quoted line occurs twice in the game). Matching took, in order: period, clock
and the full text (with or without the team); then the first line of a multi-line play text; then, for quotes
without period and clock, a single line of a play's text. Every other column and the row order are unchanged.

The full records, as committed at bb50292c with the quoted text, are held beside the packs in
`readers_full/` (both held folders) and listed in `readers_full_manifest.csv` (sha256 over the LF content).
Verify them the same way as the packs. The earlier commits of this branch still hold the old text; the squash
merge leaves it out of `main`.
