/** Theme-aware running-app cards for the authenticated Monochrome PC controller. */
class MonoPcApplications extends HTMLElement {
  constructor() {
    super();
    this.attachShadow({ mode: "open" });
    this._signature = "";
    this._pending = new Set();
    this._visibility = () => this._scheduleRefresh();
  }

  connectedCallback() {
    document.addEventListener('visibilitychange', this._visibility);
    this._scheduleRefresh();
  }

  disconnectedCallback() {
    document.removeEventListener('visibilitychange', this._visibility);
    clearTimeout(this._timer);
  }

  _scheduleRefresh() {
    clearTimeout(this._timer);
    if (!this.isConnected || document.hidden) return;
    this._timer = setTimeout(async () => {
      try {
        if (this.isConnected && !document.hidden && this._hass && this._config) {
          await this._hass.callService('homeassistant', 'update_entity', { entity_id: this._config.entity });
        }
      } catch { /* Normal entity availability represents connection failures. */ }
      finally { this._scheduleRefresh(); }
    }, 15000);
  }

  setConfig(config) {
    const columns = config.columns ?? 3;
    if (!Number.isInteger(columns) || columns < 1 || columns > 6) {
      throw new Error("columns must be between 1 and 6");
    }
    this._config = {
      entity: "sensor.skidsteer_pc",
      script: "skidsteer_close_application",
      launch_script: "skidsteer_launch_application",
      ...config,
      columns,
    };
    this._signature = "";
    this._render();
  }

  set hass(hass) {
    this._hass = hass;
    this._render();
  }

  getCardSize() {
    return 3;
  }
  getGridOptions() {
    return { columns: 12, rows: "auto" };
  }

  _name(app) {
    return { "org.telegram.desktop": "Telegram", chatgpt: "ChatGPT", zen: "Zen Browser" }[app] ?? app;
  }

  _render() {
    if (!this._config || !this._hass) return;
    const state = this._hass.states[this._config.entity];
    const online = state?.state === "online";
    const apps =
      online && Array.isArray(state.attributes.applications)
        ? state.attributes.applications.filter((app) => typeof app === "string")
        : [];
    const launchers = online && Array.isArray(state.attributes.launchers)
      ? state.attributes.launchers.filter(app => app && typeof app.id === 'string'
        && typeof app.name === 'string' && /^mdi:[a-z0-9-]+$/.test(app.icon)) : [];
    const signature = JSON.stringify([online, apps, launchers, this._config]);
    if (signature === this._signature) return;
    this._signature = signature;
    const root = this.shadowRoot;
    root.replaceChildren();
    const style = document.createElement("style");
    style.textContent = `
      :host { display: block; color: var(--primary-text-color); }
      .grid { display: grid; gap: 8px;
        grid-template-columns:repeat(auto-fill,minmax(110px,140px)) !important; }
      ha-card { position: relative; display: grid; place-items: center;
        aspect-ratio: 1; min-width: 0; border-radius: max(14px,var(--ha-card-border-radius, 14px));
        background: var(--ha-card-background, var(--card-background-color));
        border: 1px solid var(--ha-card-border-color, var(--divider-color));
        box-shadow: var(--ha-card-box-shadow, none); }
      .name { padding: 30px 12px; text-align: center; font-size: 14px;
        font-weight: 500; overflow-wrap: anywhere; }
      button.close { position: absolute; top: 5px; right: 5px; width: 32px;
        height: 32px; border: 0; border-radius: 50%; background: transparent;
        color: var(--secondary-text-color); font: 24px/1 sans-serif; cursor: pointer; }
      button:hover, button:focus-visible { background: var(--secondary-background-color);
        color: var(--primary-text-color); }
      button:focus-visible { outline: 2px solid var(--primary-color); }
      button:disabled { opacity: .4; cursor: wait; }
      h3 { font-size:13px; font-weight:500; color:var(--secondary-text-color); margin:16px 0 8px; }
      .launchers { display:grid; grid-template-columns:repeat(auto-fit,minmax(110px,1fr)); gap:8px; }
      .launch { display:flex; align-items:center; gap:10px; min-height:52px;
        padding:10px 12px; border:1px solid var(--divider-color); border-radius:14px;
        background:var(--ha-card-background,var(--card-background-color));
        color:var(--primary-text-color); font:inherit; font-size:14px; cursor:pointer; }
      .launch ha-icon { color:var(--primary-color); --mdc-icon-size:22px; }
      .message { color: var(--secondary-text-color); font-size: 13px; margin: 8px 0; }
      .error { color: var(--error-color); }
    `;
    root.append(style);
    if (launchers.length) {
      const heading = document.createElement('h3');
      heading.textContent = 'open application';
      const launchGrid = document.createElement('div');
      launchGrid.className = 'launchers';
      for (const app of launchers) {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = 'launch';
        button.disabled = this._pending.has('launch:' + app.id);
        const icon = document.createElement('ha-icon');
        icon.setAttribute('icon', app.icon);
        const name = document.createElement('span');
        name.textContent = app.name;
        button.append(icon, name);
        button.addEventListener('click', () => this._launch(app, button));
        launchGrid.append(button);
      }
      root.append(heading, launchGrid);
    }
    const runningHeading = document.createElement('h3');
    runningHeading.textContent = 'running · × requests a normal close';
    root.append(runningHeading);
    const grid = document.createElement("div");
    grid.className = "grid";
    grid.style.gridTemplateColumns = `repeat(${this._config.columns}, minmax(0, 1fr))`;
    for (const app of apps) {
      const card = document.createElement("ha-card");
      const name = document.createElement("span");
      name.className = "name";
      name.textContent = this._name(app);
      const close = document.createElement("button");
      close.type = "button";
      close.className = 'close';
      close.dataset.application = app;
      close.textContent = "×";
      close.setAttribute("aria-label", `close ${this._name(app)}`);
      close.title = `close ${this._name(app)}`;
      close.disabled = this._pending.has(app);
      close.addEventListener("click", () => this._close(app, close));
      card.append(name, close);
      grid.append(card);
    }
    root.append(grid);
    const message = document.createElement("p");
    message.className = "message";
    message.setAttribute("role", "status");
    if (!online) message.textContent = "pc unavailable";
    else if (!apps.length) message.textContent = "no running applications";
    root.append(message);
    this._message = message;
  }

  async _launch(app, button) {
    const key = 'launch:' + app.id;
    if (this._pending.has(key)) return;
    this._pending.add(key);
    button.disabled = true;
    this._message.className = 'message';
    this._message.textContent = `opening ${app.name}…`;
    try {
      await this._hass.callService('script', this._config.launch_script, { application: app.id });
      this._message.textContent = `${app.name} launch requested`;
    } catch {
      this._message.className = 'message error';
      this._message.textContent = 'Could not launch the app. Check that the desktop is signed in.';
    } finally {
      this._pending.delete(key);
      button.disabled = false;
    }
  }

  async _close(app, button) {
    if (this._pending.has(app)) return;
    this._pending.add(app);
    button.disabled = true;
    this._message.textContent = "";
    this._message.className = "message";
    try {
      await this._hass.callService("script", this._config.script, {
        application: app,
      });
      this._message.textContent = "close requested";
    } catch {
      this._message.className = "message error";
      this._message.textContent =
        "could not close application; refresh and try again";
    } finally {
      this._pending.delete(app);
      for (const current of this.shadowRoot.querySelectorAll("button")) {
        if (current.dataset.application === app) current.disabled = false;
      }
    }
  }
}

if (!customElements.get("mono-pc-applications")) {
  customElements.define("mono-pc-applications", MonoPcApplications);
}
window.customCards = window.customCards || [];
window.customCards.push({
  type: "mono-pc-applications",
  name: "PC applications",
  description: "Running apps with normal-close buttons",
});
