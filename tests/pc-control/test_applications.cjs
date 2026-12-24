const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const timers = new Map();
let next = 0, Card;
const document = { hidden: false, addEventListener() {}, removeEventListener() {} };
vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../../scripts/pc-control/applications-card.js'), 'utf8'), {
  HTMLElement: class { attachShadow() {} }, document, window: {},
  customElements: { get() {}, define(name, value) { Card = value; } },
  setTimeout(fn) { timers.set(++next, fn); return next; },
  clearTimeout(id) { timers.delete(id); },
});
(async () => {
  const card = new Card();
  card._render = () => {};
  let requests = 0;
  card.setConfig({ entity: 'sensor.skidsteer_pc' });
  card.hass = { callService: async () => { requests++; } };
  card.isConnected = false;
  card._scheduleRefresh();
  assert.equal(timers.size, 0);
  card.isConnected = true;
  card.connectedCallback();
  assert.equal(timers.size, 1);
  const [id, refresh] = [...timers][0];
  timers.delete(id);
  await refresh();
  assert.equal(requests, 1);
  assert.equal(timers.size, 1);
  document.hidden = true;
  card._visibility();
  assert.equal(timers.size, 0, 'hidden browser must stop refreshing');
  document.hidden = false;
  card._visibility();
  assert.equal(timers.size, 1);
  card.isConnected = false;
  card.disconnectedCallback();
  assert.equal(timers.size, 0, 'leaving Applications must stop refreshing');
  console.log('Applications lifecycle: visible, hidden and detached checks passed');
})().catch(error => { console.error(error); process.exitCode = 1; });
