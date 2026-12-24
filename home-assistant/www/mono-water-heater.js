// Compact socket control. Scheduling remains in Home Assistant and the socket.
class MonoWaterHeater extends HTMLElement {
  setConfig(config) {
    this.config = {
      entity: 'switch.shared_socket',
      timer: 'input_boolean.water_heater_timer_mode',
      duration: 'input_number.water_heater_minutes',
      countdown: 'number.shared_socket_countdown',
      power: 'sensor.socket_socket_power',
      energy: 'sensor.bathroom_water_heater_monthly',
      ...config,
    };
    if (!this.shadowRoot) this.build();
  }
  getCardSize() {
    return 4;
  }
  getGridOptions() {
    return { columns: 12, rows: 4, min_columns: 6 };
  }
  connectedCallback() {
    clearInterval(this.tick);
    this.tick = setInterval(() => this.update(), 1000);
  }
  disconnectedCallback() {
    clearInterval(this.tick);
  }
  set hass(value) {
    this._hass = value;
    if (this.shadowRoot) {
      this.update();
      this.loadHistory();
    }
  }
  state(key) {
    return this._hass?.states[this.config[key]];
  }
  number(key) {
    const v = this.state(key)?.state;
    return v !== undefined &&
      !['unknown', 'unavailable', ''].includes(v) &&
      Number.isFinite(Number(v))
      ? Number(v)
      : null;
  }
  async action(domain, service, data) {
    if (this.busy) return;
    this.busy = true;
    this.error = '';
    this.update();
    try {
      await this._hass.callService(domain, service, data);
    } catch (e) {
      this.error = e?.message || 'command failed';
    } finally {
      this.busy = false;
      this.update();
    }
  }
  async loadHistory() {
    if (this.historyLoaded || !this._hass) return;
    this.historyLoaded = true;
    const start = new Date(Date.now() - 6 * 3600000).toISOString();
    try {
      const rows = await this._hass.callApi(
        'GET',
        `history/period/${start}?filter_entity_id=${encodeURIComponent(this.config.power)}&minimal_response&no_attributes`,
      );
      this.points = (rows[0] || [])
        .map((x) => ({ t: Date.parse(x.last_changed || x.last_updated), v: Number(x.state) }))
        .filter((x) => Number.isFinite(x.t) && Number.isFinite(x.v));
      this.drawGraph();
    } catch {
      this.points = [];
    }
  }
  build() {
    const root = this.attachShadow({ mode: 'open' });
    root.innerHTML = `<style>
      :host{display:block;position:relative;min-width:0;max-width:100%;color:var(--primary-text-color);--tone:#719bbb}*{box-sizing:border-box}
      ha-card{position:relative;overflow:hidden;display:block;width:100%;min-height:205px;height:205px;box-sizing:border-box;border-radius:var(--ha-card-border-radius,16px);border:var(--ha-card-border-width,1px) solid var(--ha-card-border-color,var(--divider-color));background:var(--ha-card-background,var(--card-background-color));transition:border-color .5s}
      ha-card.on{--tone:#d27c81}ha-card.on .area{opacity:.12}ha-card.on .line{opacity:.45}.wash{position:absolute;inset:0;background:transparent;pointer-events:none}.graph{position:absolute;inset:52px 0 0;width:100%;height:153px;pointer-events:none}.area{fill:var(--tone);opacity:.07}.line{fill:none;stroke:var(--tone);stroke-width:1.6;opacity:.25;vector-effect:non-scaling-stroke}
      .content{position:relative;padding:17px 18px;height:100%;display:flex;flex-direction:column;justify-content:space-between;gap:12px}.top,.bottom,.timer,.identity,.metrics{display:flex;align-items:center}.top,.bottom{justify-content:space-between;gap:14px}.identity{gap:12px;min-width:0}.title{font-size:var(--ha-font-size-m,14px);font-weight:var(--ha-font-weight-medium,500);white-space:nowrap}.status{font-size:11px;color:var(--secondary-text-color);margin-top:4px;display:flex;align-items:center;gap:5px}.dot{width:5px;height:5px;background:var(--tone);border-radius:50%}.heating .dot{animation:breathe 2.5s ease-in-out infinite}
      button,input{font:inherit;color:inherit}button{cursor:pointer;border:0;background:transparent;touch-action:manipulation}button:focus-visible,input:focus-visible{outline:2px solid var(--primary-color);outline-offset:3px}button:disabled{opacity:.45;cursor:wait}
      .power{width:45px;height:45px;border-radius:50%;display:grid;place-items:center;flex:none;background:var(--secondary-background-color);color:var(--secondary-text-color);transition:background .25s,color .25s}.on .power{background:color-mix(in srgb,var(--tone) 27%,var(--card-background-color));color:var(--tone)}ha-icon{--mdc-icon-size:21px}.details{width:28px;height:28px;color:var(--secondary-text-color);padding:0}
      .metrics{align-items:baseline;gap:8px}.watts{font-size:30px;font-weight:500;letter-spacing:-.8px;font-variant-numeric:tabular-nums}.watts small{font-size:13px;color:var(--secondary-text-color);letter-spacing:0}.energy{font-size:11px;color:var(--secondary-text-color);white-space:nowrap}.bottom{align-items:flex-end}.timer{gap:7px;background:transparent;border:1px solid var(--divider-color);border-radius:12px;padding:5px}
      .timer-toggle{border-radius:8px;width:30px;height:30px;display:grid;place-items:center;color:var(--secondary-text-color);padding:0}.timer-toggle[aria-checked=true]{background:color-mix(in srgb,var(--tone) 18%,transparent);color:var(--tone)}.timer-toggle ha-icon{--mdc-icon-size:19px}input{width:43px;background:transparent;border:0;text-align:center;font-size:14px;padding:4px 0;appearance:textfield;-moz-appearance:textfield}input::-webkit-inner-spin-button,input::-webkit-outer-spin-button{appearance:none;margin:0}.remaining{font-size:11px;color:var(--secondary-text-color);font-variant-numeric:tabular-nums;margin-top:5px;text-align:right}.energy-row{display:flex;align-items:center;gap:5px}.reset{display:grid;place-items:center;width:25px;height:25px;color:var(--secondary-text-color);padding:0}.reset ha-icon{--mdc-icon-size:15px}.right{flex:none}.error{position:absolute;bottom:2px;left:18px;right:18px;color:var(--error-color);font-size:10px}.error:empty{display:none}
      @keyframes breathe{50%{opacity:.35}}@media(prefers-reduced-motion:reduce){*{animation:none!important;transition:none!important}}@media(max-width:310px){.content{padding:14px}.title{font-size:13px}.energy{font-size:10px}.watts{font-size:25px}.identity{gap:8px}.timer{gap:2px}}
    </style><ha-card><div class="wash"></div><svg class="graph" viewBox="0 0 400 150" preserveAspectRatio="none" aria-hidden="true"><path class="area"/><path class="line"/></svg><div class="content">
      <div class="top"><div class="identity"><button class="power" aria-label="toggle water heater" title="on / off"><ha-icon icon="mdi:power"></ha-icon></button><div><div class="title">water heater</div></div></div><button class="details" aria-label="water heater details" title="details"><ha-icon icon="mdi:chevron-right"></ha-icon></button></div>
      <div class="bottom"><div><div class="metrics"><div class="watts"><span id="watts">—</span> <small>W</small></div></div><div class="energy-row"><div class="energy" id="energy" title="estimated energy this month; tracking began when enabled"></div><button class="reset" aria-label="reset monthly usage" title="reset monthly usage"><ha-icon icon="mdi:restart"></ha-icon></button></div></div><div class="right"><div class="timer"><button class="timer-toggle" role="switch" aria-label="auto-off timer" title="auto-off timer"><ha-icon icon="mdi:timer-outline"></ha-icon></button><input id="duration" type="number" min="5" max="240" step="5" aria-label="auto-off duration in minutes" title="minutes"/></div><div class="remaining" id="remaining"></div></div></div></div><div class="error" role="alert"></div></ha-card>`;
    this.nodes = Object.fromEntries([...root.querySelectorAll('[id]')].map((x) => [x.id, x]));
    root.querySelector('.power').onclick = () =>
      this.action('switch', 'toggle', { entity_id: this.config.entity });
    root.querySelector('.reset').onclick = () => {
      if (
        window.confirm(
          'Reset this month’s displayed usage to zero? Total energy history will be preserved.',
        )
      )
        this.action('utility_meter', 'calibrate', { entity_id: this.config.energy, value: 0 });
    };
    root.querySelector('.timer-toggle').onclick = () =>
      this.action('input_boolean', 'toggle', { entity_id: this.config.timer });
    this.nodes.duration.onchange = (e) => {
      const n = Number(e.target.value);
      if (n >= 5 && n <= 240 && n % 5 === 0)
        this.action('input_number', 'set_value', { entity_id: this.config.duration, value: n });
      else {
        this.error = '5–240 minutes · steps of 5';
        this.update();
      }
    };
    root.querySelector('.details').onclick = () =>
      this.dispatchEvent(
        new CustomEvent('hass-more-info', {
          detail: { entityId: this.config.entity },
          bubbles: true,
          composed: true,
        }),
      );
  }
  drawGraph() {
    if (!this.shadowRoot || !this.points?.length) return;
    const now = Date.now(),
      start = now - 6 * 3600000;
    const sorted = [...this.points].sort((a, b) => a.t - b.t);
    const p = sorted.filter((x) => x.t >= start);
    const previous = sorted.filter((x) => x.t < start).at(-1);
    if (previous) p.unshift({ t: start, v: previous.v });
    if (!p.length) return;
    p.push({ t: now, v: p.at(-1).v });
    const max = Math.max(50, ...p.map((x) => x.v));
    const pts = p.map((x) => [
      Math.max(0, Math.min(400, ((x.t - start) / (6 * 3600000)) * 400)),
      110 - (Math.max(0, x.v) / max) * 95,
    ]);
    const d = pts.map(([x, y], i) => `${i ? 'L' : 'M'}${x.toFixed(1)},${y.toFixed(1)}`).join(' ');
    this.shadowRoot.querySelector('.line').setAttribute('d', d);
    this.shadowRoot
      .querySelector('.area')
      .setAttribute('d', `${d} L${pts.at(-1)[0]},150 L${pts[0][0]},150 Z`);
  }
  update() {
    if (!this._hass || !this.nodes) return;
    const on = this.state('entity')?.state === 'on',
      online = ['on', 'off'].includes(this.state('entity')?.state),
      timed = this.state('timer')?.state === 'on';
    const power = this.number('power'),
      energy = this.number('energy'),
      minutes = this.number('duration') ?? 20,
      countdown = this.state('countdown'),
      raw = this.number('countdown');
    const age = countdown
      ? Math.max(0, (Date.now() - Date.parse(countdown.last_updated)) / 1000)
      : 0;
    const remaining = on && timed && raw !== null ? Math.max(0, Math.ceil(raw - age)) : 0;
    const card = this.shadowRoot.querySelector('ha-card');
    card.classList.toggle('on', on);
    card.classList.toggle('heating', on && power !== null && power > 10);
    this.shadowRoot
      .querySelector('.power')
      .setAttribute(
        'aria-label',
        !online
          ? 'water heater unavailable'
          : on
            ? 'turn water heater off'
            : 'turn water heater on',
      );
    this.nodes.watts.textContent = power === null ? '—' : Math.round(power).toLocaleString();
    this.nodes.energy.textContent =
      energy === null
        ? '— kWh'
        : `${energy.toLocaleString(undefined, { maximumFractionDigits: 2 })} kWh · this month`;
    this.nodes.remaining.textContent =
      on && timed && raw > 0
        ? remaining
          ? `${Math.floor(remaining / 60)}:${String(remaining % 60).padStart(2, '0')} left`
          : 'awaiting update'
        : '';
    this.shadowRoot.querySelector('.timer-toggle').setAttribute('aria-checked', String(timed));
    if (this.shadowRoot.activeElement !== this.nodes.duration) this.nodes.duration.value = minutes;
    this.shadowRoot.querySelector('.error').textContent = this.error || '';
    this.shadowRoot
      .querySelectorAll('button')
      .forEach((x) => (x.disabled = this.busy || (x.classList.contains('power') && !online)));
    const t = Date.parse(this.state('power')?.last_updated);
    if (power !== null && Number.isFinite(t) && t !== this.lastPowerTime) {
      this.lastPowerTime = t;
      this.points = this.points || [];
      this.points.push({ t, v: power });
      this.points = this.points.filter((x) => x.t > Date.now() - 6 * 3600000);
      this.drawGraph();
    }
  }
}
if (!customElements.get('mono-water-heater'))
  customElements.define('mono-water-heater', MonoWaterHeater);
window.customCards = window.customCards || [];
window.customCards.push({
  type: 'mono-water-heater',
  name: 'water heater',
  description: 'Compact power, graph and auto-off control.',
});
