# Home Assistant PC controls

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

Status: GET /status. Actions: POST /action with JSON `{"action":"monitor","value":30}`. All requests require the Authorization bearer header. Never store the token in source control. Brightness and volume are 0–100. Power profiles use powerprofilesctl: power-saver, balanced, performance. Unsupported profiles fail without changing the current one. Status refreshes hardware readings at most every second. Authenticated HA polling defaults to 2 seconds.

Tests: `python tests/pc-control/test_agent.py`. Runtime validation deliberately does not reboot, suspend or shut down the desktop.

Slider and profile entities use optimistic UI feedback, with frequent hardware polling to reconcile externally changed settings. Failed HTTP actions are still reported as errors.

Media actions use playerctl with playerctld,%any: play, pause, play-pause, next, previous and stop. They control compatible MPRIS players on skidsteer, not the Jarvis speaker on vk. When playerctld is running its active player is used, otherwise the first available player. No active player returns a command error.


Add `media-presets-card.yaml` as a manual card in the PC detail subview. The preset selector supports codex ui, codex cli and custom script. Enter the prompt in message / prompt (dashboard maximum 255 characters). The script action also accepts a multiline message up to 4000 characters. Codex UI opens a new chat with the prompt filled in; press Send in Codex to submit it. Codex CLI starts an interactive terminal with the supplied prompt. Custom scripts receive the message as a single argument, never shell code.

Run after offers now, 1/5/15/30 minutes, 1/2/4/8 hours and custom hours (up to seven days). These are transient systemd user timers: they do not wake a suspended computer and do not survive reboot. An overdue timer runs after resume. Cancel scheduled stops pending PC preset timers, not commands already running. Graphical presets need a logged-in graphical session.

The mono-playerctld service starts with the controller to track the active MPRIS player. Browser media must expose MPRIS; track skipping also depends on player support. Live state and track metadata are read every two seconds. Configuration and read-only state have been checked; playback and preset execution remain untested at the owner's request.


`applications-card.yaml` adds a live application grid to the PC detail view. It refreshes from Hyprland's mapped windows. Only application classes are published, not window/document titles. Close rechecks the live list, validates window addresses and sends Hyprland's graceful window-close request to each matching window. It never sends SIGKILL. Apps may remain running in the tray or display unsaved-work prompts. This control is not automatically exposed to voice assistants.

The application grid uses `applications-card.js`: copy it to HA `config/www/mono-pc-applications.js`, register `/local/mono-pc-applications.js?v=1` as a JavaScript module resource, and use `applications-card.yaml`. It shows one theme-colored rounded square per running app, with its name centered and an accessible × button in the top-right. Only the × sends a close request. No external JavaScript dependencies or window titles are used.

Performance: desktop status is cached for five seconds. External monitor brightness is read in the background at most once every two minutes, including after DDC errors; the last known value is retained while a monitor sleeps. Brightness commands still apply immediately and update the cached value. The controller runs with lower CPU and idle I/O priority.
