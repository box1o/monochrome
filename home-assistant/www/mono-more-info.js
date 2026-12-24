// Present native entity controls as a viewport-sized sheet on our dashboards.
// No replacement controls, service calls, polling, or changes to other dialogs.
const styleId = 'mono-more-info-sheet';
const dashboardPath = /^\/dashboard-(kiosk|overview)(\/|$)/;

const contentStyle = `
  :host([data-mono-sheet]) .content-wrapper {
    flex: 1 1 0 !important;
    min-height: 0 !important;
    overflow: hidden !important;
  }
  :host([data-mono-sheet]) .content {
    flex: 1 1 0 !important;
    min-height: 0 !important;
    height: auto !important;
    max-height: none !important;
    overflow-y: auto !important;
    overscroll-behavior: contain;
    padding: 16px 20px 24px !important;
    box-sizing: border-box;
  }
`;

const dialogStyle = `
  :host([data-mono-sheet]) {
    --ha-dialog-header-title-font-size: 18px;
    --ha-dialog-surface-background: var(--ha-card-background, var(--card-background-color));
  }
  :host([data-mono-sheet]) wa-dialog::part(dialog),
  :host([data-mono-sheet]) .mdc-dialog__surface {
    position: fixed !important;
    inset: var(--mono-sheet-top) var(--mono-sheet-right) auto auto !important;
    margin: 0 !important;
    padding: 0 !important;
    transform: none !important;
    width: var(--mono-sheet-width) !important;
    min-width: var(--mono-sheet-width) !important;
    max-width: var(--mono-sheet-width) !important;
    height: var(--mono-sheet-height) !important;
    min-height: 0 !important;
    max-height: var(--mono-sheet-height) !important;
    box-sizing: border-box;
    border: 1px solid var(--divider-color, #333);
    border-radius: 18px !important;
    background: var(--ha-card-background, var(--card-background-color));
    box-shadow: 0 12px 40px rgb(0 0 0 / 35%);
    overflow: hidden;
    animation: mono-sheet-enter 180ms ease-out;
  }
  :host([data-mono-sheet]) wa-dialog::part(dialog)::backdrop {
    background: rgb(0 0 0 / 36%);
    backdrop-filter: none;
  }
  :host([data-mono-sheet]) .mdc-dialog__scrim {
    background: rgb(0 0 0 / 36%);
  }
  :host([data-mono-sheet]) .mdc-dialog__container {
    align-items: flex-start !important;
    justify-content: flex-end !important;
  }
  :host([data-mono-sheet]) wa-dialog::part(body) {
    flex: 1 1 0;
    min-height: 0;
  }
  :host([data-mono-sheet]) ha-dialog-header {
    flex-shrink: 0;
    border-bottom: 1px solid var(--divider-color, #333);
  }
  :host([data-mono-sheet]) .content-wrapper {
    flex: 1 1 0;
    min-height: 0;
    overflow: hidden;
  }
  :host([data-mono-sheet]) .body,
  :host([data-mono-sheet]) .mdc-dialog__content {
    padding: 0 !important;
    min-height: 0;
    overflow: hidden !important;
  }
  @keyframes mono-sheet-enter {
    from { opacity: 0; translate: 20px 0; }
    to { opacity: 1; translate: 0 0; }
  }
  @media (prefers-reduced-motion: reduce) {
    :host([data-mono-sheet]) wa-dialog::part(dialog) { animation: none; }
  }
`;

function installStyle(root, css) {
  if (root.getElementById(styleId)) return;
  const style = document.createElement('style');
  style.id = styleId;
  style.textContent = css;
  root.append(style);
}

let currentInfo;

function getInfo() {
  return currentInfo?.isConnected
    ? currentInfo
    : document.querySelector('home-assistant')?.shadowRoot?.querySelector('ha-more-info-dialog');
}

async function updateSheet() {
  const info = getInfo();
  if (!info) return;
  await info.updateComplete;
  const adaptive = info.shadowRoot?.querySelector('ha-adaptive-dialog');
  if (adaptive) {
    await customElements.whenDefined('ha-adaptive-dialog');
    // Native mobile mode uses a bottom sheet. Select the native dialog renderer
    // on these dashboards so one responsive side-sheet layout handles all screens.
    if (dashboardPath.test(location.pathname) && adaptive.mode === 'bottom-sheet') {
      adaptive.mode = 'dialog';
    }
    await adaptive.updateComplete;
  }
  // Older mobile frontend builds render ha-dialog directly (Material), while
  // current builds wrap its Web Awesome implementation in ha-adaptive-dialog.
  const dialog =
    adaptive?.shadowRoot?.querySelector('ha-dialog') ?? info.shadowRoot?.querySelector('ha-dialog');
  if (!dialog) return;
  await customElements.whenDefined('ha-dialog');
  await dialog.updateComplete;
  if (!dialog.shadowRoot) return;

  const enabled = dashboardPath.test(location.pathname);
  info.toggleAttribute('data-mono-sheet', enabled);
  dialog.toggleAttribute('data-mono-sheet', enabled);
  if (!enabled) return;
  installStyle(info.shadowRoot, contentStyle);
  installStyle(dialog.shadowRoot, dialogStyle);

  // VisualViewport includes the kiosk WebView's 80% initial scale.
  const viewport = window.visualViewport;
  const zoom = Number.parseFloat(getComputedStyle(document.documentElement).zoom) || 1;
  const width = (viewport?.width ?? innerWidth) / zoom;
  const height = (viewport?.height ?? innerHeight) / zoom;
  const gap = width < 600 ? 8 : 12;
  const values = {
    top: (viewport?.offsetTop ?? 0) / zoom + gap,
    right: gap,
    width: Math.min(440, width - gap * 2),
    height: Math.max(0, height - gap * 2),
  };
  for (const [key, value] of Object.entries(values)) {
    dialog.style.setProperty(`--mono-sheet-${key}`, `${value}px`);
  }
}

// Finish a dismissal gesture before closing the modal. Removing a touch target
// on pointer-down can otherwise send its pointer-up/click to a tile underneath.
let dismissal;
let lastDismissal;

function consume(event) {
  event.preventDefault();
  event.stopImmediatePropagation();
}

function beginDismissal(event) {
  if (!event.isPrimary || event.button !== 0 || !dashboardPath.test(location.pathname)) return;
  const info = getInfo();
  if (!info?.hasAttribute('data-mono-sheet')) return;
  const close = info.shadowRoot?.querySelector('ha-icon-button[slot="headerNavigationIcon"]');
  const adaptive = info.shadowRoot?.querySelector('ha-adaptive-dialog');
  const dialog =
    adaptive?.shadowRoot?.querySelector('ha-dialog') ?? info.shadowRoot?.querySelector('ha-dialog');
  if (!close || !dialog?.hasAttribute('open')) return;
  const surface =
    dialog.shadowRoot?.querySelector('wa-dialog')?.shadowRoot?.querySelector('dialog') ??
    dialog.shadowRoot?.querySelector('.mdc-dialog__surface');
  if (!surface) return;
  const bounds = surface.getBoundingClientRect();
  const outside =
    event.clientX < bounds.left ||
    event.clientX > bounds.right ||
    event.clientY < bounds.top ||
    event.clientY > bounds.bottom;
  const path = event.composedPath();
  // A native menu can extend outside the sheet; let that menu handle its taps.
  if (path.some((node) => node.localName === 'ha-dropdown')) return;
  if (!outside && !path.includes(close)) return;
  dismissal = { id: event.pointerId, x: event.clientX, y: event.clientY, close };
  consume(event);
}

function finishDismissal(event) {
  if (!dismissal || event.pointerId !== dismissal.id) return;
  const gesture = dismissal;
  dismissal = undefined;
  consume(event);
  // Also swallow a browser's delayed compatibility click at this same point.
  lastDismissal = { x: event.clientX, y: event.clientY, until: performance.now() + 450 };
  if (
    event.type === 'pointerup' &&
    Math.hypot(event.clientX - gesture.x, event.clientY - gesture.y) < 12
  ) {
    gesture.close.click();
  }
}

window.addEventListener('pointerdown', beginDismissal, { capture: true, passive: false });
window.addEventListener(
  'pointermove',
  (event) => {
    if (dismissal?.id === event.pointerId) consume(event);
  },
  { capture: true, passive: false },
);
window.addEventListener('pointerup', finishDismissal, { capture: true, passive: false });
window.addEventListener('pointercancel', finishDismissal, { capture: true, passive: false });
function isDismissalPoint(x, y) {
  return (
    lastDismissal &&
    performance.now() <= lastDismissal.until &&
    Math.hypot(x - lastDismissal.x, y - lastDismissal.y) < 32
  );
}

// Android also dispatches legacy TouchEvents. In particular, touchend follows
// pointerup, after the modal has closed. HA's tile action handler consumes that
// event independently of click, so suppress this same gesture on both paths.
for (const type of ['touchstart', 'touchmove', 'touchend', 'touchcancel']) {
  window.addEventListener(
    type,
    (event) => {
      const touch = event.changedTouches[0];
      if (dismissal || (touch && isDismissalPoint(touch.clientX, touch.clientY))) consume(event);
    },
    { capture: true, passive: false },
  );
}
for (const type of ['mousedown', 'mouseup']) {
  window.addEventListener(
    type,
    (event) => {
      if (dismissal || isDismissalPoint(event.clientX, event.clientY)) consume(event);
    },
    { capture: true, passive: false },
  );
}
window.addEventListener(
  'click',
  (event) => {
    // Programmatic click() above invokes HA's own close action and must pass.
    if (event.isTrusted && isDismissalPoint(event.clientX, event.clientY)) consume(event);
  },
  { capture: true, passive: false },
);

let frame;
function scheduleUpdate() {
  cancelAnimationFrame(frame);
  frame = requestAnimationFrame(() => updateSheet());
}

async function initialize() {
  await customElements.whenDefined('home-assistant');
  const app = document.querySelector('home-assistant');
  if (!app) return;
  await app.updateComplete;
  if (!app.shadowRoot) return;
  // More-info dialogs are direct children of the app's root, created on demand.
  new MutationObserver(scheduleUpdate).observe(app.shadowRoot, { childList: true });
  document.addEventListener('hass-more-info', scheduleUpdate, true);
  window.addEventListener('location-changed', scheduleUpdate);
  window.addEventListener('popstate', scheduleUpdate);
  window.addEventListener('resize', scheduleUpdate, { passive: true });
  window.visualViewport?.addEventListener('resize', scheduleUpdate, { passive: true });
  scheduleUpdate();
}

initialize();

// The native component can also mount inside a nested dialog manager. Its Lit
// lifecycle gives us the actual instance without observing the whole dashboard.
customElements.whenDefined('ha-more-info-dialog').then(() => {
  const prototype = customElements.get('ha-more-info-dialog').prototype;
  const updated = prototype.updated;
  prototype.updated = function (...args) {
    const result = updated?.apply(this, args);
    currentInfo = this;
    scheduleUpdate();
    return result;
  };
});
