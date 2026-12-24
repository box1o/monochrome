/** Responsive combined layout; controls remain native Home Assistant cards. */
class MonoPcLayout extends HTMLElement {
  constructor() {
    super();
    this.attachShadow({ mode: 'open' });
    this._cards = [];
    this._generation = 0;
  }

  setConfig(config) {
    if (!Array.isArray(config.cards)) throw new Error('cards must be an array');
    this._config = config;
    this._build();
  }

  set hass(hass) {
    this._hass = hass;
    for (const card of this._cards) card.hass = hass;
  }

  getCardSize() { return 12; }
  getGridOptions() { return { columns: 'full', rows: 'auto' }; }

  async _build() {
    const generation = ++this._generation;
    try {
      const helpers = await window.loadCardHelpers();
      if (generation !== this._generation) return;
      const style = document.createElement('style');
      style.textContent = `
        :host { display:block; --state-icon-color:var(--secondary-text-color);
          --paper-item-icon-color:var(--secondary-text-color); }
        .layout { display:grid; grid-template-columns:repeat(2,minmax(0,1fr));
          gap:20px; max-width:1040px; margin:0 auto; padding:8px;
          align-items:start; }
        .group { min-width:0; }
        @media(max-width:700px) {
          .layout { grid-template-columns:minmax(0,1fr); gap:16px; padding:0; }
        }
      `;
      const layout = document.createElement('div');
      layout.className = 'layout';
      this._cards = this._config.cards.map(config => {
        const card = helpers.createCardElement(config);
        const group = document.createElement('section');
        group.className = 'group';
        group.append(card);
        layout.append(group);
        if (this._hass) card.hass = this._hass;
        return card;
      });
      this.shadowRoot.replaceChildren(style, layout);
    } catch {
      if (generation === this._generation) this.shadowRoot.textContent = 'Unable to load computer controls.';
    }
  }
}
if (!customElements.get('mono-pc-layout')) customElements.define('mono-pc-layout', MonoPcLayout);
