# Home Assistant PC controls

Set `MONO_HOME_ASSISTANT_URL` in your private desktop session environment
before starting Quickshell. Use your own HTTPS dashboard address without
embedded credentials or access tokens. The Home tab stays offline when unset.

Use YAML mode for the dashboard views. Define `mono_pc_codes`, `mono_server_codes` and, for the kiosk, `mono_security_codes` in Home Assistant’s private `secrets.yaml` as lists of quoted strings. Merge only the required keys into the existing file. The raw dashboard editor cannot resolve `!secret`. These cards only hide controls in the browser. Restrict access with Home Assistant accounts and keep agent tokens private.

The `mic mute` tile toggles the default PipeWire input on skidsteer. Red/on means muted; off means live. Its state follows `wpctl` rather than assuming a command succeeded, and becomes unavailable when the microphone cannot be read. The API action is `microphone_mute` with a boolean value; `microphone_muted` is included in status.

A standard-library Python agent controls the logged-in Linux desktop using fixed command arguments. It runs as the desktop user, binds only to localhost, and requires a random bearer token. Commands use argument arrays without shell parsing or root privileges. Custom presets accept executable scripts owned by the desktop user inside their home directory. Reboot, shutdown and suspend execute directly when invoked, as requested by the owner.

The Monochrome scripts/full installer deploys and enables `mono-pc-control.service` by default. It creates `~/.config/mono/pc-control.json` once with mode 600 and preserves it during reinstall. Requires python, brightnessctl, ddcutil, wireplumber, systemd and Hyprland for display DPMS. DDC selects the first supported external display; adjust the backend if using multiple DDC monitors. Laptop brightness uses brightnessctl's default backlight. Power operations use existing logind permissions with --no-ask-password; no password is stored. They may be denied when there are multiple sessions or inhibitors. Locking launches hyprlock directly through the active compositor rather than asking logind to lock all sessions.

`mono-pc-control-tunnel.service` also starts by default when `~/.config/mono/pc-control-tunnel.env` exists. Set `PC_CONTROL_SSH_TARGET` to the Home Assistant SSH alias, and provision `~/.ssh/mono-pc-control` with a dedicated key. Authorize only remote forwarding, restrict permitlisten to 127.0.0.1:18790, disable shell execution, and use verified SSH host keys. The tunnel exposes the API only at Home Assistant's localhost:18790. Do not open a public port. Enable user lingering (`loginctl enable-linger USER`) for boot without login; graphical actions need an active desktop session.

Copy `home-assistant.yaml` into Home Assistant's packages directory. Add `skidsteer_pc_auth: "Bearer YOUR_AGENT_TOKEN"` to its secrets.yaml, then validate and restart HA. Customize the skidsteer entity prefix when replicating for another PC. Place the entities in the lab area and expose the desired scripts/numbers to Assist. Power scripts execute immediately. The compact lab tile opens a standard Home Assistant subview for detailed controls.

Service controls:

```sh
systemctl --user status mono-pc-control mono-pc-control-tunnel
systemctl --user restart mono-pc-control mono-pc-control-tunnel
systemctl --user disable --now mono-pc-control mono-pc-control-tunnel
```

Status: GET /status. Actions: POST /action with JSON `{"action":"monitor","value":30}`. All requests require the Authorization bearer header. Never store the token in source control. Brightness and volume are 0–100. Power profiles use powerprofilesctl: power-saver, balanced, performance. Unsupported profiles fail without changing the current one. Control status is cached for 15 seconds. HA polls basic online/control status once per minute; visible detail pages request a refresh every 15 seconds. Commands invalidate the cache and refresh state immediately.

Tests: `python tests/pc-control/test_agent.py`. Runtime validation deliberately does not reboot, suspend or shut down the desktop.

Slider and profile entities use optimistic UI feedback, with periodic status refreshes to reconcile externally changed settings. Failed HTTP actions are still reported as errors.

Media actions use playerctl with playerctld,%any: play, pause, play-pause, next, previous and stop. They control compatible MPRIS players on skidsteer, not the Jarvis speaker on vk. When playerctld is running its active player is used, otherwise the first available player. No active player returns a command error.


Add `media-presets-card.yaml` as a manual card in the PC detail subview. The preset selector supports codex ui, codex cli and custom script. Enter the prompt in message / prompt (dashboard maximum 255 characters). The script action also accepts a multiline message up to 4000 characters. Codex UI opens a new chat with the prompt filled in; press Send in Codex to submit it. Codex CLI starts an interactive terminal with the supplied prompt. Custom scripts receive the message as a single argument, never shell code.

Run after offers now, 1/5/15/30 minutes, 1/2/4/8 hours and custom hours (up to seven days). These are transient systemd user timers: they do not wake a suspended computer and do not survive reboot. An overdue timer runs after resume. Cancel scheduled stops pending PC preset timers, not commands already running. Graphical presets need a logged-in graphical session.

The mono-playerctld service starts with the controller to track the active MPRIS player. Browser media must expose MPRIS; track skipping also depends on player support. State and track metadata follow the control-status refresh interval; metadata is skipped when no compatible player is active. Configuration and read-only state have been checked; playback and preset execution remain untested at the owner's request.


`applications-card.yaml` adds a live application grid to the PC detail view. It refreshes from Hyprland's mapped windows. Only application classes are published, not window/document titles. Close rechecks the live list, validates window addresses and sends Hyprland's graceful window-close request to each matching window. It never sends SIGKILL. Apps may remain running in the tray or display unsaved-work prompts. This control is not automatically exposed to voice assistants.

The application grid uses `applications-card.js`: copy it to HA `config/www/mono-pc-applications.js`, register `/local/mono-pc-applications.js?v=1` as a JavaScript module resource, and use `applications-card.yaml`. It shows one theme-colored rounded square per running app, with its name centered and an accessible × button in the top-right. Only the × sends a close request. No external JavaScript dependencies or window titles are used.

Performance: desktop status is cached for 15 seconds. Brightness reads use the kernel backlight files directly when there is a single backlight, avoiding a subprocess. External monitor brightness is read in the background at most once every two minutes, including after DDC errors; the last known value is retained while a monitor sleeps. Brightness commands still apply immediately and update the cached value. The controller runs with lower CPU and idle I/O priority.

### Responsive computer controls

`dashboard.yaml` contains the complete PIN-protected PC detail view. Copy
`layout-card.js` to HA `config/www/mono-pc-layout.js` and register
`/local/mono-pc-layout.js?v=3-tabs` as a JavaScript module resource. The lightweight
layout renders native Home Assistant cards together in two columns on desktop
and one column on phones. It inherits the Mono theme accent, backgrounds and
typography; it does not implement or change any PC commands. Keep the existing
application-card resource as well. The kiosk dashboard source includes the same
layout. No Home Assistant restart is required after saving a dashboard.

### Tunnel and resource readings

The PC package uses the loopback tunnel on port 18790. For Home Assistant OS,
check that the tunnel is reachable from Home Assistant Core. A separate SSH
add-on has its own loopback interface. If needed, change the status, action
and metrics URLs together to the private tunnel endpoint. Keep authorization
in `secrets.yaml`. The old server power policy is host-specific and is
excluded from installation.

Resource readings are separate from ordinary control status. Register
`metrics-card.js` as `/local/mono-pc-metrics.js?v=3`. Its card calls the
`skidsteer_metrics` REST command and refreshes its configured
`status_entity` only while connected and
the browser document is visible, at 15-second intervals. Leaving the page,
locking the PIN view or hiding the browser tab cancels its refresh timer.
A request already in flight may finish. No HA polling sensor collects these
metrics in the background. The agent reads `/proc` and filesystem counters
without spawning processes, caches results for ten seconds across viewers,
and calculates CPU usage from successive counter samples. CPU initially
shows a dash until a second sample is available. RAM excludes reclaimable
cache, disk refers to the filesystem containing the user's home directory.

Tests: `python tests/pc-control/test_agent.py` and
`node tests/pc-control/test_metrics.cjs`. The latter verifies hidden-tab,
resume, detached-card and navigation behavior without sending PC actions.

### ASUS laptop cooling

On compatible ASUS laptops the installer also installs the root-owned
`fan_service.py` at `/usr/local/lib/mono-fans/` and enables
`mono-fans@USERNAME.service`. The unprivileged desktop agent communicates over
`/run/mono-fans/control.sock`; file ownership and SO_PEERCRED restrict access to
the configured user. The helper accepts only status, mode and speed requests,
not arbitrary paths, commands or shell text. Other PCs keep fan controls unavailable.

The standard cooling card lives inside the existing PIN-protected lab PC view
on Overview and Kiosk. `select.skidsteer_fan_mode` offers auto, manual and turbo.
`number.skidsteer_fan_speed` selects 40–100% in steps of five; changing it in auto
or turbo prepares the next manual setting without changing modes. Turbo requests
100% on both CPU/GPU curves and does not change the CPU power profile.
Manual preserves full cooling at curve points at 80°C or above and at the final
point of each curve. Firmware may impose additional minimum speeds; the slider
is a requested duty, not an RPM measurement or guaranteed exact speed.

Automatic firmware control is restored at helper startup, graceful shutdown and
failed curve writes. A failed process restarts after five seconds; while a manual
curve is active the embedded controller still executes its thermal safeguards.
Manual settings are deliberately not restored after reboot. Changing a platform
power profile can reset the firmware curve; the next status read detects this.
No temperature polling daemon, public port, stored root password, sudo grant or
change to the desktop agent's NoNewPrivileges restriction is needed.

Tests: `python tests/pc-control/test_fans.py`. Runtime tests on FA507NU verified
manual and turbo increase both fan RPMs, automatic restoration, and HA actions.

The PC status includes system battery percentage and charging state, read directly
from sysfs and excluding peripheral batteries. Native battery and charging sensors
appear in both PC detail views. They share the existing status refresh interval;
no additional polling service or subprocess is used.

### Application launcher and combined controls

The PC detail view combines display & sound, applications, media, system, cooling,
scripts and power controls on one responsive page. Metrics and the Applications
list refresh every 15 seconds only while the page is open and the browser is visible;
there is no new desktop polling daemon. Baseline HA online checks remain at
60 seconds. Existing power actions still run immediately.

The application launcher exposes only installed entries from `LAUNCHERS` in
`agent.py`. It uses fixed desktop IDs, normal GIO desktop launching and a
transient user service; arbitrary commands, URLs and paths are rejected.
An active Hyprland session is required. D-Bus activation receives the Wayland
session type when launching. A launch acknowledgement means the desktop launch
was requested; check the running list for the resulting window. Apps may reuse
an existing window. Source configuration is `home-assistant.yaml`; no new token
or public listener is required. The launch script is not automatically exposed
to voice assistants. Resource versions: layout v5-combined, applications v6-launch.
Run `node tests/pc-control/test_applications.cjs` for visible/hidden/detached
application refresh checks.

### Skidsteer movie controls

Set `"media_double_tap": true` in the desktop PC control JSON and restart
`mono-pc-control.service` to enable this on one PC. A single Play/Pause
request waits 400 ms. Two requests within that window seek forward
10 seconds in the active MPRIS player. Each pair repeats the seek.
This applies to all clients of that PC's play/pause action. A deferred
single tap acknowledges scheduling before the player responds.
Leave the setting off for immediate play/pause.
