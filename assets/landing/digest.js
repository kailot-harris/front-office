/*
 * Landing-page daily digest (front-office#202-#204, epic #200).
 * Reads each sport's web/public/data/landing_digest.json and data_manifest.json, published at
 * /front-office/<sport>/data/. URLs resolve against document.baseURI so they keep the
 * /front-office/ base path in production; there are no root-relative paths.
 * Pure helpers are exported on window.FODigest (and module.exports) for tests.
 * Today rows are live cards (front-office#351-#353): scheduled, live, final but not yet
 * published (graded on screen), published. NBA and NFL live cards add the live win probability
 * from the shared models and a browser-collected sparkline; those modules load on demand from
 * assets/shared-live/ (a generated mirror of shared-ui/live/).
 */
(function (root) {
  'use strict';

  var SPORTS = ['nfl', 'nba', 'wnba', 'mlb'];
  var LABEL = { nfl: 'NFL', nba: 'NBA', wnba: 'WNBA', mlb: 'MLB' };
  var STATE_LABEL = {
    regular: 'In-Season',
    postseason: 'Postseason',
    preseason: 'Preseason',
    offseason: 'Off-Season'
  };
  var WINDOWS = ['1', '7', '21'];

  // ---- pure helpers -------------------------------------------------------
  function easternDate(now) {
    // en-CA formats as YYYY-MM-DD.
    return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York' }).format(now || new Date());
  }

  // True when the file's slate is not today's Eastern date. The welcome example (welcome.js)
  // reads this; the Today list and the badge use isRolledOver and isLate below.
  function isStale(digest, now) {
    return !!digest && digest.slate_date !== easternDate(now);
  }

  // ---- overnight rollover and the late-file badge (front-office#417) -----------------
  // A league's slate (its published `today` games for `slate_date`) stays under Today after
  // midnight Eastern until the league rolls over: the Eastern date is past slate_date and every
  // slate game is final in the published file (final: true; an ESPN final does not count).
  // Each league rolls over on its own. A file with no slate games never rolls over (an
  // off-season or no-games file keeps its own Today line and Yesterday list).
  function addDays(ymd, n) {
    var d = new Date(ymd + 'T12:00:00Z');
    d.setUTCDate(d.getUTCDate() + n);
    return d.toISOString().slice(0, 10);
  }
  function easternHour(now) {
    return Number(new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', hour: 'numeric', hourCycle: 'h23' })
      .format(now || new Date()));
  }
  function isRolledOver(digest, now) {
    if (!digest || typeof digest.slate_date !== 'string') return false;
    var games = digest.today || [];
    if (!games.length || !(easternDate(now) > digest.slate_date)) return false;
    return games.every(function (g) { return g && g.final === true; });
  }

  // The "Data as of" badge marks a late file only. From this hour (Eastern) the day's file is
  // expected, so a slate before today is late; before it, only a file more than a day old is.
  var LATE_FILE_HOUR_ET = 11;
  function isLate(digest, now) {
    if (!digest || typeof digest.slate_date !== 'string') return false;
    var today = easternDate(now);
    if (digest.slate_date < addDays(today, -1)) return true;
    return digest.slate_date < today && easternHour(now) >= LATE_FILE_HOUR_ET;
  }

  // The games a league lists under Today and under Yesterday right now (front-office#417).
  // After rollover the slate is yesterday's results, Today is empty and the file's own
  // `yesterday` list (two days back by then) is not shown. The board and the welcome example
  // read this so they agree with the Today and Yesterday lists.
  function slateLists(digest, now) {
    if (!digest) return { today: [], yesterday: [], rolledOver: false };
    var rolled = isRolledOver(digest, now);
    return {
      today: rolled ? [] : (digest.today || []),
      yesterday: rolled ? (digest.today || []) : (digest.yesterday || []),
      rolledOver: rolled
    };
  }

  function formatDate(iso) {
    if (!iso) return '';
    var d = new Date(iso + 'T12:00:00Z');
    return d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });
  }

  function formatStart(utc) {
    if (!utc) return 'Time TBD';
    var d = new Date(utc);
    if (isNaN(d)) return 'Time TBD';
    return d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit', timeZoneName: 'short' });
  }

  function pct(p) {
    return Math.round(p * 100) + '%';
  }

  // The favored side and its probability, or null when there is no prediction.
  function favorite(game) {
    var h = game.home_win_prob, a = game.away_win_prob;
    if (typeof h !== 'number' || typeof a !== 'number') return null;
    return h >= a ? { team: game.home, p: h } : { team: game.away, p: a };
  }

  function predictionText(game) {
    var fav = favorite(game);
    if (fav) return fav.team + ' ' + pct(fav.p);
    if (game.prediction_status === 'no_model') return 'No model prediction';
    return 'Prediction pending';
  }

  function hitText(game) {
    if (game.hit === true) return 'Hit';
    if (game.hit === false) return 'Miss';
    var s = String(game.status || '').toLowerCase();
    if (s.indexOf('postpon') !== -1) return 'Postponed';
    if (s.indexOf('cancel') !== -1) return 'Canceled';
    if (!game.final) return 'Not final';
    return 'Not graded';
  }

  // "AWY 101, HOM 99" when the score is known, else "AWY at HOM".
  function scoreText(game) {
    return typeof game.home_score === 'number' && typeof game.away_score === 'number'
      ? game.away + ' ' + game.away_score + ', ' + game.home + ' ' + game.home_score
      : game.away + ' at ' + game.home;
  }

  // Row content for a finished game: score, the model's prediction, and hit/miss.
  function resultRow(game) {
    var fav = favorite(game);
    return {
      primary: scoreText(game),
      secondary: fav ? 'Model: ' + fav.team + ' ' + pct(fav.p) : predictionText(game),
      right: hitText(game),
      rightClass: game.hit === true ? 'dg-hit' : game.hit === false ? 'dg-miss' : 'dg-muted'
    };
  }

  // Row content for a Today game. A final game with both scores shows its result like
  // Yesterday does; anything else (including digests without the `final` field) shows
  // the start time and the prediction.
  function todayRow(game) {
    if (game.live_state === 'in') return liveRow(game);
    if (game.card_phase === 'final-unpublished') return finalUnpublishedRow(game);
    if (game.final === true && typeof game.home_score === 'number' && typeof game.away_score === 'number') {
      return resultRow(game);
    }
    return {
      primary: game.away + ' at ' + game.home,
      secondary: formatStart(game.start_time_utc),
      right: predictionText(game),
      rightClass: favorite(game) ? '' : 'dg-muted'
    };
  }

  // The muted line shown when a sport has no Today rows.
  // A league waiting for its new file (today_pending) shows its heading with no text
  // (front-office#417: nothing on the site mentions the morning update).
  function todayEmptyLine(digest) {
    if (digest.today_pending === true) return '';
    var text = digest.season_state === 'offseason' ? 'Off-season' : 'No games today';
    if (digest.next_milestone && digest.next_milestone.label) {
      text += '. Next: ' + digest.next_milestone.label +
        (digest.next_milestone.date ? ' ' + formatDate(digest.next_milestone.date) : '');
    }
    return text;
  }

  function recordText(record) {
    if (!record || !record.season || !record.season.games) return '';
    var s = record.season, l = record.last_7 || { hits: 0, games: 0, excluded: 0 };
    var parts = ['Model: ' + s.hits + '–' + (s.games - s.hits) + ' season'];
    if (l.games) parts.push(l.hits + '–' + (l.games - l.hits) + ' last 7 days');
    var ex = (s.excluded || 0);
    if (ex) parts.push(ex + ' excluded');
    return parts.join(' · ');
  }

  // Sports whose apps archive finished games for a Game flow replay. NFL archives are keyed
  // by ESPN event id, so its digest game_id (nflverse) goes through nfl_team_crosswalk.json.
  var REPLAY_SPORTS = { nba: { crosswalk: false }, nfl: { crosswalk: true } };

  // Archive keys from a sport's flow/_state.json: games whose status is "archived".
  function archivedIds(state) {
    var out = {};
    var games = state && state.games;
    if (!games || typeof games !== 'object') return out;
    Object.keys(games).forEach(function (id) {
      if (games[id] && games[id].status === 'archived') out[id] = true;
    });
    return out;
  }

  // nflverse game_id -> ESPN event id, from nfl_team_crosswalk.json.
  function eventIdMap(crosswalk) {
    var out = {};
    ((crosswalk && crosswalk.games) || []).forEach(function (g) {
      var ev = g && g.espn_event_id;
      if (g && typeof g.game_id === 'string' && (typeof ev === 'string' && ev || typeof ev === 'number')) {
        out[g.game_id] = String(ev);
      }
    });
    return out;
  }

  // Relative link to a finished game's Game flow replay in its sport app, or null when the
  // sport has no replays, the game isn't final, or its archive isn't published yet.
  // replay = { archived: {key: true}, eventIds: {game_id: key} | null }.
  function replayHref(sport, game, replay) {
    if (!REPLAY_SPORTS[sport] || !replay || !game || game.final !== true || !game.game_id) return null;
    var id = String(game.game_id);
    var key = REPLAY_SPORTS[sport].crosswalk ? (replay.eventIds || {})[id] : id;
    if (!key || !replay.archived[key]) return null;
    return sport + '/matchups/?game=' + encodeURIComponent(id) + '&section=flow';
  }

  // First sport (in page order) that is not in the off-season; else the first sport loaded.
  function defaultSport(digests) {
    var loaded = SPORTS.filter(function (s) { return digests[s]; });
    for (var i = 0; i < loaded.length; i++) {
      if (digests[loaded[i]].season_state !== 'offseason') return loaded[i];
    }
    return loaded[0] || null;
  }

  // Freshness summary from a sport's data_manifest.json. The staleness rule itself lives in
  // assets/landing/staleness.js, shared with the guide pages' live examples (front-office#218).
  var Staleness = root.FOStaleness ||
    (typeof require === 'function' ? require('./staleness.js') : null);
  function freshness(manifest) {
    return Staleness.freshness(manifest);
  }


  // ---- live scores (Today list) --------------------------------------------
  // The Today list updates in the browser from ESPN's public scoreboard (CORS-open), so
  // scores and finals show without waiting for the next site deploy.
  var ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports/';
  var ESPN_PATH = { nfl: 'football/nfl', nba: 'basketball/nba', wnba: 'basketball/wnba', mlb: 'baseball/mlb' };
  // Sports whose matchups page has the live companion and opens a game from ?live=<game_id>.
  var LIVE_FLOW_SPORTS = { nba: true, nfl: true };

  function scoreboardUrl(sport, ymd) {
    return ESPN_SCOREBOARD + ESPN_PATH[sport] + '/scoreboard?dates=' + ymd;
  }

  // YYYYMMDD keys for the dates of the listed games (their own game_date, not the reader's clock).
  // The NFL digest has no game_date, so fall back to the Eastern date of start_time_utc,
  // which is the date ESPN files the game under.
  function gameDate(g) {
    if (!g) return '';
    if (typeof g.game_date === 'string') return g.game_date;
    var t = typeof g.start_time_utc === 'string' ? new Date(g.start_time_utc) : null;
    return t && !isNaN(t.getTime()) ? easternDate(t) : '';
  }
  function scoreboardDates(games) {
    var out = [];
    (games || []).forEach(function (g) {
      var d = gameDate(g).replace(/-/g, '');
      if (/^\d{8}$/.test(d) && out.indexOf(d) === -1) out.push(d);
    });
    return out;
  }

  // ESPN's situation block for a game in progress, read field by field as the NFL app's ESPN
  // adapter reads it (NFL web/lib/live/espnAdapter.ts adaptSituation and yardline100From): a
  // missing or malformed field is null on its own. The NFL situation model needs it; the other
  // sports ignore it. null when ESPN gives no possession, down-and-distance or ball position.
  function str(v) { return typeof v === 'string' && v.length > 0 ? v : null; }
  function intIn(v, lo, hi) { return typeof v === 'number' && Number.isInteger(v) && v >= lo && v <= hi ? v : null; }
  function yardline100From(possessionText, yardLine, possSide, homeAbbr, awayAbbr) {
    if (possSide == null) return null;
    var inRange = function (n) { return Number.isInteger(n) && n >= 1 && n <= 99 ? n : null; };
    if (possessionText != null) {
      var t = possessionText.trim();
      if (/^50$/.test(t)) return 50;
      var m = /^([A-Za-z]{2,4})\s+(\d{1,2})$/.exec(t);
      if (!m) return null;
      var n = Number(m[2]);
      if (n === 50) return 50;
      var sideAbbr = m[1].toUpperCase();
      var offense = possSide === 'home' ? homeAbbr : awayAbbr;
      var defense = possSide === 'home' ? awayAbbr : homeAbbr;
      if (sideAbbr === offense.toUpperCase()) return inRange(100 - n);
      if (sideAbbr === defense.toUpperCase()) return inRange(n);
      return null;
    }
    if (yardLine == null) return null;
    return inRange(possSide === 'home' ? 100 - yardLine : yardLine);
  }
  function parseSituation(raw, home, away) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
    var possession = str(raw.possession);
    var downDistance = str(raw.shortDownDistanceText);
    var ballOn = str(raw.possessionText);
    if (possession == null && downDistance == null && ballOn == null) return null;
    var possSide = possession == null ? null : possession === home.id ? 'home' : possession === away.id ? 'away' : null;
    return {
      possSide: possSide,
      down: intIn(raw.down, 1, 4),
      distance: intIn(raw.distance, 1, 99),
      yardline100: yardline100From(ballOn, intIn(raw.yardLine, 0, 100), possSide, home.abbr, away.abbr),
      homeTimeouts: intIn(raw.homeTimeouts, 0, 3),
      awayTimeouts: intIn(raw.awayTimeouts, 0, 3)
    };
  }

  // One scoreboard payload -> { eventId: {state, detail, completed, home, away, situation} }.
  // state is ESPN's 'pre' | 'in' | 'post'; home/away = {abbr, id, score|null}.
  function parseScoreboard(json) {
    var out = {};
    ((json && json.events) || []).forEach(function (ev) {
      var comp = ev && ev.competitions && ev.competitions[0];
      if (!comp || !ev.id) return;
      var status = comp.status || ev.status || {};
      var st = status.type || {};
      var side = {};
      (comp.competitors || []).forEach(function (c) {
        var n = Number(c.score);
        side[c.homeAway] = {
          abbr: c.team && c.team.abbreviation || '',
          id: c.team && typeof c.team.id === 'string' ? c.team.id : null,
          score: c.score === undefined || c.score === '' || isNaN(n) ? null : n
        };
      });
      if (!side.home || !side.away) return;
      out[String(ev.id)] = {
        situation: st.state === 'in' ? parseSituation(comp.situation, side.home, side.away) : null,
        state: st.state || 'pre', detail: st.shortDetail || st.detail || '',
        completed: st.completed === true, home: side.home, away: side.away,
        // Period, clock and break feed the clutch rules of the shared budget (front-office#350).
        period: Number(status.period) || 0,
        clockSec: typeof status.clock === 'number' && isFinite(status.clock) ? status.clock : null,
        inBreak: st.name === 'STATUS_HALFTIME' || st.name === 'STATUS_END_PERIOD'
      };
    });
    return out;
  }

  // The ESPN event for a digest game: its own id when numeric (NBA), the crosswalk for NFL,
  // else the matching home/away abbreviations.
  function findEvent(game, events, eventIds) {
    if (!game || !events) return null;
    var id = String(game.game_id || '');
    if (/^\d+$/.test(id) && events[id]) return events[id];
    if (eventIds && eventIds[id] && events[eventIds[id]]) return events[eventIds[id]];
    var keys = Object.keys(events);
    for (var i = 0; i < keys.length; i++) {
      var e = events[keys[i]];
      if (e.home.abbr === game.home && e.away.abbr === game.away) return e;
    }
    return null;
  }

  // ---- live cards (front-office#351) ---------------------------------------------------
  // A Today card is in one of four states:
  //   1. scheduled          published data only (ESPN has no game yet, or has it as not started)
  //   2. live               ESPN's score, period and clock, and status
  //   3. final-unpublished  ESPN's final score, graded on screen against the committed pick and
  //                         labelled FINAL_UNPUBLISHED_LABEL (not in the season totals yet)
  //   4. published          the digest row has the result (final: true) and takes over completely
  // Live and final come from the budgeted scoreboard polls only; no other ESPN request is made.
  var FINAL_UNPUBLISHED_LABEL = 'Final, not yet in season totals';

  function cardPhase(game, ev) {
    if (game && game.final === true) return 'published';
    if (!ev || ev.state === 'pre') return 'scheduled';
    if (ev.state === 'in') return 'live';
    if (ev.state === 'post' && ev.completed && typeof ev.home.score === 'number' && typeof ev.away.score === 'number') {
      return 'final-unpublished';
    }
    return 'scheduled';
  }

  // The committed pick in the digest: predicted_winner, else the side home_win_prob favours
  // (the rule the digest's own `hit` uses). null when the game has no prediction.
  function committedPick(game) {
    if (game && typeof game.predicted_winner === 'string' && game.predicted_winner) return game.predicted_winner;
    var fav = game ? favorite(game) : null;
    return fav ? fav.team : null;
  }

  // The on-screen grade (same rule as tools/refresh_live_results.R and shared-ui/liveBudget.js
  // gradePick): the committed pick against the winner by score. Nothing is re-derived. A tie or
  // a game without a pick gets no mark (null).
  function gradePick(pick, home, away, homeScore, awayScore) {
    if (!pick || typeof homeScore !== 'number' || typeof awayScore !== 'number' || homeScore === awayScore) return null;
    var winner = homeScore > awayScore ? home : away;
    if (!winner) return null;
    return String(pick).toUpperCase() === String(winner).toUpperCase() ? 'correct' : 'incorrect';
  }

  function gradeText(grade) {
    return grade === 'correct' ? 'Pick correct' : grade === 'incorrect' ? 'Pick incorrect' : null;
  }

  // Row content for state 3: ESPN's final, the mark against the committed pick, and the label.
  function finalUnpublishedRow(game) {
    var mark = gradeText(game.live_grade);
    return {
      primary: scoreText(game),
      secondary: FINAL_UNPUBLISHED_LABEL + (game.pick ? ' · Picked ' + game.pick : ''),
      right: mark ? (game.live_grade === 'correct' ? '✓ ' : '✗ ') + mark : game.pick ? 'Not graded' : 'No pick',
      rightClass: game.live_grade === 'correct' ? 'dg-hit' : game.live_grade === 'incorrect' ? 'dg-miss' : 'dg-muted'
    };
  }

  // The digest game with live scores applied. A published final keeps its own row. A game ESPN
  // has as final becomes final and is graded against the committed pick (ties stay ungraded).
  function applyLive(game, ev) {
    if (game && game.final === true) return game;
    if (!ev || ev.state === 'pre') return game;
    var g = {};
    Object.keys(game).forEach(function (k) { g[k] = game[k]; });
    if (typeof ev.home.score === 'number' && typeof ev.away.score === 'number') {
      g.home_score = ev.home.score;
      g.away_score = ev.away.score;
    }
    g.live_state = ev.state;
    g.live_detail = ev.detail;
    g.live_period = ev.period;
    g.live_clock_sec = ev.clockSec;
    g.live_in_break = ev.inBreak;
    g.card_phase = cardPhase(game, ev);
    if (g.card_phase === 'final-unpublished') {
      g.final = true;
      g.pick = committedPick(game);
      g.live_grade = gradePick(g.pick, game.home, game.away, g.home_score, g.away_score);
      if (g.live_grade && typeof game.hit !== 'boolean') g.hit = g.live_grade === 'correct';
    }
    return g;
  }

  // Row for a game in progress: live score, ESPN's clock text, and the pre-game prediction
  // (the right column is the model's pre-game call in every state; NBA and NFL live cards add a
  // labelled live win-probability line below).
  function liveRow(game) {
    return {
      primary: scoreText(game),
      secondary: 'Live · ' + (game.live_detail || 'In progress'),
      right: predictionText(game),
      rightClass: favorite(game) ? '' : 'dg-muted'
    };
  }

  // ---- live win probability on cards (front-office#352, #353) ---------------------------
  // Sports whose own cards show a live win probability. Each entry names the shared modules it
  // needs (assets/shared-live/, a byte-identical mirror of shared-ui/live/ written by
  // tools/sync-fo-shared-ui.mjs --landing), the published files its own card reads (fetched from
  // <sport>/data/ only while that sport has a game in progress; `optional` files may be absent,
  // as the sport app allows), its methodology section, and how its card gets the number from
  // those inputs. A sport not listed (WNBA, MLB) stays scoreboard-only. Adding one is one entry,
  // e.g. a score-and-clock sport like NBA:
  //   wnba: { modules: { wp: 'wp/wnbaLiveWp.js' }, files: [...], optional: [],
  //           methodology: 'wnba/matchups/methodology/#live', prepare: ..., wp: ... }
  // No-made-up-numbers rule: a missing input gives { wp: null, missing: [...] } and no figure.
  var HOW_COMPUTED_TEXT = 'How this is computed';
  var NO_LIVE_WP = 'No live win probability for this game right now';

  function isWhole(n) { return typeof n === 'number' && Number.isInteger(n) && n >= 0; }

  // live_params.json win_probability.margin_sigma, the sigma each sport app reads (never a literal).
  function marginSigma(params, missing) {
    var s = params && params.win_probability && params.win_probability.margin_sigma;
    if (typeof s === 'number' && isFinite(s) && s > 0) return s;
    missing.push('live_params.json win_probability.margin_sigma');
    return null;
  }

  // This game's row in a sport's published matchups file (same game_id as the digest).
  function matchupRow(file, name, gameId, missing) {
    var rows = file && Array.isArray(file.matchups) ? file.matchups : null;
    if (!rows) { missing.push(name + ' matchups'); return null; }
    for (var i = 0; i < rows.length; i++) {
      if (rows[i] && String(rows[i].game_id) === String(gameId)) return rows[i];
    }
    missing.push(name + ' row for ' + gameId);
    return null;
  }

  // The scoreboard state the sport apps' ESPN adapters accept: whole-number scores, a period
  // (from 1 while in progress) and a clock of 0 or more. Anything else is "live data unavailable"
  // on the sport card, so no figure here either.
  function scoreState(ev, missing) {
    var ok = ev && (ev.state === 'pre' || ev.state === 'in' || ev.state === 'post') &&
      isWhole(ev.home.score) && isWhole(ev.away.score) &&
      isWhole(ev.period) && !(ev.state === 'in' && ev.period < 1) &&
      typeof ev.clockSec === 'number' && isFinite(ev.clockSec) && ev.clockSec >= 0;
    if (!ok) { missing.push('ESPN score, period or clock'); return null; }
    return { state: ev.state, lead: ev.home.score - ev.away.score, period: ev.period, clockSec: ev.clockSec };
  }

  var LIVE_WP = {
    // NBA web/lib/live/wpSpark.ts cardHomeWp: the shared nbaLiveWp on the scoreboard state, score
    // only (cards have no play-by-play, so no possession or injury term), from the game's
    // matchups_slates.json row (the card lists games with has_projection) and live_params.json.
    nba: {
      modules: { wp: 'wp/nbaLiveWp.js' },
      files: ['matchups_slates.json', 'live_params.json'],
      optional: [],
      methodology: 'nba/matchups/methodology/#live',
      prepare: function (files) { return { files: files }; },
      wp: function (game, ev, ctx, m) {
        var missing = [];
        var sigma = marginSigma(ctx.files['live_params.json'], missing);
        var row = matchupRow(ctx.files['matchups_slates.json'], 'matchups_slates.json', game.game_id, missing);
        if (row && row.has_projection !== true) missing.push('matchups_slates.json has_projection');
        var s = scoreState(ev, missing);
        if (missing.length) return { wp: null, missing: missing };
        var pm = m.wp.pregameMargin({ predicted_margin: row.predicted_margin, predicted_home_win_prob: row.predicted_home_win_prob }, sigma);
        if (!pm) return { wp: null, missing: ['matchups_slates.json predicted_margin or predicted_home_win_prob'] };
        var wp = m.wp.liveHomeWp({ state: s.state, lead: s.lead, period: s.period, clockSec: s.clockSec, margin: pm.margin, sigma: sigma });
        return { wp: wp, missing: wp == null ? ['live win probability inputs'] : [] };
      }
    },
    // NFL web/components/live/LiveToday.tsx cardWp: the situation model from live_wp_model.json
    // when it is shipped and ESPN's situation is complete, else the score-and-clock formula; the
    // pre-game margin from matchups_current_week.json (projected_margin, home_win_prob). An
    // absent live_wp_model.json means score and clock, as in the sport app's build.
    nfl: {
      modules: { wp: 'wp/nflLiveWp.js', situation: 'wp/nflSituationWp.js' },
      files: ['matchups_current_week.json', 'live_params.json', 'live_wp_model.json'],
      optional: ['live_wp_model.json'],
      methodology: 'nfl/matchups/methodology/#live',
      prepare: function (files, m) {
        var raw = files['live_wp_model.json'];
        var parsed = raw ? m.situation.parseLiveWpModel(raw) : null;
        var model = parsed && parsed.ok && parsed.model.status === 'shipped' ? parsed.model : null;
        return { files: files, model: model };
      },
      wp: function (game, ev, ctx, m) {
        var missing = [];
        if (ctx.files['live_wp_model.json'] === undefined) missing.push('live_wp_model.json');
        var sigma = marginSigma(ctx.files['live_params.json'], missing);
        var row = matchupRow(ctx.files['matchups_current_week.json'], 'matchups_current_week.json', game.game_id, missing);
        var s = scoreState(ev, missing);
        if (missing.length) return { wp: null, missing: missing };
        var pm = m.wp.pregameMargin({ predicted_margin: row.projected_margin, predicted_home_win_prob: row.home_win_prob }, sigma);
        if (!pm) return { wp: null, missing: ['matchups_current_week.json projected_margin or home_win_prob'] };
        var sit = ev.situation || null;
        var wp = m.situation.situationHomeWp({
          lead: s.lead, period: s.period, clockSec: s.clockSec, pregameMargin: pm.margin,
          poss: sit ? sit.possSide : null, down: sit ? sit.down : null, ydsToGo: sit ? sit.distance : null,
          yardline100: sit ? sit.yardline100 : null,
          homeTimeouts: sit ? sit.homeTimeouts : null, awayTimeouts: sit ? sit.awayTimeouts : null
        }, ctx.model, { phase: s.state, sigma: sigma });
        return { wp: wp, missing: wp == null ? ['live win probability inputs'] : [] };
      }
    }
  };

  // The live win probability a sport's card shows for one game: { wp, missing }.
  function liveCardWp(sport, game, ev, ctx, mods) {
    var entry = LIVE_WP[sport];
    if (!entry) return { wp: null, missing: ['no live model for ' + sport] };
    if (!ctx || !mods) return { wp: null, missing: ['published inputs not loaded'] };
    return entry.wp(game, ev, ctx, mods);
  }

  // One poll result for one sport (front-office#353). rows = [{ game: digest row, ev: ESPN event }].
  // Each game in progress gets its card number and one history point (the same number) in the
  // shared store, keyed by sport and the digest game_id, which is the game_id each sport app
  // keys its own history by. A game the published digest has as final is dropped from the store.
  // hist is the shared wpHistory module; opts pass through to it. Returns { gameId: { wp, missing } }.
  function recordPoll(sport, rows, ctx, mods, hist, t, opts) {
    var out = {};
    (rows || []).forEach(function (r) {
      if (!r || !r.game || !r.game.game_id) return;
      var id = String(r.game.game_id);
      var phase = cardPhase(r.game, r.ev);
      if (phase === 'published') { if (hist) hist.dropGame(sport, id, opts); return; }
      if (phase !== 'live' || !LIVE_WP[sport]) return;
      var res = liveCardWp(sport, r.game, r.ev, ctx, mods);
      out[id] = res;
      if (res.wp != null && hist) hist.appendPoint(sport, id, { t: t, wp: res.wp }, opts);
    });
    return out;
  }

  // "Live win probability: AWY 42%, HOM 58%" (away first, as on the sport cards).
  function wpText(game, wp) {
    return 'Live win probability: ' + game.away + ' ' + pct(1 - wp) + ', ' + game.home + ' ' + pct(wp);
  }

  // SVG polyline points for the sparkline: time across, probability up. Same arithmetic as
  // shared-ui/WpSparkline.tsx sparklinePath.
  function sparklinePath(points, width, height) {
    var t0 = points[0].t;
    var span = points[points.length - 1].t - t0;
    return points.map(function (p) {
      var x = span > 0 ? ((p.t - t0) / span) * width : 0;
      var y = (1 - p.wp) * height;
      return Number(x.toFixed(2)) + ',' + Number(y.toFixed(2));
    }).join(' ');
  }

  // What the sparkline shows, as shared-ui/WpSparkline.tsx does: under hist.MIN_POINTS points
  // "collecting…", else a line labelled by hist.describe() (the text equivalent).
  function sparklineModel(points, label, hist, width, height) {
    var text = hist && points && points.length >= hist.MIN_POINTS ? hist.describe(points, label) : null;
    if (!text) return { state: 'collecting', text: hist ? hist.COLLECTING_TEXT : 'collecting…', srPrefix: label + ' win probability line: ' };
    return { state: 'line', text: text, path: sparklinePath(points, width, height) };
  }

  // Relative link to the sport's live companion for a game in progress or finished today.
  function liveFlowHref(sport, game) {
    if (!LIVE_FLOW_SPORTS[sport] || !game || !game.game_id) return null;
    if (game.live_state !== 'in' && game.live_state !== 'post') return null;
    return sport + '/matchups/?live=' + encodeURIComponent(String(game.game_id));
  }

  // ---- whole-row click (front-office#417) -------------------------------------------------
  // Sports whose matchups page opens a game's details from ?game=<digest game_id>. NBA, NFL and
  // MLB do (shared DetailPanel useDetailQuery; NBA and NFL MatchupsClient match game_id, MLB
  // matches String(game_pk), which is the MLB digest's game_id). WNBA's matchups page does not
  // read ?game= yet (front-office#419), so its rows are not links.
  var DETAIL_SPORTS = { nba: true, nfl: true, mlb: true };
  var ROW_DEST = { details: 'game details', live: 'live game flow', replay: 'replay' };

  // Where a Today or Yesterday row goes: { href, kind: 'replay' | 'live' | 'details' } or null.
  //   - archived (Replay):                     <sport>/matchups/?game=<id>&section=flow
  //   - live or finished, no archive yet:      <sport>/matchups/?live=<id> (NBA, NFL)
  //   - scheduled, and MLB in every state:     <sport>/matchups/?game=<id>
  // fromSlate: the row is one of the league's slate games (Today, or Yesterday after rollover).
  // A digest `yesterday` row without an archive opens its game details.
  function rowTarget(sport, game, replay, fromSlate) {
    if (!game || !game.game_id || !DETAIL_SPORTS[sport]) return null;
    var id = encodeURIComponent(String(game.game_id));
    var rh = replayHref(sport, game, replay);
    if (rh) return { href: rh, kind: 'replay' };
    if (LIVE_FLOW_SPORTS[sport] && fromSlate !== false &&
        (game.live_state === 'in' || game.live_state === 'post' || game.final === true)) {
      return { href: sport + '/matchups/?live=' + id, kind: 'live' };
    }
    return { href: sport + '/matchups/?game=' + id, kind: 'details' };
  }

  // The row link's accessible name: the row's visible text, then where the link goes.
  function rowLinkName(primary, target) {
    return primary + ', ' + ROW_DEST[target.kind];
  }

  // How often the page re-reads a sport's flow/_state.json while a finished game in a slate
  // that has not rolled over still has no archive. The file is on this site (not ESPN, so not
  // in the live request budget); archives are written a few minutes after a game ends.
  var REPLAY_RECHECK_MS = 5 * 60 * 1000;

  // True while `sport` has a finished game (published or ESPN final; games = the slate with
  // live scores applied) without a published archive, in a slate that has not rolled over.
  function replayWatch(sport, digest, games, replay, now) {
    if (!REPLAY_SPORTS[sport] || !digest || isRolledOver(digest, now)) return false;
    return (games || []).some(function (g) {
      return g && g.final === true && g.game_id && !replayHref(sport, g, replay);
    });
  }

  // Digest games (with live scores applied) in the shape the shared request budget reads
  // (shared-ui/liveBudget.js nextPollMs and isClutch, front-office#350).
  function budgetGames(games) {
    return (games || []).map(function (g) {
      var state = g.final === true || g.live_state === 'post' ? 'post' : g.live_state === 'in' ? 'in' : 'pre';
      return {
        state: state,
        startTime: typeof g.start_time_utc === 'string' ? g.start_time_utc : '',
        period: g.live_period, clockSec: g.live_clock_sec, inBreak: g.live_in_break === true,
        homeScore: g.home_score, awayScore: g.away_score
      };
    });
  }

  // A failed ESPN fetch (front-office#268). ESPN's endpoint is unofficial and, under load, can
  // answer with an error that carries no CORS header, which the browser reports as a network
  // failure. The shared budget does not retry at once: the next try waits for its backoff
  // (30 s, 60 s, 2, 4 then 10 min; it stops after 5 failures in a row). Meanwhile the Today
  // list keeps the published rows with LIVE_UNAVAILABLE as a muted note, and nothing is logged.
  // The same note shows when live scores are switched off site-wide (live-config.json).
  var LIVE_UNAVAILABLE = 'Live scores unavailable; showing last published results';
  var LIVE_CREDIT = 'Live scores: ESPN';

  var api = {
    SPORTS: SPORTS, easternDate: easternDate, isStale: isStale, formatStart: formatStart,
    favorite: favorite, predictionText: predictionText, hitText: hitText, recordText: recordText,
    defaultSport: defaultSport, freshness: freshness, scoreText: scoreText, resultRow: resultRow,
    todayRow: todayRow, todayEmptyLine: todayEmptyLine, archivedIds: archivedIds,
    eventIdMap: eventIdMap, replayHref: replayHref, scoreboardUrl: scoreboardUrl,
    scoreboardDates: scoreboardDates, parseScoreboard: parseScoreboard, findEvent: findEvent,
    applyLive: applyLive, liveRow: liveRow, liveFlowHref: liveFlowHref, budgetGames: budgetGames,
    LIVE_UNAVAILABLE: LIVE_UNAVAILABLE, LIVE_CREDIT: LIVE_CREDIT,
    // Live cards (front-office#351-#353).
    cardPhase: cardPhase, committedPick: committedPick, gradePick: gradePick, gradeText: gradeText,
    finalUnpublishedRow: finalUnpublishedRow, FINAL_UNPUBLISHED_LABEL: FINAL_UNPUBLISHED_LABEL,
    parseSituation: parseSituation, yardline100From: yardline100From,
    LIVE_WP: LIVE_WP, liveCardWp: liveCardWp, recordPoll: recordPoll, wpText: wpText,
    sparklinePath: sparklinePath, sparklineModel: sparklineModel,
    HOW_COMPUTED_TEXT: HOW_COMPUTED_TEXT, NO_LIVE_WP: NO_LIVE_WP,
    // Overnight rollover, late-file badge and whole-row click (front-office#417).
    isRolledOver: isRolledOver, isLate: isLate, LATE_FILE_HOUR_ET: LATE_FILE_HOUR_ET,
    slateLists: slateLists, addDays: addDays,
    REPLAY_SPORTS: REPLAY_SPORTS, rowTarget: rowTarget, rowLinkName: rowLinkName,
    REPLAY_RECHECK_MS: REPLAY_RECHECK_MS, replayWatch: replayWatch
  };
  root.FODigest = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  if (typeof document === 'undefined') return;

  // ---- DOM ------------------------------------------------------------------
  function el(tag, attrs, children) {
    var n = document.createElement(tag);
    Object.keys(attrs || {}).forEach(function (k) {
      if (k === 'text') n.textContent = attrs[k];
      else if (k === 'className') n.className = attrs[k];
      else n.setAttribute(k, attrs[k]);
    });
    (children || []).forEach(function (c) { if (c) n.appendChild(c); });
    return n;
  }

  function url(sport, file) {
    return new URL(sport + '/data/' + file, document.baseURI).href;
  }

  function getJson(u) {
    return fetch(u, { cache: 'no-cache' }).then(function (r) {
      if (!r.ok) throw new Error(r.status);
      return r.json();
    });
  }

  var state = { digests: {}, manifests: {}, failed: {}, replays: {}, live: {}, liveFailed: {}, eventIds: {}, wp: {}, sport: null, window: '7' };

  // Shared with the welcome and the board (front-office#309, #310) so the digests are fetched
  // once: FODigest.loaded resolves after the first render with { digests, failed }, and
  // UPDATE_EVENT fires on window each time live scores or replay links re-render Today.
  var UPDATE_EVENT = 'fo-digest-update';
  var resolveLoaded;
  api.loaded = new Promise(function (r) { resolveLoaded = r; });
  api.UPDATE_EVENT = UPDATE_EVENT;
  api.todayGamesLive = function (sport) { return todayGames(sport); };
  api.dataUrl = url;
  function announceUpdate() {
    try { window.dispatchEvent(new Event(UPDATE_EVENT)); } catch (e) { /* listeners re-read on their next render */ }
  }

  function sportHeading(sport, digest, level) {
    var h = el(level, { className: 'dg-sport', 'data-sport': sport }, [
      el('span', { className: 'sport-pip', 'aria-hidden': 'true' }),
      el('span', { text: LABEL[sport] })
    ]);
    if (digest && isLate(digest)) {
      h.appendChild(el('span', { className: 'dg-stale', text: 'Data as of ' + formatDate(digest.slate_date) }));
    }
    return h;
  }

  // One Today or Yesterday row (front-office#417: the whole row is one link). The matchup text
  // is the link, and its ::after (CSS) stretches over the row; links inside the row, such as
  // "How this is computed", sit above it and stay separately focusable. The "Game flow" /
  // "Replay" word is a plain label. A row with no target (WNBA) is not a link.
  // extra: the live win-probability line of an NBA or NFL live card, on its own line below.
  function gameRow(r, target, extra) {
    var primary = target
      ? el('a', { className: 'dg-row-link', href: new URL(target.href, document.baseURI).href,
        'aria-label': rowLinkName(r.primary, target), 'data-row-target': target.kind, text: r.primary })
      : el('span', { text: r.primary });
    return el('li', { className: 'dg-row' + (extra ? ' dg-row-wp' : '') + (target ? ' dg-row-click' : '') }, [
      el('span', { className: 'dg-game' }, [
        primary,
        el('span', { className: 'dg-sub', text: r.secondary })
      ]),
      target && target.kind !== 'details' ? el('span', {
        className: 'dg-replay' + (target.kind === 'live' ? ' dg-live-link' : ''), 'aria-hidden': 'true',
        text: target.kind === 'live' ? 'Game flow' : 'Replay'
      }) : null,
      el('span', { className: 'dg-right ' + (r.rightClass || ''), text: r.right }),
      extra || null
    ]);
  }

  function rowFor(sport, game, r, fromSlate, extra) {
    var li = gameRow(r, rowTarget(sport, game, state.replays[sport], fromSlate), extra);
    li.setAttribute('data-game-id', String(game.game_id || ''));
    return li;
  }

  // Today's digest games with any live scores applied.
  function todayGames(sport) {
    var d = state.digests[sport];
    return ((d && d.today) || []).map(function (g) {
      return applyLive(g, findEvent(g, state.live[sport], state.eventIds[sport]));
    });
  }

  // ---- live win probability and sparkline (front-office#352, #353) ----------------------
  // The shared modules load on demand from assets/shared-live/ (this script stays classic), and
  // a sport's published inputs are fetched once per page load, only while it has a game in
  // progress. A module or file that fails to load means no figure, never a stand-in number.
  var SVG_NS = 'http://www.w3.org/2000/svg';
  var SPARK_W = 96, SPARK_H = 24;
  var wpHist = null;     // the shared wpHistory module, once loaded
  var histLoad = null;
  var wpLoads = {};      // sport -> Promise<{ mods, ctx } | null>
  function sharedLive(path) {
    return import(new URL('assets/shared-live/' + path, document.baseURI).href);
  }
  function ensureHistory() {
    if (!histLoad) {
      histLoad = sharedLive('wpHistory.js').then(function (m) { wpHist = m; return m; })
        .catch(function () { histLoad = null; return null; });
    }
    return histLoad;
  }
  function ensureWpInputs(s) {
    if (wpLoads[s]) return wpLoads[s];
    var entry = LIVE_WP[s];
    var names = Object.keys(entry.modules);
    var p = Promise.all([
      Promise.all(names.map(function (n) { return sharedLive(entry.modules[n]); })),
      Promise.all(entry.files.map(function (f) {
        // An optional file that is absent (404) is null, as in the sport app; any other failure
        // is undefined: a missing input, so no figure until a later poll loads it.
        return getJson(url(s, f)).catch(function (e) {
          return entry.optional.indexOf(f) !== -1 && String(e && e.message) === '404' ? null : undefined;
        });
      }))
    ]).then(function (r) {
      var mods = {}, files = {};
      names.forEach(function (n, i) { mods[n] = r[0][i]; });
      entry.files.forEach(function (f, i) { files[f] = r[1][i]; });
      if (entry.files.some(function (f) { return files[f] === undefined; })) wpLoads[s] = null;
      return { mods: mods, ctx: entry.prepare(files, mods) };
    }).catch(function () { wpLoads[s] = null; return null; });
    wpLoads[s] = p;
    return p;
  }
  // Called once per poll result (from refreshLive, never from a render).
  function updateWp(s) {
    var d = state.digests[s];
    if (!LIVE_WP[s] || !d) return Promise.resolve();
    var t = Date.now();
    var rows = (d.today || []).map(function (g) {
      return { game: g, ev: findEvent(g, state.live[s], state.eventIds[s]) };
    });
    var anyLive = rows.some(function (r) { return cardPhase(r.game, r.ev) === 'live'; });
    var anyPublished = rows.some(function (r) { return r.game.final === true; });
    if (!anyLive && !anyPublished) { state.wp[s] = {}; return Promise.resolve(); }
    return Promise.all([ensureHistory(), anyLive ? ensureWpInputs(s) : Promise.resolve(null)]).then(function (r) {
      var w = r[1];
      state.wp[s] = recordPoll(s, rows, w && w.ctx, w && w.mods, r[0], t);
    }).catch(function () { state.wp[s] = {}; });
  }

  // A game the published digest has as final keeps no history (front-office#353). Run once per
  // page load, whether or not live scores are on, since the digest only changes on a reload.
  function dropPublishedFinals() {
    var sports = Object.keys(LIVE_WP).filter(function (s) {
      var d = state.digests[s];
      return d && (d.today || []).some(function (g) { return g && g.final === true && g.game_id; });
    });
    if (!sports.length) return;
    ensureHistory().then(function (h) {
      if (!h) return;
      sports.forEach(function (s) {
        state.digests[s].today.forEach(function (g) {
          if (g && g.final === true && g.game_id) h.dropGame(s, String(g.game_id));
        });
      });
    });
  }

  function sparkline(s, g) {
    var points = wpHist ? wpHist.readHistory(s, String(g.game_id)) : [];
    var m = sparklineModel(points, g.home, wpHist, SPARK_W, SPARK_H);
    var box = el('span', { className: 'fo-wp-spark', 'data-state': m.state });
    if (m.state === 'collecting') {
      box.appendChild(el('span', { className: 'fo-wp-spark-collecting' }, [
        el('span', { className: 'fo-wp-spark-sr', text: m.srPrefix }),
        document.createTextNode(m.text)
      ]));
      return box;
    }
    var labelId = 'dg-spark-' + s + '-' + String(g.game_id).replace(/[^\w-]/g, '_');
    var svg = document.createElementNS(SVG_NS, 'svg');
    [['role', 'img'], ['aria-labelledby', labelId], ['width', SPARK_W], ['height', SPARK_H],
      ['viewBox', '0 0 ' + SPARK_W + ' ' + SPARK_H], ['focusable', 'false']].forEach(function (a) { svg.setAttribute(a[0], String(a[1])); });
    var mid = document.createElementNS(SVG_NS, 'line');
    [['class', 'fo-wp-spark-mid'], ['x1', 0], ['x2', SPARK_W], ['y1', SPARK_H / 2], ['y2', SPARK_H / 2]]
      .forEach(function (a) { mid.setAttribute(a[0], String(a[1])); });
    var line = document.createElementNS(SVG_NS, 'polyline');
    line.setAttribute('class', 'fo-wp-spark-line');
    line.setAttribute('points', m.path);
    svg.appendChild(mid);
    svg.appendChild(line);
    box.appendChild(svg);
    box.appendChild(el('span', { id: labelId, className: 'fo-wp-spark-sr', text: m.text }));
    return box;
  }

  // The live win probability block under a live NBA or NFL card: the figure, the sparkline and
  // "How this is computed". No figure (a muted note instead) when an input is missing.
  function liveWpBlock(s, g) {
    var entry = LIVE_WP[s];
    if (!entry || g.card_phase !== 'live') return null;
    var res = (state.wp[s] || {})[String(g.game_id)];
    if (!res || res.wp == null) return el('span', { className: 'dg-sub dg-wp-none', text: NO_LIVE_WP });
    return el('span', { className: 'dg-wp' }, [
      el('span', { className: 'dg-wp-figure', text: wpText(g, res.wp) }),
      sparkline(s, g),
      el('a', {
        className: 'dg-wp-how', href: new URL(entry.methodology, document.baseURI).href,
        'aria-label': HOW_COMPUTED_TEXT + ': ' + LABEL[s] + ' live win probability', text: HOW_COMPUTED_TEXT
      })
    ]);
  }

  function renderToday() {
    var box = document.getElementById('dg-today-body');
    box.textContent = '';
    SPORTS.forEach(function (s) {
      var d = state.digests[s];
      if (!d) { if (state.failed[s]) box.appendChild(failedNote(s)); return; }
      var group = el('div', { className: 'dg-group' }, [sportHeading(s, d, 'h4')]);
      if (isRolledOver(d)) {
        // Rolled over (front-office#417): the heading stays, with no rows and no text; the
        // slate is listed under Yesterday until the league's new file arrives.
        group.setAttribute('data-rolled-over', 'true');
      } else if (d.today && d.today.length) {
        var ul = el('ul', { className: 'dg-list' });
        todayGames(s).forEach(function (g) {
          var li = rowFor(s, g, todayRow(g), true, liveWpBlock(s, g));
          li.setAttribute('data-card-phase', g.card_phase || (g.final === true ? 'published' : 'scheduled'));
          ul.appendChild(li);
        });
        group.appendChild(ul);
        if (state.liveFailed[s]) group.appendChild(el('p', { className: 'dg-note dg-live-unavailable', text: LIVE_UNAVAILABLE }));
      } else {
        var line = todayEmptyLine(d);
        if (line) group.appendChild(el('p', { className: 'dg-muted dg-line', text: line }));
      }
      group.setAttribute('data-sport', s);
      box.appendChild(group);
    });
    // Credit the source once live scores are on the page (front-office#350).
    if (Object.keys(state.live).length) box.appendChild(el('p', { className: 'dg-note dg-live-credit', text: LIVE_CREDIT }));
  }

  function renderYesterday() {
    var box = document.getElementById('dg-yesterday-body');
    box.textContent = '';
    SPORTS.forEach(function (s) {
      var d = state.digests[s];
      if (!d) return;
      // After rollover the slate is Yesterday's results and the file's own `yesterday` list
      // (two days back by then) is not shown (front-office#417).
      var rolled = isRolledOver(d);
      var games = rolled ? todayGames(s) : d.yesterday || [];
      var rec = recordText(d.record);
      if (!games.length && !rec) return;
      var group = el('div', { className: 'dg-group', 'data-sport': s }, [sportHeading(s, d, 'h4')]);
      if (rolled) group.setAttribute('data-rolled-over', 'true');
      if (games.length) {
        var ul = el('ul', { className: 'dg-list' });
        games.forEach(function (g) {
          ul.appendChild(rowFor(s, g, resultRow(g), rolled));
        });
        group.appendChild(ul);
      } else {
        group.appendChild(el('p', { className: 'dg-muted dg-line', text: 'No games yesterday' }));
      }
      if (rec) group.appendChild(el('p', { className: 'dg-record', text: rec }));
      box.appendChild(group);
    });
    if (!box.childNodes.length) box.appendChild(el('p', { className: 'dg-muted', text: 'No results yesterday.' }));
  }

  function failedNote(s) {
    return el('p', { className: 'dg-muted dg-line', text: LABEL[s] + ': today’s data couldn’t be loaded.' });
  }

  function renderFreshness() {
    var ul = document.getElementById('dg-fresh');
    ul.textContent = '';
    SPORTS.forEach(function (s) {
      var f = freshness(state.manifests[s]);
      var text, cls = 'dg-chip';
      if (state.failed[s] && !f) { text = LABEL[s] + ' data unavailable'; cls += ' dg-chip-warn'; }
      else if (!f) return;
      else {
        text = LABEL[s] + (f.through ? ' data through ' + formatDate(f.through) : ' no dated data');
        if (f.stale) { text += ' · ' + f.stale + ' stale'; cls += ' dg-chip-warn'; }
        if (f.undated) text += ' · ' + f.undated + ' undated';
      }
      ul.appendChild(el('li', { className: cls, 'data-sport': s, text: text }));
    });
  }

  function renderBadges() {
    SPORTS.forEach(function (s) {
      var badge = document.querySelector('.card[data-sport="' + s + '"] .card-badge');
      var d = state.digests[s];
      if (!badge) return;
      badge.textContent = d && STATE_LABEL[d.season_state] ? STATE_LABEL[d.season_state] : 'Season status unavailable';
    });
  }

  function tabs(container, items, selected, onSelect, label) {
    container.textContent = '';
    container.setAttribute('role', 'tablist');
    container.setAttribute('aria-label', label);
    var buttons = items.map(function (it) {
      var b = el('button', {
        type: 'button', role: 'tab', id: container.id + '-' + it.value,
        'aria-selected': it.value === selected ? 'true' : 'false',
        'aria-controls': container.getAttribute('data-controls'),
        className: 'dg-tab', text: it.label
      });
      if (it.value !== selected) b.setAttribute('tabindex', '-1');
      b.addEventListener('click', function () { onSelect(it.value, false); });
      container.appendChild(b);
      return b;
    });
    container.onkeydown = function (e) {
      var i = buttons.indexOf(document.activeElement);
      if (i === -1) return;
      var step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
      var next = step ? (i + step + buttons.length) % buttons.length
        : e.key === 'Home' ? 0 : e.key === 'End' ? buttons.length - 1 : -1;
      if (next === -1) return;
      e.preventDefault();
      onSelect(items[next].value, true);
    };
  }

  function renderInsights(focusId) {
    var avail = SPORTS.filter(function (s) { return state.digests[s]; });
    var picker = document.getElementById('dg-picker');
    if (!avail.length) { document.getElementById('dg-insights').hidden = true; return; }
    tabs(picker, avail.map(function (s) { return { value: s, label: LABEL[s] }; }), state.sport,
      function (v, focus) { state.sport = v; renderInsights(focus ? picker.id + '-' + v : null); }, 'Choose a league');
    var panel = document.getElementById('dg-insights-panel');
    panel.setAttribute('aria-labelledby', picker.id + '-' + state.sport);
    renderCalibration(state.digests[state.sport]);
    renderMovers(state.digests[state.sport], focusId);
    if (focusId) document.getElementById(focusId).focus();
  }

  function renderCalibration(d) {
    var box = document.getElementById('dg-cal');
    box.textContent = '';
    var buckets = (d.calibration || []).filter(function (b) { return b && typeof b.lo === 'number'; });
    var rec = recordText(d.record);
    if (rec) box.appendChild(el('p', { className: 'dg-record', text: rec }));
    if (!buckets.length) { box.appendChild(el('p', { className: 'dg-muted', text: 'No graded predictions yet.' })); return; }
    var chart = el('div', { className: 'dg-cal', 'aria-hidden': 'true' });
    var table = el('table', { className: 'fo-sr-only' }, [
      el('caption', { text: LABEL[state.sport] + ' model calibration: predicted versus actual win rate by confidence bucket' }),
      el('thead', {}, [el('tr', {}, ['Model said', 'Predicted', 'Actual', 'Games'].map(function (h) {
        return el('th', { scope: 'col', text: h });
      }))])
    ]);
    var tbody = el('tbody');
    buckets.forEach(function (b) {
      var name = Math.round(b.lo * (b.lo <= 1 ? 100 : 1)) + '–' + Math.round(b.hi * (b.hi <= 1 ? 100 : 1)) + '%';
      var enough = b.games >= 20 && typeof b.actual_rate === 'number';
      var row = el('div', { className: 'dg-cal-row' }, [
        el('span', { className: 'dg-cal-label', text: name }),
        el('span', { className: 'dg-cal-track' }, enough ? [
          el('span', { className: 'dg-cal-bar', style: 'width:' + Math.round(b.actual_rate * 100) + '%' }),
          typeof b.predicted_mean === 'number'
            ? el('span', { className: 'dg-cal-tick', style: 'left:' + Math.round(b.predicted_mean * 100) + '%' }) : null
        ] : []),
        el('span', { className: 'dg-cal-val', text: enough ? pct(b.actual_rate) + ' · ' + b.games : 'Not enough games yet' })
      ]);
      chart.appendChild(row);
      tbody.appendChild(el('tr', {}, [
        el('th', { scope: 'row', text: name }),
        el('td', { text: typeof b.predicted_mean === 'number' ? pct(b.predicted_mean) : 'n/a' }),
        el('td', { text: enough ? pct(b.actual_rate) : 'not enough games' }),
        el('td', { text: String(b.games || 0) })
      ]));
    });
    table.appendChild(tbody);
    box.appendChild(chart);
    box.appendChild(el('p', { className: 'dg-note', 'aria-hidden': 'true', text: 'Bar: actual win rate. Tick: what the model said.' }));
    box.appendChild(table);
  }

  function renderMovers(d, focusId) {
    var wbar = document.getElementById('dg-window');
    tabs(wbar, WINDOWS.map(function (w) { return { value: w, label: w + 'd' }; }), state.window,
      function (v, focus) { state.window = v; renderMovers(state.digests[state.sport], focus ? wbar.id + '-' + v : null); },
      'Rating change window');
    if (focusId && focusId.indexOf(wbar.id) === 0) document.getElementById(focusId).focus();
    var box = document.getElementById('dg-movers');
    box.textContent = '';
    var mv = d.movers || {};
    var w = (mv.windows || {})[state.window] || {};
    var metric = mv.metric ? String(mv.metric).replace(/_/g, ' ') : 'rating';
    document.getElementById('dg-movers-metric').textContent = LABEL[state.sport] + ' · ' + metric;
    var items = w.items || [];
    if (!items.length) {
      box.appendChild(el('p', { className: 'dg-muted', text: w.compared_to
        ? 'No rating changes since ' + formatDate(w.compared_to) + '.'
        : 'Not enough rating history yet.' }));
      return;
    }
    var ul = el('ul', { className: 'dg-list' });
    items.forEach(function (it) {
      var delta = Number(it.delta);
      ul.appendChild(el('li', { className: 'dg-row' }, [
        el('span', { text: it.team }),
        el('span', { className: 'dg-right ' + (delta > 0 ? 'dg-hit' : delta < 0 ? 'dg-miss' : ''),
          text: (delta > 0 ? '+' : delta < 0 ? '−' : '') + Math.abs(delta).toFixed(1) })
      ]));
    });
    box.appendChild(ul);
    if (w.compared_to) box.appendChild(el('p', { className: 'dg-note', text: 'vs ' + formatDate(w.compared_to) }));
  }

  function renderAll() {
    renderFreshness();
    renderBadges();
    renderToday();
    renderYesterday();
    if (!state.sport) state.sport = defaultSport(state.digests);
    renderInsights(null);
  }

  function load() {
    var status = document.getElementById('dg-status');
    var jobs = [];
    SPORTS.forEach(function (s) {
      jobs.push(getJson(url(s, 'landing_digest.json'))
        .then(function (j) { state.digests[s] = j; })
        .catch(function () { state.failed[s] = true; }));
      jobs.push(getJson(url(s, 'data_manifest.json'))
        .then(function (j) { state.manifests[s] = j; })
        .catch(function () {}));
    });
    Promise.all(jobs).then(function () {
      document.getElementById('digest').removeAttribute('aria-busy');
      renderAll();
      var n = Object.keys(state.digests).length;
      status.textContent = n
        ? 'Daily digest loaded for ' + n + ' of 4 leagues.'
        : 'The daily digest couldn’t be loaded. Try again later.';
      resolveLoaded({ digests: state.digests, failed: state.failed });
      loadReplays();
      dropPublishedFinals();
      startLive();
    });
  }

  // Live scores: poll ESPN's scoreboard for each sport with games listed today, on the shared
  // request budget (shared-ui/liveBudget.js, front-office#350) as a 'card' view: every 30 s
  // while a game is on, 5 s in a clutch window, nothing between games (it sleeps until the next
  // start), and stopped once all are over. Paused while the tab is hidden. live-config.json at
  // the site root can switch it off; a missing or invalid file, or a budget module that fails
  // to load, means off. The budget module is loaded on demand so this script stays classic.
  var liveTimer = null;
  var budget = null; // { B: module, fetcher, cfg, cfgAt }
  // Polled until the league rolls over (front-office#417), so last night's games keep their
  // live scores and finals after midnight Eastern. The budget itself stops once ESPN shows
  // every game over.
  function liveSports() {
    return SPORTS.filter(function (s) {
      var d = state.digests[s];
      return d && d.today && d.today.length && !isRolledOver(d) && ESPN_PATH[s];
    });
  }
  function ensureBudget() {
    var now = Date.now();
    if (budget && now - budget.cfgAt < budget.B.BUDGET.configRefreshMs) return Promise.resolve(budget);
    var load = budget ? Promise.resolve(budget.B)
      : import(new URL('shared-ui/liveBudget.js', document.baseURI).href);
    return load.then(function (B) {
      return B.loadLiveConfig(new URL('live-config.json', document.baseURI).href).then(function (cfg) {
        budget = { B: B, fetcher: budget ? budget.fetcher : B.createBudgetFetcher(), cfg: cfg, cfgAt: now };
        return budget;
      });
    }).catch(function () { return null; });
  }
  function sportUrls(s) {
    return scoreboardDates(state.digests[s].today).map(function (ymd) { return scoreboardUrl(s, ymd); });
  }
  function nextDelay(b) {
    var best = null;
    liveSports().forEach(function (s) {
      var failures = 0, retryAfterMs = 0;
      sportUrls(s).forEach(function (u) {
        var f = b.fetcher.failuresFor(u);
        failures = Math.max(failures, f.count);
        retryAfterMs = Math.max(retryAfterMs, f.retryAfterMs);
      });
      var d = b.B.nextPollMs({
        view: 'card', sport: s, games: budgetGames(todayGames(s)), nowMs: Date.now(),
        failures: failures, retryAfterMs: retryAfterMs, config: b.cfg
      });
      if (d !== null && (best === null || d < best)) best = d;
    });
    return best;
  }
  function refreshLive() {
    liveTimer = null;
    var sports = liveSports();
    if (!sports.length) return;
    ensureBudget().then(function (b) {
      if (!b || !b.cfg.enabled) {
        // Switched off (or the budget could not load): keep the published rows and say so.
        sports.forEach(function (s) { state.liveFailed[s] = true; });
        renderToday();
        announceUpdate();
        return;
      }
      var jobs = sports.map(function (s) {
        var crosswalk = s === 'nfl' && !state.eventIds.nfl
          ? getJson(url('nfl', 'nfl_team_crosswalk.json')).then(function (j) { state.eventIds.nfl = eventIdMap(j); })
            .catch(function () { state.eventIds.nfl = {}; })
          : Promise.resolve();
        var clutch = budgetGames(todayGames(s)).some(function (g) { return b.B.isClutch(s, g); });
        var minAge = clutch ? Math.max(b.B.BUDGET.clutchMs, b.cfg.clutchMs) : b.cfg.cardMs;
        return crosswalk.then(function () {
          return Promise.all(sportUrls(s).map(function (u) { return b.fetcher.getJson(u, minAge); }));
        }).then(function (boards) {
          var events = {};
          boards.forEach(function (bd) {
            var p = parseScoreboard(bd);
            Object.keys(p).forEach(function (k) { events[k] = p[k]; });
          });
          state.live[s] = events;
          state.liveFailed[s] = false;
          // One sparkline point per poll result (front-office#353); a failure here only means no figure.
          return updateWp(s);
        }).catch(function () {
          // No immediate retry: keep the last good scores (or the digest's rows) and say so.
          state.liveFailed[s] = true;
        });
      });
      return Promise.all(jobs).then(function () {
        renderToday();
        announceUpdate();
        scheduleLive(b);
        // A game ESPN has as final may already have its archive: read flow/_state.json now for
        // a sport not read yet, then on the re-check timer.
        loadReplays();
      });
    });
  }
  function scheduleLive(b) {
    if (liveTimer || document.hidden) return;
    var delay = nextDelay(b);
    if (delay !== null) liveTimer = setTimeout(refreshLive, delay);
  }
  function startLive() {
    if (!liveSports().length) return;
    document.addEventListener('visibilitychange', function () {
      if (document.hidden) { if (liveTimer) { clearTimeout(liveTimer); liveTimer = null; } }
      else if (!liveTimer) refreshLive();
    });
    refreshLive();
  }

  // Replay links are extra: fetched after the digest renders, for sports with a published final
  // listed or a game ESPN has as final (front-office#417), once per sport here; the re-check
  // timer below reads the archive list again. A failed fetch just leaves those rows on their
  // Game flow link.
  var replayRead = {};      // sport -> true once flow/_state.json has been requested
  var replayTimer = null;
  function fetchReplays(s) {
    replayRead[s] = true;
    var parts = [getJson(url(s, 'flow/_state.json'))];
    if (REPLAY_SPORTS[s].crosswalk) {
      var known = state.replays[s] && state.replays[s].eventIds;
      parts.push(known ? Promise.resolve(null) : getJson(url(s, 'nfl_team_crosswalk.json')));
    }
    return Promise.all(parts).then(function (r) {
      var prev = state.replays[s];
      state.replays[s] = { archived: archivedIds(r[0]), eventIds: r[1] ? eventIdMap(r[1]) : prev ? prev.eventIds : null };
    }).catch(function () {});
  }
  function rerenderReplays(jobs) {
    if (!jobs.length) { scheduleReplayCheck(); return; }
    Promise.all(jobs).then(function () {
      renderToday();
      renderYesterday();
      announceUpdate();
      scheduleReplayCheck();
    });
  }
  function loadReplays() {
    rerenderReplays(Object.keys(REPLAY_SPORTS).filter(function (s) {
      var d = state.digests[s];
      if (!d || replayRead[s]) return false;
      return todayGames(s).concat(d.yesterday || []).some(function (g) { return g && g.final === true; });
    }).map(fetchReplays));
  }
  // While a finished game in a slate that has not rolled over has no archive, re-read that
  // sport's flow/_state.json every REPLAY_RECHECK_MS, also after ESPN polling has stopped.
  // Stops once every finished game has its archive or the league rolls over.
  function replayWatchSports() {
    return Object.keys(REPLAY_SPORTS).filter(function (s) {
      return replayWatch(s, state.digests[s], todayGames(s), state.replays[s]);
    });
  }
  function scheduleReplayCheck() {
    if (replayTimer || !replayWatchSports().length) return;
    replayTimer = setTimeout(function () {
      replayTimer = null;
      rerenderReplays(replayWatchSports().map(fetchReplays));
    }, REPLAY_RECHECK_MS);
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', load);
  else load();
})(typeof window !== 'undefined' ? window : globalThis);
