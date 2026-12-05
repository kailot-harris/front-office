// Front Office theme switcher: the same footer controls as the landing page
// (front-office index.html). public/fo/fo-switcher.js binds them after load; this
// component only renders the markup, so it stays a server component.
import { THEMES } from '@/lib/themePalette';

// Applies the visitor's saved choices before first paint so the default theme
// never flashes. Same keys as the landing page's head script.
export const FO_HEAD_SCRIPT = `(function(){var r=document.documentElement;try{var t=localStorage.getItem('fo-theme'),m=localStorage.getItem('fo-mode'),i=localStorage.getItem('fo-icons'),v=localStorage.getItem('fo-motion');if(t)r.dataset.theme=t;if(m)r.dataset.mode=m;if(i)r.dataset.icons=i;if(v==='off')r.dataset.motion='off';}catch(e){}})();`;

export function FoThemeSwitcher() {
  return (
    <div className="fo-themes mt-4" role="group" aria-label="Colour theme">
      <div className="fo-hive">
        {THEMES.map((t) => (
          <button key={t.id} type="button" data-theme={t.id} title={t.name}>
            <span className="fo-aa" aria-hidden="true">Aa</span>
            <span className="sr-only">{t.name}</span>
          </button>
        ))}
      </div>
      <button type="button" className="fo-mode" title="Light or dark">
        <svg className="fo-ic fo-ic-moon" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
          <path d="M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.5z" />
        </svg>
        <svg className="fo-ic fo-ic-sun" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
          <circle cx="12" cy="12" r="4.2" />
          <path d="M12 3v2M12 19v2M3 12h2M19 12h2M5.6 5.6l1.4 1.4M17 17l1.4 1.4M18.4 5.6L17 7M7 17l-1.4 1.4" />
        </svg>
        <span className="sr-only">Light or dark</span>
      </button>
      <button type="button" className="fo-motion" title="Pause or play motion">
        <svg className="fo-ic fo-ic-pause" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
          <path d="M9 6v12M15 6v12" />
        </svg>
        <svg className="fo-ic fo-ic-play" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
          <path d="M9 6l9 6-9 6z" />
        </svg>
        <span className="sr-only">Pause motion</span>
      </button>
      <button type="button" className="fo-icons" title="Icon set">
        <svg className="fo-ic fo-ic-icons" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
          <rect x="4.5" y="4.5" width="6" height="6" rx="1.2" />
          <rect x="13.5" y="4.5" width="6" height="6" rx="1.2" />
          <rect x="4.5" y="13.5" width="6" height="6" rx="1.2" />
          <rect x="13.5" y="13.5" width="6" height="6" rx="1.2" />
        </svg>
        <svg className="fo-ic fo-ic-iconsoff" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
          <rect x="4.5" y="4.5" width="6" height="6" rx="1.2" />
          <rect x="13.5" y="13.5" width="6" height="6" rx="1.2" />
          <path d="M4 20L20 4" />
        </svg>
        <span className="fo-ic-n" aria-hidden="true"></span>
        <span className="sr-only">Icons</span>
      </button>
      <span className="fo-temp">
        <label className="sr-only" htmlFor="fo-temp">Colour temperature</label>
        <input id="fo-temp" type="range" min={1000} max={10000} step={50} defaultValue={6500} />
        <button type="button" className="fo-temp-reset" title="Reset colour temperature">6500K</button>
      </span>
    </div>
  );
}
