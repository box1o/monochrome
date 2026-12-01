/** Theme-aware running-app cards for the authenticated Monochrome PC controller. */
class MonoPcApplications extends HTMLElement {
  constructor() {
    super();
    this.attachShadow({ mode: "open" });
    this._signature = "";
    this._pending = new Set();
  }

  setConfig(config) {
    const columns = config.columns ?? 3;
    if (!Number.isInteger(columns) || columns < 1 || columns > 6) {
      throw new Error("columns must be between 1 and 6");
    }
    this._config = {
      entity: "sensor.skidsteer_pc",
      script: "skidsteer_close_application",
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

  getCardSize() { return 3; }
  getGridOptions() { return { columns: 12, rows: "auto" }; }

  _name(app) {
    return { "org.telegram.desktop": "telegram" }[app] ?? app;
  }

  _render() {
    if (!this._config || !this._hass) return;
    const state = this._hass.states[this._config.entity];
    const online = state?.state === "online";
    const apps = online && Array.isArray(state.attributes.applications)
      ? state.attributes.applications.filter(app => typeof app === "string") : [];
    const signature = JSON.stringify([online, apps, this._config]);
    if (signature === this._signature) return;
    this._signature = signature;
    const root = this.shadowRoot;
    root.replaceChildren();
    const style = document.createElement("style");
    style.textContent = `
      :host { display: block; color: var(--primary-text-color); }
      .grid { display: grid; gap: 8px; }
      ha-card { position: relative; display: grid; place-items: center;
        aspect-ratio: 1; min-width: 0; border-radius: 18px;
        background: var(--ha-card-background, var(--card-background-color));
        border: 1px solid var(--ha-card-border-color, var(--divider-color));
        box-shadow: var(--ha-card-box-shadow, none); }
      .name { padding: 30px 12px; text-align: center; font-size: 14px;
        font-weight: 500; overflow-wrap: anywhere; }
      button { position: absolute; top: 5px; right: 5px; width: 32px;
        height: 32px; border: 0; border-radius: 50%; background: transparent;
        color: var(--secondary-text-color); font: 24px/1 sans-serif; cursor: pointer; }
      button:hover, button:focus-visible { background: var(--secondary-background-color);
        color: var(--primary-text-color); }
      button:focus-visible { outline: 2px solid var(--primary-color); }
      button:disabled { opacity: .4; cursor: wait; }
      .message { color: var(--secondary-text-color); font-size: 13px; margin: 8px 0; }
      .error { color: var(--error-color); }
    `;
    root.append(style);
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

  async _close(app, button) {
    if (this._pending.has(app)) return;
    this._pending.add(app);
    button.disabled = true;
    this._message.textContent = "";
    this._message.className = "message";
    try {
      await this._hass.callService("script", this._config.script, { application: app });
      this._message.textContent = "close requested";
    } catch {
      this._message.className = "message error";
      this._message.textContent = "could not close application; refresh and try again";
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
window.customCards.push({ type: "mono-pc-applications", name: "PC applications", description: "Running apps with normal-close buttons" });
