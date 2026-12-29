/* Front Office settings store: window.foSettings (NBA_analytics#643).
 *
 *   foSettings.get(key)         the visitor's choice, or the default
 *   foSettings.set(key, value)  store it, apply it to this page, tell every open tab;
 *                               '', null or the default removes the stored value
 *   foSettings.reset()          back to the defaults, for the keys marked "reset" only
 *   window 'fo-settings-change' event; detail is { key, value }, and key is null when any
 *                               setting may have changed (reset, or the page was restored)
 *
 * Load it as a plain blocking script in <head>, after the theme CSS: it puts the stored choices
 * on <html> before first paint, so the defaults never flash. The script waits for the
 * stylesheets above it, which the color temperature needs because it reads the theme's tokens.
 * Every page of the site uses this one file. assets/fo-switcher.js wires the footer
 * controls to it; React code reads it through shared-ui/useFoSetting.ts.
 *
 * Nothing is written until the visitor chooses something. If storage is blocked or full, a
 * choice lasts for the page view. */
(function () {
  var root = window.document.documentElement;
  var EVENT = 'fo-settings-change';

  /* KEYS:start (written by tools/build_fo_settings.mjs from shared-ui/settingsKeys.js) */
  var KEYS = {
    "fo-theme": {"default":"marquee","values":["marquee","vermilion","terracotta","amberpress","verdant","lantern","current"],"attr":"data-theme","reset":true},
    "fo-mode": {"default":"","values":["light","dark"],"attr":"data-mode","reset":true},
    "fo-motion": {"default":"","values":["off"],"attr":"data-motion","reset":true},
    "fo-icons": {"default":"","values":["on","2","off"],"attr":"data-icons","reset":true},
    "fo-temp": {"default":6500,"min":1000,"max":10000,"reset":true},
    "fo:score-view": {"default":"raw","values":["raw","percentile","z"],"reset":true},
    "fo-text": {"default":"","values":["s","l"],"attr":"data-text","reset":true},
    "fo-density": {"default":"","values":["compact"],"attr":"data-density","reset":true},
    "fo-rg": {"default":"","values":["safe"],"attr":"data-rg","reset":true},
    "fo-live": {"default":"","values":["off"],"reset":true},
    "fo-tz": {"default":"","values":["et"],"reset":true},
    "fo-clock": {"default":"","values":["24"],"reset":true},
    "fo-hide-scores": {"default":"","values":["on"],"attr":"data-hide-scores","reset":true},
    "fo-revealed": {"default":"","reset":false},
    "fo-detail-wide": {"default":"","reset":true,"external":true},
    "fo-sidebar-collapsed": {"default":"","reset":true,"external":true},
    "fo-teams": {"default":"","reset":false,"external":true},
    "fo-visited": {"default":"","reset":false,"external":true},
    "fo-wp-history": {"default":"","reset":false,"external":true}
  };
  /* KEYS:end */

  /* ---- storage ---- */

  var unsaved = {};   // choices the browser refused to store: key -> value, '' for removed
  function read(k) {
    if (has(unsaved, k)) return unsaved[k];
    try { return window.localStorage.getItem(k); } catch (e) { return null; }
  }
  function write(k, v) {
    try {
      if (v === '') window.localStorage.removeItem(k); else window.localStorage.setItem(k, v);
      delete unsaved[k];
    } catch (e) { unsaved[k] = v; }
  }
  function has(o, k) { return Object.prototype.hasOwnProperty.call(o, k); }
  function entry(k) {
    if (!has(KEYS, k)) throw new Error('foSettings: unknown key "' + k + '"; list it in shared-ui/settingsKeys.js');
    if (KEYS[k].external) throw new Error('foSettings: "' + k + '" is read and written by its own module');
    return KEYS[k];
  }
  /** The value as the setting's own type, the default for an empty one, undefined if not allowed. */
  function parse(d, v) {
    if (v === null || v === undefined || v === '') return d.default;
    if (has(d, 'min')) return isFinite(v) ? Math.max(d.min, Math.min(d.max, +v)) : undefined;
    return !d.values || d.values.indexOf(String(v)) >= 0 ? String(v) : undefined;
  }

  function get(k) {
    var d = entry(k), v = parse(d, read(k));
    return v === undefined ? d.default : v;
  }
  function set(k, value) {
    var d = entry(k), v = parse(d, value);
    if (v === undefined) throw new Error('foSettings: "' + value + '" is not a value of ' + k);
    write(k, v === d.default ? '' : String(v));
    apply(k);
    announce(k);
  }
  function reset() {
    Object.keys(KEYS).forEach(function (k) { if (KEYS[k].reset) write(k, ''); });
    applyAll();
    announce(null);
  }
  function announce(k) {
    window.dispatchEvent(new CustomEvent(EVENT, { detail: { key: k, value: k === null ? null : get(k) } }));
  }

  /* ---- <html> attributes ---- */

  function applyAttr(k) {
    var name = KEYS[k].attr; if (!name) return;
    var v = get(k);
    if (v === KEYS[k].default) root.removeAttribute(name); else root.setAttribute(name, v);
  }
  // the settings that change the colors the temperature is mixed into
  var COLOR = ['fo-theme', 'fo-mode', 'fo-rg', 'fo-temp'];
  function apply(k) { applyAttr(k); if (COLOR.indexOf(k) >= 0) paint(); }
  function applyAll() { Object.keys(KEYS).forEach(applyAttr); paint(); }

  /* ---- color temperature ----
   * Tints the seven neutral tokens, then lifts text back to 7:1 and graphics to 3:1, as inline
   * overrides on <html>. 6500K removes them. */

  var NEUTRAL = ['--fo-surface','--fo-surface-raised','--fo-surface-raised-2',
                 '--fo-border','--fo-text','--fo-text-muted','--fo-text-faint'];
  var TEXT = ['--fo-text','--fo-text-muted','--fo-text-faint','--fo-accent-text',
              '--fo-success','--fo-warning','--fo-danger',
              '--fo-nfl-accent-text','--fo-nba-accent-text','--fo-wnba-accent-text','--fo-mlb-accent-text'];
  var GRAPHIC = ['--fo-accent','--fo-border-strong','--fo-focus','--fo-nfl-accent','--fo-nba-accent','--fo-wnba-accent','--fo-mlb-accent'];
  var TOUCHED = NEUTRAL.concat(TEXT, GRAPHIC);

  var clamp = function(v,a,b){ return Math.max(a, Math.min(b, v)); };
  function parseOk(str){
    var m = /oklch\(\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*\)/.exec(str || "");
    return m ? [parseFloat(m[1]), parseFloat(m[2]), parseFloat(m[3])] : null;
  }
  function lum(c){
    var hr = c[2]*Math.PI/180, a = c[1]*Math.cos(hr), b = c[1]*Math.sin(hr), L = c[0];
    var l_ = L + 0.3963377774*a + 0.2158037573*b;
    var m_ = L - 0.1055613458*a - 0.0638541728*b;
    var s_ = L - 0.0894841775*a - 1.2914855480*b;
    var l = l_*l_*l_, m = m_*m_*m_, s3 = s_*s_*s_;
    var r  = clamp( 4.0767416621*l - 3.3077115913*m + 0.2309699292*s3, 0, 1);
    var g  = clamp(-1.2684380046*l + 2.6097574011*m - 0.3413193965*s3, 0, 1);
    var bl = clamp(-0.0041960863*l - 0.7034186147*m + 1.7076147010*s3, 0, 1);
    return 0.2126*r + 0.7152*g + 0.0722*bl;
  }
  function ratio(c1, c2){
    var y1 = lum(c1), y2 = lum(c2);
    return (Math.max(y1,y2) + 0.05) / (Math.min(y1,y2) + 0.05);
  }
  function worst(fg, bgs){
    return Math.min.apply(null, bgs.map(function(b){ return ratio(fg, b); }));
  }
  function liftTo(fg, bgs, target, dark){
    if (worst(fg, bgs) >= target) return fg;
    var c = fg[1];
    for (var pass = 0; pass < 7; pass++){
      var a = fg[0], b = dark ? 1 : 0, best = null;
      for (var i = 0; i < 32; i++){
        var mid = (a + b) / 2;
        if (worst([mid, c, fg[2]], bgs) >= target){ best = mid; b = mid; } else a = mid;
      }
      if (best !== null) return [best, c, fg[2]];
      c *= 0.6;
    }
    return [dark ? 1 : 0, 0, fg[2]];
  }
  function warmOf(K){
    K = (K == null || isNaN(K)) ? 6500 : +K;
    // normalized either side of D65 so both extremes reach full strength
    var w = K <= 6500 ? (6500 - K) / 5500 : (6500 - K) / 3500;
    return Math.max(-1, Math.min(1, w));
  }
  function tempTint(c, w){
    if (!c || Math.abs(w) < 0.001) return c;
    var mag = Math.abs(w), target = w > 0 ? 62 : 248, pull = mag * 0.78;
    var taper = Math.max(0, 1 - Math.abs(c[0] - 0.5) * 1.3);
    var tc = c[1] + mag * 0.013 * (0.35 + taper);
    // mix in the chroma plane, not round the hue circle: the short way
    // round took a cool pull from an amber base through magenta
    var rad = Math.PI / 180;
    var a = c[1]*Math.cos(c[2]*rad)*(1-pull) + tc*Math.cos(target*rad)*pull;
    var b = c[1]*Math.sin(c[2]*rad)*(1-pull) + tc*Math.sin(target*rad)*pull;
    return [c[0], Math.sqrt(a*a + b*b), (Math.atan2(b, a)/rad + 360) % 360];
  }

  function fmt(c) {
    return 'oklch(' + c[0].toFixed(4) + ' ' + c[1].toFixed(4) + ' ' + c[2].toFixed(1) + ')';
  }

  function paint() {
    TOUCHED.forEach(function (k) { root.style.removeProperty(k); });
    var w = warmOf(get('fo-temp'));
    if (Math.abs(w) < 0.001) return;
    var cs = window.getComputedStyle(root), changed = {};
    var token = function (k) { return changed[k] || parseOk(cs.getPropertyValue(k)); };
    NEUTRAL.forEach(function (k) { var c = tempTint(token(k), w); if (c) changed[k] = c; });
    var bgs = [token('--fo-surface'), token('--fo-surface-raised'), token('--fo-surface-raised-2')];
    if (bgs.some(function (b) { return !b; })) return;
    var dark = bgs[0][0] < 0.5;
    function floor(k, target) {
      var c = token(k); if (!c) return;
      var n = liftTo(c, bgs, target, dark); if (n !== c) changed[k] = n;
    }
    TEXT.forEach(function (k) { floor(k, 7); });
    GRAPHIC.forEach(function (k) { floor(k, 3); });
    // keep text, muted and faint 0.05 lightness apart
    var dir = dark ? 1 : -1, f = token('--fo-text-faint'), m = token('--fo-text-muted'), t = token('--fo-text');
    if (f && m && t) {
      if (dir * (m[0] - f[0]) < 0.05) changed['--fo-text-muted'] = m = [Math.max(0, Math.min(1, f[0] + dir * 0.05)), m[1], m[2]];
      if (dir * (t[0] - m[0]) < 0.05) changed['--fo-text'] = [Math.max(0, Math.min(1, m[0] + dir * 0.05)), t[1], t[2]];
    }
    var fb = bgs, fc = token('--fo-focus');
    if (fc && worst(fc, fb) < 3) { var best = null, bw = -1, bd = 9;
      for (var i = 0; i <= 400; i++) { var cand = [i / 400, fc[1], fc[2]], cr = worst(cand, fb), d = Math.abs(cand[0] - fc[0]);
        if (cr >= 3 ? (bw < 3 || d < bd) : (bw < 3 && cr > bw)) { best = cand; bw = cr; bd = d; } }
      changed['--fo-focus'] = best; }
    for (var k in changed) root.style.setProperty(k, fmt(changed[k]));
  }

  /* ---- start ---- */

  applyAll();
  window.foSettings = { get: get, set: set, reset: reset };

  // another tab changed a setting; key is null when it cleared all storage
  window.addEventListener('storage', function (e) {
    if (e.key === null) { unsaved = {}; applyAll(); announce(null); return; }
    if (!has(KEYS, e.key) || KEYS[e.key].external) return;
    delete unsaved[e.key];
    apply(e.key);
    announce(e.key);
  });
  // a page restored by the Back button was not told what changed while it was away
  window.addEventListener('pageshow', function (e) { if (e.persisted) { applyAll(); announce(null); } });
  // repeats the tint in case a stylesheet arrived after this script
  window.addEventListener('load', paint);
  ['(prefers-contrast: more)', '(prefers-color-scheme: dark)'].forEach(function (q) {
    var mq = window.matchMedia ? window.matchMedia(q) : {};
    // older browsers only have addListener; an error here would stop the rest of the script
    if (mq.addEventListener) mq.addEventListener('change', paint);
    else if (mq.addListener) mq.addListener(paint);
  });
  // for listeners that were here first (fo-switcher.js loads this file when the page did not)
  announce(null);
})();
