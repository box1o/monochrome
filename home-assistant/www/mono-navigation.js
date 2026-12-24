import './mono-more-info.js?v=7';

// This dedicated landscape kiosk intentionally draws beneath the camera cutout.
// Scope safe-area overrides to its routes; regular dashboards retain HA defaults.
const kioskEdgeStyle = document.createElement('style');
kioskEdgeStyle.textContent = `html[data-mono-kiosk-edges],
html[data-mono-kiosk-edges] body,
html[data-mono-kiosk-edges] home-assistant {
  --safe-area-inset-left: 0px !important;
  --safe-area-inset-right: 0px !important;
  --safe-area-inset-top: 0px !important;
  --safe-area-inset-bottom: 0px !important;
}`;
document.head.append(kioskEdgeStyle);
function updateKioskEdges() {
  document.documentElement.toggleAttribute(
    'data-mono-kiosk-edges',
    /^\/dashboard-kiosk(\/|$)/.test(location.pathname),
  );
}
window.addEventListener('location-changed', updateKioskEdges);
window.addEventListener('popstate', updateKioskEdges);
updateKioskEdges();

// Compact back navigation for the dedicated dashboard subviews.
// Uses a real link so keyboard navigation and open-in-new-tab still work.
class MonoDashboardBack extends HTMLElement {
  connectedCallback() {
    if (this.shadowRoot) return;
    const root = this.attachShadow({ mode: 'open' });
    root.innerHTML = `<style>
      :host { position: fixed; z-index: 1000; left: max(8px, env(safe-area-inset-left));
        top: var(--mono-back-top, 8px); }
      a { display: grid; place-items: center; width: 40px; height: 40px;
        border-radius: 50%; color: var(--primary-text-color, #eee);
        background: var(--ha-card-background, var(--card-background-color, #202020));
        box-shadow: 0 2px 5px #0004; text-decoration: none; }
      a:hover { filter: brightness(1.15); }
      a:focus-visible { outline: 2px solid var(--primary-color); outline-offset: 2px; }
      svg { width: 22px; height: 22px; fill: currentColor; }
    </style><a aria-label="back to dashboard" title="back to dashboard">
      <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M20 11H7.83l5.59-5.59L12 4l-8 8 8 8 1.42-1.41L7.83 13H20z"/></svg>
    </a>`;
    this.link = root.querySelector('a');
    this.link.addEventListener('click', (event) => {
      if (event.button !== 0 || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey)
        return;
      event.preventDefault();
      history.pushState(null, '', this.link.getAttribute('href'));
      window.dispatchEvent(new Event('location-changed'));
    });
  }
  update(path, kiosk) {
    this.link.href = path;
    this.style.setProperty(
      '--mono-back-top',
      kiosk ? '64px' : 'calc(128px + env(safe-area-inset-top))',
    );
  }
}
if (!customElements.get('mono-dashboard-back'))
  customElements.define('mono-dashboard-back', MonoDashboardBack);
const back = document.createElement('mono-dashboard-back');
function reserveCalendarBackSpace(attempt = 0) {
  if (!location.pathname.endsWith('/calendar')) return;
  function find(root) {
    const card = root.querySelector('atomic-calendar-revive, ha-full-calendar');
    if (card) return card;
    for (const element of root.querySelectorAll('*')) {
      if (element.shadowRoot) {
        const found = find(element.shadowRoot);
        if (found) return found;
      }
    }
  }
  const root = find(document)?.shadowRoot;
  if (root) {
    const zoom = Number(getComputedStyle(document.documentElement).zoom) || 1;
    const kiosk = location.pathname.startsWith('/dashboard-kiosk/');
    root.host.style.setProperty(
      '--mono-calendar-viewport',
      `${(innerHeight - (kiosk ? 0 : 64)) / zoom}px`,
    );
    if (root.host.tagName === 'HA-FULL-CALENDAR') {
      const height = (innerHeight - (kiosk ? 0 : 64)) / zoom - 8;
      root.host.style.setProperty('height', `${height}px`, 'important');
      root.host.style.setProperty('max-height', 'none', 'important');
      const calendar = root.querySelector('#calendar');
      const header = root.querySelector('.header');
      if (calendar && header) {
        root.host.style.setProperty(
          '--calendar-height',
          `${Math.max(180, height - header.offsetHeight - 32)}px`,
          'important',
        );
      }
    }

    {
      root.querySelector('#mono-back-clearance')?.remove();
      const style = document.createElement('style');
      style.id = 'mono-back-clearance';
      style.textContent = `
        :host {
          --ha-color-fill-primary-normal-resting: color-mix(in srgb, var(--primary-color) 18%, var(--card-background-color));
          --ha-color-fill-primary-normal-hover: color-mix(in srgb, var(--primary-color) 28%, var(--card-background-color));
          --ha-color-fill-primary-normal-active: color-mix(in srgb, var(--primary-color) 38%, var(--card-background-color));
          --ha-color-fill-primary-loud-resting: var(--primary-color);
          --ha-color-fill-primary-loud-hover: var(--primary-color);
          --ha-color-fill-primary-loud-active: var(--primary-color);
          --ha-color-on-primary-normal: var(--primary-color);
          --ha-color-on-primary-loud: var(--text-primary-color);
          --wa-color-brand-fill-loud: var(--primary-color);
          --wa-color-brand-fill-normal: color-mix(in srgb, var(--primary-color) 18%, var(--card-background-color));
          --wa-color-brand-on-normal: var(--primary-color);
          --wa-color-brand-on-loud: var(--text-primary-color);
          --wa-color-fill-loud: var(--primary-color);
          --wa-color-fill-normal: color-mix(in srgb, var(--primary-color) 18%, var(--card-background-color));
          --wa-color-on-loud: var(--text-primary-color);
          --wa-color-on-normal: var(--primary-color);
        }
        :host(.is-panel) { display: block; box-sizing: border-box; }
        .header { margin-inline-start: 0; padding: 12px 24px !important; box-sizing: border-box; }
        #calendar { margin-inline-start: 48px; min-height: 0; }
      `;
      root.appendChild(style);
    }
  } else if (attempt < 10) {
    setTimeout(() => reserveCalendarBackSpace(attempt + 1), 200);
  }
}
function updateBack() {
  const match = location.pathname.match(/^\/(dashboard-kiosk|dashboard-overview)\/([^/]+)\/?$/);
  if (!match || match[2] === 'home') {
    back.remove();
    return;
  }
  if (!back.isConnected) document.body.appendChild(back);
  reserveCalendarBackSpace();
  back.update(
    `/${match[1]}/home${match[1] === 'dashboard-kiosk' ? '?kiosk' : ''}`,
    match[1] === 'dashboard-kiosk',
  );
}
window.addEventListener('location-changed', updateBack);
window.addEventListener('popstate', updateBack);
window.addEventListener('resize', updateBack);
updateBack();
new MutationObserver(() => reserveCalendarBackSpace()).observe(document.documentElement, {
  attributes: true,
  attributeFilter: ['style'],
});

// A compact themed launcher using the official Home Assistant Google Calendar asset.
class MonoCalendarLauncher extends HTMLElement {
  setConfig(config) {
    this.config = config;
  }
  getCardSize() {
    return 1;
  }
  getGridOptions() {
    return { columns: 6, rows: 1 };
  }
  connectedCallback() {
    if (this.shadowRoot) return;
    const root = this.attachShadow({ mode: 'open' });
    root.innerHTML = `<style>
      :host { display: block; height: 100%; }
      ha-card { height: 100%; overflow: hidden; }
      a { display: flex; align-items: center; justify-content: flex-start; gap: 12px; padding: 12px; color: var(--primary-text-color); font: inherit; box-sizing: border-box;
        width: 100%; height: 100%; min-height: 48px; text-decoration: none; }
      a:hover { background: var(--secondary-background-color); }
      a:focus-visible { outline: 2px solid var(--primary-color); outline-offset: -2px; }
      ha-icon { --mdc-icon-size: 32px; }
      span { font-size: 14px; font-weight: 500; }
    </style><ha-card><a aria-label="open calendar" title="calendar"><ha-icon icon="mdi:calendar-month-outline"></ha-icon><span>calendar</span></a></ha-card>`;
    const link = root.querySelector('a');
    link.href = this.config.path;
    link.addEventListener('click', (event) => {
      if (event.button !== 0 || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey)
        return;
      event.preventDefault();
      history.pushState(null, '', this.config.path);
      window.dispatchEvent(new Event('location-changed'));
    });
  }
}
if (!customElements.get('mono-calendar-launcher'))
  customElements.define('mono-calendar-launcher', MonoCalendarLauncher);

// An actionable in-dashboard suggestion. It never performs a light action on render.
class MonoLightSuggestion extends HTMLElement {
  setConfig() {}
  set hass(value) {
    this._hass = value;
  }
  getCardSize() {
    return 0;
  }
  connectedCallback() {
    if (this.shadowRoot) return;
    const root = this.attachShadow({ mode: 'open' });
    root.innerHTML = `<style>
      :host { position: fixed; right: 16px; bottom: 16px; z-index: 6;
        width: min(360px, calc(100vw - 32px)); color: var(--primary-text-color);
        font-family: var(--ha-font-family-body, sans-serif); }
      article { padding: 16px; border-radius: 24px;
        background: var(--ha-card-background, var(--card-background-color, #202020));
        border: 1px solid var(--divider-color); box-shadow: 0 6px 24px #0006; }
      header { display: flex; align-items: center; gap: 8px; color: var(--secondary-text-color); font-size: 12px; }
      ha-icon { color: var(--primary-color); --mdc-icon-size: 20px; }
      .close { margin-left: auto; border: 0; background: transparent;
        color: inherit; width: 32px; height: 32px; border-radius: 50%; cursor: pointer; font-size: 22px; }
      h3 { margin: 8px 0 4px; font-size: 16px; font-weight: 600; }
      p { margin: 0; font-size: 14px; line-height: 1.4; color: var(--secondary-text-color); }
      footer { margin-top: 14px; display: flex; justify-content: flex-end; gap: 8px; }
      footer button { border: 0; min-height: 40px; padding: 8px 18px; border-radius: 24px;
        color: var(--primary-color); background: transparent; font: inherit; font-size: 14px; font-weight: 500; cursor: pointer; }
      footer .accept { background: color-mix(in srgb, var(--primary-color) 18%, transparent); }
      button:hover { background: color-mix(in srgb, var(--primary-color) 25%, transparent); }
      button:focus-visible { outline: 2px solid var(--primary-color); outline-offset: 2px; }
      button:disabled { opacity: .5; cursor: wait; }
      .error { margin-top: 8px; color: var(--error-color); }
    </style><article role="region" aria-label="lab light suggestion" aria-live="polite">
      <header><ha-icon icon="mdi:lightbulb-auto-outline"></ha-icon><span>lab · light suggestion</span><button class="close" aria-label="dismiss suggestion" title="dismiss">×</button></header>
      <h3>it’s dark in the lab</h3><p>turn on the lab lamp?</p>
      <footer><button class="dismiss">dismiss</button><button class="accept">turn on</button></footer>
      <p class="error" role="status" hidden></p>
    </article>`;
    root
      .querySelector('.accept')
      .addEventListener('click', () => this.run('lab_light_prompt_accept'));
    for (const selector of ['.dismiss', '.close'])
      root
        .querySelector(selector)
        .addEventListener('click', () => this.run('lab_light_prompt_dismiss'));
  }
  async run(action) {
    if (this.busy || !this._hass) return;
    this.busy = true;
    const buttons = this.shadowRoot.querySelectorAll('button');
    for (const button of buttons) button.disabled = true;
    const error = this.shadowRoot.querySelector('.error');
    error.hidden = true;
    try {
      await this._hass.callService('script', action);
    } catch {
      error.textContent = 'couldn’t send the action. please try again.';
      error.hidden = false;
    } finally {
      this.busy = false;
      for (const button of buttons) button.disabled = false;
    }
  }
}
if (!customElements.get('mono-light-suggestion'))
  customElements.define('mono-light-suggestion', MonoLightSuggestion);
