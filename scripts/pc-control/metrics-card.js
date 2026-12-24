/** On-demand host metrics. No requests while detached or the browser is hidden. */
class MonoPcMetrics extends HTMLElement {
  constructor() {
    super();
    this.attachShadow({ mode: "open" });
    this._visibility = () => {
      clearTimeout(this._timer);
      this._timer = null;
      if (!document.hidden) this._refresh();
    };
  }
  setConfig(config) {
    if (!/^[a-z0-9_]+_metrics$/.test(config.service || ""))
      throw new Error("A metrics service is required");
    this._config = config;
    this._render();
  }
  set hass(hass) {
    this._hass = hass;
    this._start();
  }
  connectedCallback() {
    document.addEventListener("visibilitychange", this._visibility);
    this._start();
  }
  disconnectedCallback() {
    document.removeEventListener("visibilitychange", this._visibility);
    clearTimeout(this._timer);
    this._timer = null;
  }
  getCardSize() {
    return 2;
  }
  _start() {
    if (!this._timer && !this._pending && !this._started) this._refresh();
  }
  async _refresh() {
    if (
      !this.isConnected ||
      document.hidden ||
      !this._hass ||
      !this._config ||
      this._pending
    )
      return;
    this._pending = true;
    this._started = true;
    try {
      if (this._config.status_entity) {
        await this._hass.callWS({
          type: "call_service",
          domain: "homeassistant",
          service: "update_entity",
          service_data: { entity_id: this._config.status_entity },
        });
      }
      const result = await this._hass.callWS({
        type: "call_service",
        domain: "rest_command",
        service: this._config.service,
        service_data: {},
        return_response: true,
      });
      const response = result.response;
      if (response?.status !== 200) throw new Error("Host unavailable");
      this._data =
        typeof response.content === "string"
          ? JSON.parse(response.content)
          : response.content;
      this._error = false;
    } catch {
      this._data = null;
      this._error = true;
    } finally {
      this._pending = false;
      if (this.isConnected) this._render();
      clearTimeout(this._timer);
      this._timer = null;
      this._started = false;
      if (this.isConnected && !document.hidden)
        this._timer = setTimeout(() => {
          this._timer = null;
          this._refresh();
        }, 15000);
    }
  }
  _render() {
    const root = this.shadowRoot;
    root.replaceChildren();
    const style = document.createElement("style");
    style.textContent = `:host{display:block} ha-card{padding:16px;background:var(--ha-card-background,var(--card-background-color));color:var(--primary-text-color);border-radius:var(--ha-card-border-radius,10px)}
      .grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:16px}
      .label{font-size:12px;color:var(--secondary-text-color);display:flex;align-items:center;gap:6px}
      [data-metric="cpu"]{--metric-color:var(--info-color)}
      [data-metric="ram"]{--metric-color:var(--warning-color)}
      [data-metric="disk"]{--metric-color:var(--success-color)}
      [data-metric="uptime"]{--metric-color:var(--secondary-text-color)}
      ha-icon{--mdc-icon-size:18px;color:var(--metric-color)}
      .value{font-size:20px;margin:6px 0 2px;font-variant-numeric:tabular-nums}
      .detail{font-size:12px;color:var(--secondary-text-color)}
      meter{display:block;width:100%;height:5px;margin-top:8px;accent-color:var(--metric-color)}
      meter::-webkit-meter-bar{background:var(--divider-color);border:0;border-radius:3px}
      meter::-webkit-meter-optimum-value{background:var(--metric-color);border-radius:3px}`;
    root.append(style);
    const card = document.createElement("ha-card");
    const grid = document.createElement("div");
    grid.className = "grid";
    const d = this._data;
    const pct = (n) => (Number.isFinite(n) ? `${n}%` : "—");
    const rows = [
      [
        "cpu",
        "mdi:chip",
        pct(d?.cpu_percent),
        d ? `load ${d.load_1m}` : "",
        d?.cpu_percent,
      ],
      [
        "ram",
        "mdi:memory",
        pct(d?.memory_percent),
        d ? `${d.memory_used_gib} / ${d.memory_total_gib} GiB` : "",
        d?.memory_percent,
      ],
      [
        "disk",
        "mdi:harddisk",
        pct(d?.disk_percent),
        d ? `${d.disk_free_gib} GiB free` : "",
        d?.disk_percent,
      ],
      [
        "uptime",
        "mdi:clock-outline",
        d ? `${d.uptime_hours} h` : "—",
        this._error ? "host unavailable" : "refreshes while open",
        null,
      ],
    ];
    for (const [label, icon, value, detail, level] of rows) {
      const cell = document.createElement("div");
      cell.dataset.metric = label;
      const title = document.createElement("div");
      title.className = "label";
      const image = document.createElement("ha-icon");
      image.setAttribute("icon", icon);
      title.append(image, document.createTextNode(label));
      cell.append(title);
      for (const [cls, text] of [
        ["value", value],
        ["detail", detail],
      ]) {
        const el = document.createElement("div");
        el.className = cls;
        el.textContent = text;
        cell.append(el);
      }
      if (Number.isFinite(level)) {
        const meter = document.createElement("meter");
        meter.min = 0;
        meter.max = 100;
        meter.value = level;
        meter.setAttribute("aria-label", `${label} usage`);
        cell.append(meter);
      }
      grid.append(cell);
    }
    card.append(grid);
    root.append(card);
  }
}
if (!customElements.get("mono-pc-metrics"))
  customElements.define("mono-pc-metrics", MonoPcMetrics);
