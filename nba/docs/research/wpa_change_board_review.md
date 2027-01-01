# Independent review: win probability added on the Change board (NBA_analytics#676)

**Reviewer:** Claude Opus 5.6, an agent that wrote none of the study. Not the owner. **Date:** 2026-12-31.
**Reviewed:** commit 676e2ffd. Read-only, apart from this file. No R and none of the study's scripts were run.
The review's own Python is in the workspace folder `audit/nba-676/review/`.

## Verdict

**The result stands: all ten 2025-26 views fail, and none is borderline.** No figure was found wrong. Two sentences of the
write-up are not true as written and must be changed. Several limits and printed figures are missing. None changes a result.

## What was recomputed

| What | Count | Differences |
|---|---|---|
| Comparisons with `results.json` from the committed CSVs: both seasons, ten views, every run | 1,509 | 0 |
| Cells of the write-up's per-view tables against `results.json` | 288 | 0 |
| Players tested, and the size of each change, from the box CSV and the game files, on 7 nights | 11,762 tests | 0 (largest gap 4.0e-15) |
| p values on 2025-12-28, with own shuffles | 1,246 | none beyond chance (below) |
| Hand-check rows from raw rows: both levels, games, "held" | 32 of 32 | 0 |

- The 1,509 cover listings, players, first listings and their nights, nights tested, players a night, both floors, ratio,
  borderline, result, `every_28_days`, shuffle, unscaled, and held-up counts. The list of nights was rebuilt too.
- The 7 nights: 2025-11-16, 2025-12-14, 2025-12-28, 2026-01-20, 2026-02-19, 2026-03-05, 2026-04-12.
- **Own run of plain last 9,** all 130 nights, own shuffles: 47 real listings (study: 50), the same size.
- **Own chance baseline,** written from the rules, one new draw each: plain last 9 gave 46 listings (study's five: 34, 24, 37,
  15, 28); plain last 18 gave 9 (study's five: 2, 19, 14, 5, 52). The first is above the study's five draws. It makes
  the fail firmer.

**Is the largest p gap of 3.7 standard errors normal? Yes.** With 20,000 own shuffles for each of the 1,246 tests, the gaps to
the study's p values have mean -0.03, standard deviation 1.00, 4.1% beyond 2, one beyond 3, and a largest of 3.04. That is
what chance gives. The 15 tests with p under 0.01 look the same (largest 2.1). In 4,000 simulated nights with two honest
sides and the study's own yardstick, the largest gap was 3.74 or more in 60%. The yardstick is loose for tests near
p = 0.01, where one side can use 2,000 shuffles and the other 200,000.

## Must fix

1. **The headline explanation does not match the table.** `wpa_change_board.md:9` (`.tmpl:9`): "about as many listings as
   the same season with every player's level held constant, or fewer". By draw 1, plain last 5 has 25 against 12, plain last 9
   has 50 against 34, and plain last 18 has 11 against 2. Say instead: no view meets both parts of the rule; three plain
   views have more real listings than draw 1, but only one reaches 4 times, and it is short of the scaled floor. The mean of
   the five draws may help: 17.6, 27.6 and 18.4 for plain; 25.6, 24.6 and 15.4 for neutral (last 5, 9, 18).
2. **The description of the figure is wrong.** `wpa_change_board.md:183` (`.tmpl:183`): "credits the players named in a play
   and does not measure defense away from the ball". `R/wpa.R:277-291` also gives shares to all five players on the floor: half
   of the defending team's change when a defender is named, all of it when none is, and plays that name nobody. The game files
   carry this as `wpa_defense_shared`. Say that it is shared equally, so it cannot tell who defended well.

## Should fix

3. **The neutral figure can count one late shot as about ten wins, and the write-up does not say so.** `:19` and `:179`. The
   importance of a moment in the last second of a decided-looking game is near 0, so the change is divided by 0.1. In
   401810882 one player has 0.998 plain and 9.988 neutral; that game's largest swing came with 0.2 seconds left. 170 of
   26,579 player-games are beyond 1 in the neutral figure, up or down. This works against the stated purpose, to take the
   moment out. "The highest 72.1%" hints at it but does not explain it.
4. **One game sits behind most of neutral last 5.** `:77`. 22 of the 35 listings are one player, Mark Williams. In the window
   is 401810666, -0.318 plain and -2.181 neutral. Without that game the player's p on 2026-02-24 goes from 0.00007 to about
   0.02, so the player would not be listed that night. (With the plain figure in its place p stays at 0.00006, so it is the
   game that matters, not only its size.) Name this beside the count.
5. **"10 of 10 views" counts four views with nobody tested.** `:46`. On 2025-12-28 the last-25 and last-30 views tested 0
   players on both sides (`rederive.json`). Say 6 of 6 views with players, 3 listings in all, and that 25 and 30 were not
   exercised. This review checked players and changes for those windows on four later nights, with no difference.
6. **Figures the rules ask for are missing from the write-up.**
   - First listings beside every listing count, real and chance (rules `nights.difference_from_620`, `secondary`). In 2025-26,
     plain: 7, 8, 2, 0, 0 real against 4, 10, 1, 4, 4 chance; neutral: 6, 5, 1, 0, 3 against 13, 11, 4, 4, 5.
   - The shuffle of 3-game runs. It is in `results.json` and is never printed. In 2025-26, plain: 28, 17, 0, 0, 0; neutral: 32, 23,
     14, 30, 5.
   - The whole number of listings needed beside the scaled floor (Amendment 4, point 3).
   - The per-game swing and change needed (Amendment 8, point 7).
7. **The pregame margin checks are not reported or linked.** The rules ask for look-ahead, calibration by fifth and the
   comparison with the hindsight margins. The write-up has none, and `docs/research` has no margin file. Give the results, or
   put them under "Not checked".
8. **The per-36 "swing" is not the one Amendment 8 defines.** `tools/wpa_change_board_results.R:54`. The rule is the standard
   deviation of the single-game figure. The code weights by minutes for the per-36 version. By the rule as written it is 0.185
   plain and 0.165 neutral, not 0.178 and 0.158. The code's choice is reasonable, but it is not disclosed. It decides nothing.
9. **Two sentences on the size of change say too much.** `:150` "would have to move by 0.24" and `:182` "would be missed". The
   smallest change listed in plain last 9 was 0.173. The 0.24 is for a player with the usual swing, listed alone. Say "about
   0.24 for a player with the usual swing" and "would often be missed".
10. **"Nothing real to see" is a claim the test cannot make.** `:78`. The views listed 0, 0, 0 and 4. Say "almost nothing is
    listed". `:182` itself says a fail does not mean nobody changed.
11. **"No neutral view has more real listings than chance" holds for draw 1 only.** `:79`. Neutral last 5 has 35, more than
    three of the other four draws (43, 9, 20, 21). Neutral last 9 has 27, more than three of the other four (15, 14, 51, 12).
    Add "in draw 1".
12. **"Source commit" is only the commit of the results step.** `:3`. The 2025-26 main nights were made at 6e8fcd3a and
    2026-27 at 43f1c3ff (`results.json:1395`, `:2738`). The two differ only in how a worker compiles the helper. Print them.
13. **The "22,906 of 22,906" claim cannot be checked from the repo.** `:48`. `same_code.json` holds the number of tests, not the
    number that agreed. The script (`74_export_box.R`) is only in the scratch folder. It does stop on any difference, so the
    claim is sound. Commit the script and write the agreeing count.

## Note

14. **Result figures typed as words or as "setting".** In the literals file, "20" on line 76 ("move a view by 20 or more") is a
    result, not a setting; it is true (22 listings from one player). The renderer cannot see number words: "all ten views",
    "five draws", "more than half" (`:77`), "three times in four" (`:137`), "one night tested" (`:168`). All are true today.
    The three game ids on line 54 are also classed as "setting".
15. **The one "would pass" sentence leans on draw 1.** `:11`. With the flat 10, plain last 18 passes against draw 1 and fails
    against each of the other four. The draws are printed; say this in words.
16. **The side checks have no committed listings.** Fixed home margins and "from game 20" exist only as totals in
    `results.json`. A reader cannot recount them.
17. **Held up: the definition is followed.** It uses the next 5 usable games, against the earlier level on the listing night. The
    no-change column pools three plain shuffles, not the chance baseline used in the main table. Say so above the table at
    `:113`. The rules expected "about half" to hold by luck; the shuffles gave 73% to 81%. The write-up handles this well.
18. **The chance baseline and the showing rule are coded as the rules say** (`wpa_change_board_lib.R:59-64`, `:120-126`): root-minute
    scale, season total put back, draw 1 decides, floor not rounded, exactly 4 times counts, zero chance counts as met. The
    level held constant uses the whole season, so it knows later games. That is right for a chance baseline.
19. **Order of work.** The Amendment 8 commit is 23:32:01. The first 2025-26 board file is dated 23:44:51. This supports
    the claim at `:4`, as far as file times can.

## Words

| Word | Where | Ruling |
|---|---|---|
| because | `:54` | Keep. It gives the reason three games are left out, not a cause of a result. |
| value | `:46`, `:179` "p value" | Keep. |
| value | `:57`, `:179` "neutral value", "plain value" | Change. It is not defined. Say "win probability change" and "share of the total neutral change". |
| will | `:137` "will often hold" | Change to "often holds". It reads as a forecast. |
| best, caused, edge, line, odds, spread | none | Not used. |

Unclear terms to explain once: "leftovers" (`:40`), "importance" (`:32`), "false-alarm limit" (`:38`).

## Not checked

- The bootstrap intervals. Only their printing was compared with `results.json`.
- Fixed home margins and "from game 20": only the pass or fail that follows from their totals.
- 2026-27 beyond the recount: no players, changes or p values from scratch, as there is no box CSV for that season.
- p values on nights other than 2025-12-28, apart from the own run of plain last 9.
- The win probability model, the margins, the backfill, and the plays against the provider.
- `hp_clean_box()`. The box CSV made with it was taken as given; the hand-check rows used the raw rows.
- The floor count (133,700 plays) and the claims about the first 2026-27 measurement (`:170`).
- Whether any listed player really changed.

## What the study did with each point (added by the study's author, 2026-12-31)

Line numbers above refer to commit 676e2ffd. The reviewer has not seen the corrected version.

- **Fixed in the text:** 1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 15, 17, and the word rulings. For 7, a summary of the margin checks is
  now printed; there is still no separate margin report in `docs/research`.
- **Fixed in code, Amendment 10:** 8 (the swing follows the definition: 0.185 plain, 0.165 neutral) and 13 (the comparison is a
  committed script and writes how many tests agree: 22,906 of 22,906). A rerun changed only the swing figures and the
  changes needed; every listing, chance figure, floor and result stayed the same.
- **Partly fixed:** 14. The typed "20" is gone; number words still cannot be checked by the renderer.
- **Listed, not fixed:** 16 (no committed listings for the two side runs).

## Second review, of the pull request (added by the study's author, 2026-12-31)

A later review read commit cb2eb5e8 and asked for text changes only. All are in the write-up: chance figures labeled as draw 1 with
the other draws beside them, no interval on the ratio, inputs that are not in the repo, no planted-change recovery run, the reach of
the hand-check, the fabrication guard, how "about 27" was read, a neutral heading and the verdict phrase. It also said the second
derivation of the margins had not been done. It had been run on 2026-12-30 but never committed or reported; it is now
`tools/wpa_pregame_margins_rederive.py`, and it was run again. The example player, night and game in
`tools/wpa_change_board_extra.py` are now worked out from the data instead of typed, with the same output.
