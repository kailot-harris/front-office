# Play fields and play wording (shared flow layer)

Approved by the owner on 2026-12-21 (kailot-harris/NBA_analytics#587, programme kailot-harris/front-office#505).
This is the field vocabulary the wording library (`playText.js`, NBA_analytics#589) reads, beside the
flow layer's contract (`contracts.js`) and archive format (`archive.js`). It holds field names,
allowed values and counts only: no provider sentence appears here.

Counts were taken read-only over the published flow archives on 2026-12-21:

| Sport | Files | Plays |
|---|---|---|
| NFL | 223 | 41,026 |
| NBA | 425 | 209,946 |
| WNBA | 353 | 143,951 |
| MLB | 2,469 | 187,263 |

## 0. Rules that apply to every table

1. **Fail closed.** A value outside the allowed list fails the conversion for that game and nothing is
   stored. No free text goes into any new field. The wording library throws `PlayTextError` on such a
   value, so a stored value that is not on the list can never become a sentence.
2. **Catch-all.** Only the lists marked "tail-allowed" (NFL foul names, NFL kick results) end in the
   fixed value `other`. Every other field has no catch-all: unknown means the conversion fails, or
   the field is `null` where the table says so.
3. **Absent field.** `null` or missing is always legal where the table says so, and the library then
   writes the shorter sentence (the "absent" column). It never guesses a value.
4. **Names** are never stored as free text beyond the roster name fill (NBA_analytics D4/D8 work).
   A person's name is not a vocabulary value.
5. **Word check.** No field name or value uses a word from the aggregator gate 4 banned list.

## 1. `textVersion`

An integer at the top of each archive, beside `generatedAt`; `PLAY_TEXT_VERSION` in `playText.js`
(starts at `1`).

It **bumps** when a change would alter the sentence the library writes for the same stored fields:
any edit to a template, a word choice, ordering or punctuation; a new allowed value that a template
now words; a change to what the library says when a field is absent. It does **not** bump when a new
field is added that no template reads yet, an archive is rewritten with identical fields, a roster
name fill changes only a name, or a value is added to a list that no template uses.

The stored `text` is written at archive time under the current `textVersion`. Rewording after a bump
is a deliberate conversion run, never silent.

## 2. NFL (block `nfl`)

### 2.1 Penalties: `nfl.penalties` (array, one entry per foul called on the play) and `nfl.noPlay`

| Field | Type | Allowed values | Absent: the library writes |
|---|---|---|---|
| `teamSide` | string | `home`, `away`, `null` | no team: "A penalty was called for ..." |
| `athleteId` | string | roster id, or `null` | the team instead of a player |
| `foul` | string | the 50 keys in 2.1.1, or `other` (tail-allowed) | required |
| `yards` | integer | 0 to 49 (a longer penalty fails the conversion for that game until the cap is raised) | the clause has no yards (declined or offsetting clauses) |
| `enforcement` | string | `spot`, `between_downs`, `placed`, `superseded`, `none` | required |
| `declined` | boolean | | required |
| `offsetting` | boolean | | required |

`nfl.noPlay` (boolean): the penalty nullified the play; the library adds "No play."
`superseded` is a foul that was called and then replaced by another call (two clauses in the data);
the library writes "... was called, then replaced by another call."

Counts: 3,503 clauses on 3,390 penalty plays (1 clause on 3,277 plays, 2 on 102, 3 on 6, 4 on 1).
Named clauses 3,165, team only 338. Team side resolved 3,458, unresolved 45. Enforcement: spot
2,963, declined 387, placed 62, between downs 38, offsetting with no enforcement 51, superseded 2.
Player id: 2,973 of 3,165 named clauses resolve from the archive's own participants; the already
loaded player table is the fallback (exactly one match on team plus short name, or `null`),
resolving 154 more; 38 stay `null`.

#### 2.1.1 Foul keys (snake_case of the name)

`offensive_holding`, `false_start`, `defensive_pass_interference`, `defensive_holding`,
`defensive_offside`, `delay_of_game`, `unnecessary_roughness`, `illegal_formation`,
`illegal_contact`, `roughing_the_passer`, `neutral_zone_infraction`, `illegal_shift`, `face_mask`,
`offensive_pass_interference`, `illegal_block_above_the_waist`, `illegal_use_of_hands`,
`ineligible_downfield_pass`, `kickoff_short_of_landing_zone`, `defensive_too_many_men_on_field`,
`encroachment`, `unsportsmanlike_conduct`, `intentional_grounding`, `taunting`,
`kickoff_out_of_bounds`, `illegal_blindside_block`, `offensive_offside`, `chop_block`,
`player_out_of_bounds_on_kick`, `offensive_too_many_men_on_field`, `tripping`, `disqualification`,
`running_into_the_kicker`, `illegal_motion`, `horse_collar_tackle`, `low_block`,
`fair_catch_interference`, `illegal_forward_pass`, `illegal_touch_kick`,
`lowering_the_head_to_make_forcible_contact`, `illegal_double_team_block`,
`ineligible_downfield_kick`, `invalid_fair_catch_signal`, `roughing_the_kicker`,
`illegal_touch_pass`, `defensive_delay_of_game`, `leverage`, `illegal_substitution`,
`illegal_forward_handoff`, `illegal_bat`, `illegal_crackback`; and `other` for a foul the league adds
later (used 0 times today; the converter logs each use so the list can be extended).

#### 2.1.2 Where a no-play appears

`noPlay` is true on 2,264 plays: type Penalty 2,155; Rush 38; Pass Incompletion 36; Pass Reception
23; Sack 4; Punt 3; one each of five other types.

#### 2.1.3 The WPA penalty rule from fields

New rule, fields only: `type == Penalty`, or (`nfl.penalty` and (`noPlay` or any entry with
`enforcement == spot`)), with the same timeout and end-of-period exclusion. It agrees with the
existing rule on 41,026 of 41,026 plays (0 disagreements).

### 2.2 Pass, run, kick and flags

| Field | Type | Allowed values | Absent: the library writes |
|---|---|---|---|
| `passDepth` | string | `short`, `deep`, `null` | "a pass" with no depth |
| `passSide` | string | `left`, `middle`, `right`, `null` | no side |
| `runGap` | string | `up_the_middle`, `left_end`, `left_tackle`, `left_guard`, `right_guard`, `right_tackle`, `right_end`, `null` | "ran", no gap |
| `kickYards` | integer | 0 to 99 | no kick length |
| `kickResult` | string | `returned`, `touchback`, `fair_catch`, `out_of_bounds`, `downed`, `muffed`, `blocked`, `short_of_zone`, `onside`, `no_advance`, `other` (tail-allowed), `null` | no result; a returner with no yards "fielded it" |
| `reviewed` | boolean | | false: not mentioned |
| `reversed` | boolean | (only with `reviewed`) | |
| `kneel` | boolean | | |
| `spike` | boolean | | |
| `scramble` | boolean | | |
| `outOfBounds` | boolean | | |

Counts: pass depth short 11,717, deep 2,661; pass side right 5,941, left 5,395, middle 3,042; run
gap middle 3,458, left guard 1,403, left end 1,392, right guard 1,411, left tackle 1,375, right end
1,315, right tackle 1,236; kick length 2 to 86 yards over 3,988 kicks. Kickoff results: returned
1,825, touchback 371, muffed 47, out of bounds 27, fair catch 1, short of zone 38, no advance 35,
onside 9, other 10. Punt results: returned 628, fair catch 496, downed 197, out of bounds 186,
touchback 128, muffed 32, blocked 3, other 4. Flags: reviewed 297, reversed 192, kneel 356, spike
82, scramble 860, out of bounds 3,242. Precedence when two kick results apply: `short_of_zone`, then
`no_advance`, then the others, then `onside`, then `other`.

## 3. NBA and WNBA (block `nba` / `wnba`)

| Field | Type | Allowed values | Absent: the library writes |
|---|---|---|---|
| `distanceFt` | integer | 0 to 94 (court length) | no distance: "made a jumper" |
| `reviewSide` | string | `home`, `away`, `official`, `unknown`, `null` (non-review plays) | from `side`; else `official` for a referee review, `unknown` for a coach's challenge: "A coach's challenge was reviewed" |

`distanceFt` appears only on shot rows: NBA 54,552 of 209,946 plays (1 to 76 ft), WNBA 34,309 of
143,951 (1 to 77 ft). `reviewSide` on review rows with no `side`: NBA 414 referee reviews and 83
challenges, WNBA 536 and 16. A coach's challenge with no team stored is `unknown`.

Existing fields the library reads: `type` (as a key, never echoed), `side`, `scoring`, `period`,
`shooting`, `pointsAttempted`, `athleteNames` (position is the role: made shot [shooter, assister];
missed shot [shooter, blocker]; bad pass or lost ball [player, stealer]; substitution [entering,
leaving]; jump ball [first, second, gained by]).

## 4. MLB (block `mlb`)

| Field | Type | Allowed values | Absent: the library writes |
|---|---|---|---|
| `athleteNames` | array | [batter, pitcher], each a name or `null` | "A batter", "The pitcher" |
| `battedBall` | string | `ground`, `line`, `fly`, `pop`, `bunt`, `null` | "was retired on a ball in play" |
| `fielderPos` | array of strings, in the order the ball was played | `pitcher`, `catcher`, `first_base`, `second_base`, `third_base`, `shortstop`, `left_field`, `center_field`, `right_field`; `[]` when none | no fielder |
| `strikeoutKind` | string | `swinging`, `looking`, `bunt`, `foul_tip`, `automatic`, `null` | "struck out" |
| `runsScored` | integer | 0 to 4 | no runs clause |
| `reviewed` | boolean | | not mentioned |

Counts: batted ball ground 50,469, fly 32,684, line 29,402, pop 9,090, bunt 1,556, none 3,343;
strikeout kind swinging 28,695, looking 9,687, foul tip 2,939, bunt 22, automatic 27; runs scored 0
on 170,343 plays, 1 on 12,817, 2 on 3,205, 3 on 765, 4 on 133; reviewed 3,784.

`runsScored` is the runs that crossed the plate on the play, not credited runs batted in. No `rbi`
field is written (owner decision); the library says "N runs scored" and never credits the batter.
Names from the coaching-staff file are excluded until their ids are confirmed, so those players
keep `null`. Existing fields read: `type` (as a key), `outs` and `bases` (after the play).

## 5. How the library words a play

`describePlay(sport, play, game)` returns one sentence; `describePlayResult` also returns the tier.

- **Style:** past tense, the actor's name first, one grammar for every sport with a vocabulary table
  per sport (`playText.basketball.js` for NBA and WNBA, `playText.nfl.js`, `playText.mlb.js`).
- **The structural rule:** `describePlay` removes the row's `text` before any template runs, and no
  template reads a `text` property. Adding a `text` value never changes the output
  (`tools/test_play_text.mjs`).
- **Tiers:** `template` (a sentence from the fields); `outline` (NFL fumbles, muffs, blocked kicks,
  safeties and defensive two-point returns told in order from the roles); `generic` ("Play logged
  for ..."), for a play type with no template.
- **Dropped on purpose:** formation tags, snapper and holder credits, timeout numbers, side notes,
  MLB season running totals, coaches' names.

## 6. Own-words check

`ownWordsCheck(site, provider, names)` in `playText.js`; run over the private store by
`tools/check_own_words.mjs --store <dir>` (or `PLAY_TEXT_STORE`). The store's location is passed at
run time and is not kept in any repo.

1. Normalise both sentences: lower case, accents folded, the row's player and team names removed as
   whole words, digits removed, every other non-letter turned into a space.
2. Fail when the two normalised sentences are equal, unless the whole site sentence is one term of
   art from the reviewed list (`OWN_WORDS.termsOfArt`).
3. Fail when half or more of the site sentence's distinct word three-grams occur in the provider's
   sentence. For a site sentence under six words, a shared three-gram that lies inside or holds a
   term of art is not counted.
4. Fail when the provider's normalised sentence has three or more words and appears whole, word
   for word, inside the site sentence (padding a copied sentence cannot pass), unless it is itself
   a term of art. A provider sentence of one or two words after names are removed is a play-type
   label (for example a foul or shot type), not a sentence; such labels are accepted terms, so the
   three-gram rule cannot see them and containment does not apply.
5. Fail closed: plays are counted per game before any skip; plays compared plus plays with no
   provider sentence plus plays the library could not word must equal plays present; a sport with no store folder, a game with no site archive or
   a different number of plays fails.
