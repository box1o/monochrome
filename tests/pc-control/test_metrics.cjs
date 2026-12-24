const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const path = require("node:path");
const timers = new Map();
let nextTimer = 0;
let Card;
const document = {
  hidden: false,
  addEventListener() {},
  removeEventListener() {},
};
vm.runInNewContext(
  fs.readFileSync(
    path.join(__dirname, "../../scripts/pc-control/metrics-card.js"),
    "utf8",
  ),
  {
    HTMLElement: class {
      attachShadow() {}
    },
    document,
    customElements: {
      get() {},
      define(name, value) {
        Card = value;
      },
    },
    setTimeout(fn) {
      timers.set(++nextTimer, fn);
      return nextTimer;
    },
    clearTimeout(id) {
      timers.delete(id);
    },
  },
);
(async () => {
  const card = new Card();
  card._render = () => {};
  let requests = 0;
  card.setConfig({ service: "vk_metrics" });
  card.hass = {
    callWS: async () => {
      requests++;
      return { response: { status: 200, content: { memory_percent: 42 } } };
    },
  };
  assert.equal(requests, 0, "detached cards must not fetch");
  card.isConnected = true;
  document.hidden = true;
  card.connectedCallback();
  assert.equal(requests, 0, "hidden tabs must not fetch");
  document.hidden = false;
  card._visibility();
  await new Promise(setImmediate);
  assert.equal(requests, 1);
  assert.equal(timers.size, 1);
  card.hass = card._hass;
  assert.equal(requests, 1, "HA state updates must not cause extra requests");
  document.hidden = true;
  card._visibility();
  assert.equal(timers.size, 0, "hidden tabs must cancel refresh timers");
  document.hidden = false;
  card._visibility();
  await new Promise(setImmediate);
  assert.equal(requests, 2);
  card.isConnected = false;
  card.disconnectedCallback();
  assert.equal(timers.size, 0, "navigation must cancel refresh timers");
  await card._refresh();
  assert.equal(requests, 2);
  const visible = new Card();
  visible._render = () => {};
  visible.setConfig({service: "vk_metrics", status_entity: "sensor.vk_pc"});
  const calls = [];
  visible.isConnected = true;
  visible.hass = {callWS: async (request) => {
    calls.push(`${request.domain}.${request.service}`);
    return {response: {status: 200, content: {}}};
  }};
  await new Promise(setImmediate);
  assert.deepEqual(calls, ["homeassistant.update_entity", "rest_command.vk_metrics"]);
  visible.isConnected = false;
  visible.disconnectedCallback();
  assert.equal(timers.size, 0);
  console.log(
    "Metrics lifecycle: detached, hidden, resumed and navigation checks passed",
  );
})().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
