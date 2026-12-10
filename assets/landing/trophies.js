/*
 * League-card trophies (front-office#311). Each card shows its trophy as a small still
 * (assets/trophies/<sport>-still-144.webp, lazy-loaded). Where motion is allowed, the
 * card's short turntable loop plays while the card is hovered or has focus, and pauses
 * when it does not. The clip is only requested the first time it is needed, and never
 * when the system asks for reduced motion or the footer's motion button is off
 * (html[data-motion="off"], set by assets/fo-switcher.js); CSS hides the video then too.
 */
(function () {
  'use strict';
  if (typeof document === 'undefined') return;
  var reduce = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : { matches: false };

  function stillOnly() {
    return reduce.matches || document.documentElement.dataset.motion === 'off';
  }

  function init() {
    var cards = document.querySelectorAll('nav[aria-label="Leagues"] .card');
    Array.prototype.forEach.call(cards, function (card) {
      var video = card.querySelector('.card-trophy video');
      if (!video) return;
      video.addEventListener('playing', function () { video.classList.add('is-playing'); });
      function stop() {
        video.pause();
        video.classList.remove('is-playing');
      }
      function play() {
        if (stillOnly()) return;
        if (!video.getAttribute('src')) video.setAttribute('src', video.getAttribute('data-src'));
        var p = video.play();
        if (p && p.catch) p.catch(function () { stop(); });
      }
      card.addEventListener('pointerenter', play);
      card.addEventListener('pointerleave', function () { if (!card.contains(document.activeElement)) stop(); });
      card.addEventListener('focusin', play);
      card.addEventListener('focusout', function (e) { if (!card.contains(e.relatedTarget)) stop(); });
    });
    // The visitor switched motion off (or the system setting changed) mid-visit: stop at once.
    function onMotionChange() {
      if (!stillOnly()) return;
      Array.prototype.forEach.call(document.querySelectorAll('.card-trophy video'), function (v) {
        v.pause();
        v.classList.remove('is-playing');
      });
    }
    if (reduce.addEventListener) reduce.addEventListener('change', onMotionChange);
    new MutationObserver(onMotionChange).observe(document.documentElement, { attributes: true, attributeFilter: ['data-motion'] });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();
})();
