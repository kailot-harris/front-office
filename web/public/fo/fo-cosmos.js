/* Front Office: the "cosmos" shimmer from the Design Studio (v12.2 preview, Flair > Cosmos on,
 * intensity 70%). Hand-ported: the studio export does not include it.
 *
 * A soft accent bloom drifts in the bottom-left corner of the window and 46 stars twinkle
 * over it. A click anywhere pushes every star away from the pointer (inverse-square, capped),
 * then a weak spring pulls each one to a freshly drawn spot, so the field rearranges rather
 * than springing back. Constants match the studio's starfield.
 *
 * Decorative only: aria-hidden, behind the content, never takes pointer events or calls
 * preventDefault. Stops with the footer pause button (data-motion="off" on <html>) and
 * under prefers-reduced-motion; the CSS pauses the twinkle and drift in the same cases.
 */
(function () {
  if (typeof document === 'undefined') return;
  var NS = 'http://www.w3.org/2000/svg';
  var N = 46;

  function seeded(seed) {
    var x = seed;
    return function () { x = (x * 1103515245 + 12345) & 0x7fffffff; return x / 0x7fffffff; };
  }

  function init() {
    if (document.querySelector('.fo-cosmos')) return;
    var box = document.createElement('div');
    box.className = 'fo-cosmos';
    box.setAttribute('aria-hidden', 'true');
    box.innerHTML = '<div class="fo-cosmos__in"><div class="fo-cosmos__bloom"></div></div>';
    var inner = box.firstChild;
    var svg = document.createElementNS(NS, 'svg');
    svg.setAttribute('aria-hidden', 'true');
    svg.setAttribute('focusable', 'false');
    inner.appendChild(svg);

    var r = seeded(991), list = [];
    // Weighted toward the bottom-left corner, like a horizon glow.
    function place() { return [Math.pow(r(), 1.5) * 100, 100 - Math.pow(r(), 1.6) * 100]; }
    for (var i = 0; i < N; i++) {
      var p = place(), el = document.createElementNS(NS, 'circle');
      el.setAttribute('r', (0.5 + r() * 1.5).toFixed(2));
      if (i % 7 === 0) el.setAttribute('class', 'fo-cosmos__accent');
      el.style.animationDelay = '-' + (r() * 5.5).toFixed(2) + 's';
      el.setAttribute('cx', p[0].toFixed(2) + '%');
      el.setAttribute('cy', p[1].toFixed(2) + '%');
      svg.appendChild(el);
      list.push({ x: p[0], y: p[1], tx: p[0], ty: p[1], vx: 0, vy: 0, el: el });
    }
    document.body.insertBefore(box, document.body.firstChild);

    var reduced = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : { matches: false };
    function still() { return reduced.matches || document.documentElement.dataset.motion === 'off'; }

    var raf = 0;
    function frame() {
      var moving = false;
      for (var j = 0; j < list.length; j++) {
        var s = list[j];
        s.vx = (s.vx + (s.tx - s.x) * 0.016) * 0.91;
        s.vy = (s.vy + (s.ty - s.y) * 0.016) * 0.91;
        s.x += s.vx; s.y += s.vy;
        s.el.setAttribute('cx', s.x.toFixed(2) + '%');
        s.el.setAttribute('cy', s.y.toFixed(2) + '%');
        if (Math.abs(s.vx) + Math.abs(s.vy) > 0.012 ||
            Math.abs(s.tx - s.x) + Math.abs(s.ty - s.y) > 0.25) moving = true;
      }
      raf = moving && !still() ? requestAnimationFrame(frame) : 0;
    }

    function scatter(cx, cy) {
      for (var j = 0; j < list.length; j++) {
        var s = list[j];
        var dx = s.x - cx, dy = s.y - cy;
        var d = Math.max(Math.sqrt(dx * dx + dy * dy), 3);
        var f = Math.min(260 / (d * d), 9);   // inverse-square, capped
        s.vx += (dx / d) * f;
        s.vy += (dy / d) * f;
        var p2 = place();                     // rearrange, don't rebound
        s.tx = p2[0]; s.ty = p2[1];
      }
      if (!raf) raf = requestAnimationFrame(frame);
    }

    // Capture phase so clicks that other handlers stop still reach the field.
    document.addEventListener('click', function (e) {
      if (still()) return;
      if (e.target.closest && e.target.closest('input, select, textarea, label, .fo-temp-reset')) return;
      var b = box.getBoundingClientRect();
      if (!b.width || !b.height) return;
      scatter((e.clientX - b.left) / b.width * 100, (e.clientY - b.top) / b.height * 100);
    }, true);
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();
})();
