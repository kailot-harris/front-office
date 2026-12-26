# Independent review: arena effect (NBA_analytics#626)

Reviewer: a separate agent that did not write the study and was not shown the exploration. It reviewed commit 47501758 on 2026-12-25 with its own code. It is not the owner and not a human reviewer.

**Judgement:** the study verdict stands. The adjustment recommendation did not stand as first written; it has been changed (finding 1).

**Recomputed:** from the team-season CSV, odd/even r, home/road r, own-gap r and adjusted r for all eleven measures on both sources (largest point difference 0.00005; largest interval-end difference 0.020); from the raw ESPN files, the point figures for all eleven measures (largest difference 0.00005); games and shots by season, exact. Its interval for the primary: -0.407 (-0.555 to -0.257).

| # | Severity | Finding | Response |
|---|---|---|---|
| 1 | must fix | The adjustment uses the team's own road shots from the same games as the figure it is tested on. Without shared games it helps less, and paint share does not clear the early-read bar. | Fixed: stated in Answer, Method and Limits; exploratory check added (Amendment 1); recommendation withdrawn for paint share and softened for rim share. Pre-set figures unchanged. |
| 2 | must fix | "Keep hidden as they are published now" was wrong: `main` still shows rim and paint shares, mostly as ranked. | Fixed. |
| 3 | should fix | The hand-check notes were filled in by a script, so no row could come out wrong. The reviewer read essentially all 60 rows and agreed with each. | Fixed: all 60 rows re-read, with a note typed for each; result unchanged. |
| 4 | should fix | NBA Stats agreement does not rule out a recording habit both sources share. | Fixed: stated beside the table. |
| 5 | should fix | Rim accuracy moves from -0.19 to -0.27 without default-location shots, unstated. | Fixed. |
| 6 | note | Adjusted mid-range share agrees better home to road than odd to even. | Stated with the tiers. |
| 7 | note | Tiers use point figures only. | Stated with the tiers. |
| 8 | note | Halves are equal only within a game or two; three seasons are a few games off a full schedule. | Stated. |
| 9 | note | The PR body cited this file before it existed and lists `npm run prepush` as still to run. | This file now exists; prepush is run before a push. |

**No fault found:** order of commits (rules before run), the primary verdict, the fairness of the split (thirty random splits give a mean r of 0.82), the bootstrap and detectable sizes, the verdict words, and the wording rules.

**Not checked by the reviewer:** the player rim-shift figures; the NBA Stats raw files and game matching; figures without default-location shots (read from the JSON only); the previous-season and between-source r; file checksums; video; the live site. It did not see the changes made in response to its findings.
