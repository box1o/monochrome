"""Small authenticated desktop controller. No shell parsing or root privileges."""

import argparse
import hmac
import json
import os
import re
import secrets
import shutil
import socket
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlencode

DOUBLE_TAP_SECONDS = 0.4
STATUS_CACHE_SECONDS = 15
METRICS_CACHE_SECONDS = 10
MONITOR_CACHE_SECONDS = 120
PLAYER = "playerctld,%any"
# Desktop IDs are explicit: API callers cannot supply commands or file paths.
LAUNCHERS = {
    "codex": ("Codex", "codex.desktop", "mdi:robot-outline"),
    "browser": ("Firefox", "firefox.desktop", "mdi:web"),
    "chromium": ("Chromium", "chromium.desktop", "mdi:web"),
    "files": ("Files", "org.gnome.Nautilus.desktop", "mdi:folder-outline"),
    "terminal": ("Terminal", "kitty.desktop", "mdi:console"),
    "code": ("VS Code", "com.microsoft.VSCode.desktop", "mdi:code-braces"),
    "telegram": ("Telegram", "org.telegram.desktop.desktop", "mdi:message-outline"),
    "spotify": ("Spotify", "spotify.desktop", "mdi:music"),
}


def run(*args):
    result = subprocess.run(
        args, capture_output=True, text=True, timeout=12, check=True
    )
    return result.stdout.strip()


class Controller:
    def __init__(self, *, media_double_tap=False, monitor_enabled=True, launcher_enabled=True, hermes_enabled=False):
        self.monitor_enabled = monitor_enabled
        self.launcher_enabled = launcher_enabled
        self.hermes_enabled = hermes_enabled
        self._metrics_cache = {}
        self._metrics_updated = 0
        self._cpu_sample = None
        self.metrics_lock = threading.Lock()
        self.lock = threading.Lock()
        self.media_double_tap = media_double_tap
        self.pending_tap = None
        self.tap_deadline = 0.0
        self.cache = {}
        self.updated = 0
        self.monitor_value = None
        self.monitor_updated = 0
        self.monitor_lock = threading.Lock()

    def monitor_brightness(self):
        if not self.monitor_enabled:
            return None
        # DDC discovery is expensive and may stall on sleeping displays. Never
        # make dashboard status or other controls wait for that hardware probe.
        if (
            time.monotonic() - self.monitor_updated > MONITOR_CACHE_SECONDS
            and self.monitor_lock.acquire(blocking=False)
        ):
            self.monitor_updated = time.monotonic()
            threading.Thread(target=self._read_monitor, daemon=True).start()
        return self.monitor_value

    def _read_monitor(self):
        try:
            self.monitor_value = int(
                run("ddcutil", "getvcp", "10", "--brief").split()[-2]
            )
        except (ValueError, TypeError, OSError, subprocess.SubprocessError):
            # Keep the last known value and back off when the display is asleep.
            pass
        finally:
            self.monitor_updated = time.monotonic()
            self.monitor_lock.release()

    def desktop(self, *args):
        # A lingering service starts before the compositor and survives relogin.
        sockets = list(Path(os.environ["XDG_RUNTIME_DIR"]).glob("hypr/*/.socket.sock"))
        if not sockets:
            raise ValueError("No active Hyprland desktop")
        signature = max(sockets, key=lambda p: p.stat().st_mtime).parent.name
        return run("hyprctl", "-i", signature, *args)

    def windows(self):
        clients = json.loads(self.desktop("-j", "clients"))
        if not isinstance(clients, list):
            raise TypeError("Invalid desktop window list")
        return [
            window
            for window in clients
            if isinstance(window, dict)
            and isinstance(window.get("class"), str)
            and window["class"]
            and window.get("mapped", True)
            and isinstance(window.get("address"), str)
            and re.fullmatch(r"0x[0-9a-fA-F]+", window["address"])
        ]

    def applications(self):
        # Publish app classes only, never document or browser window titles.
        return sorted({window["class"].lower() for window in self.windows()})

    @staticmethod
    def launcher_path(desktop_id):
        for directory in (Path.home() / ".local/share/applications", Path("/usr/share/applications")):
            path = directory / desktop_id
            if path.is_file():
                return path
        return None

    def launchers(self):
        if not self.launcher_enabled:
            return []
        return [
            {"id": key, "name": name, "icon": icon}
            for key, (name, desktop_id, icon) in LAUNCHERS.items()
            if self.launcher_path(desktop_id) is not None
        ]

    def launch_application(self, application):
        if not self.launcher_enabled:
            raise ValueError("Application launching is disabled on this host")
        if not isinstance(application, str) or application not in LAUNCHERS:
            raise ValueError("Select an allowed application")
        path = self.launcher_path(LAUNCHERS[application][1])
        if path is None:
            raise ValueError("Application is not installed")
        self.desktop("-j", "monitors")  # Require an active graphical session.
        # D-Bus-activated desktop entries need the same session type as Hyprland.
        # Lingering user managers can otherwise retain an empty login environment.
        run("dbus-update-activation-environment", "--systemd", "XDG_SESSION_TYPE=wayland")
        run(
            "systemd-run", "--user", "--collect", "--quiet", "--service-type=exec",
            "--unit=mono-pc-launch-" + secrets.token_hex(6), "--", "gio", "launch", str(path),
        )
        self.updated = 0
        return {"ok": True, "application": application}

    def hermes_status(self):
        """One cached status request; no new timer or connection to the AI model."""
        if not self.hermes_enabled:
            return None
        output = run(
            "systemctl", "show", "mono-hermes.service", "--no-pager",
            "--property=ActiveState,SubState,MemoryCurrent,NRestarts,UnitFileState",
        )
        values = dict(line.split("=", 1) for line in output.splitlines() if "=" in line)
        memory = values.get("MemoryCurrent", "")
        return {
            "state": values.get("ActiveState", "unknown"),
            "substate": values.get("SubState", "unknown"),
            "memory_mib": round(int(memory) / 1048576, 1) if memory.isdigit() else None,
            "restarts": int(values.get("NRestarts", "0")),
            "startup": values.get("UnitFileState", "unknown"),
        }

    def control_hermes(self, operation):
        if not self.hermes_enabled or operation not in ("start", "stop", "restart", "refresh"):
            raise ValueError("Unsupported Hermes operation")
        if operation != "refresh":
            run("systemctl", "--no-ask-password", operation, "mono-hermes.service")
        self.updated = 0
        return {"ok": True, "operation": operation}

    def close_application(self, application):
        if not isinstance(application, str) or not application:
            raise ValueError("Select a running application")
        windows = [w for w in self.windows() if w["class"].lower() == application]
        if not windows:
            raise ValueError("Application is no longer running")
        for window in windows:
            # The selector contains only a live, validated hexadecimal address.
            selector = "address:" + window["address"]
            result = self.desktop(
                "eval",
                'hl.dispatch(hl.dsp.window.close({ window = "' + selector + '" }))',
            )
            if "error" in result.lower():
                raise ValueError("Window close request failed")
        self.updated = 0
        return {"ok": True, "requested_windows": len(windows)}

    @staticmethod
    def laptop_brightness():
        """Use the kernel backlight interface; avoid spawning brightnessctl to read."""
        devices = list(Path("/sys/class/backlight").glob("*"))
        if len(devices) == 1:
            device = devices[0]
            maximum = int((device / "max_brightness").read_text())
            current = int((device / "brightness").read_text())
            if maximum > 0:
                return round(100 * current / maximum)
        # Preserve brightnessctl's device selection on machines with multiple lights.
        return int(run("brightnessctl", "-m").split(",")[3].rstrip("%"))

    @staticmethod
    def volume():
        return round(
            float(run("wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@").split()[1]) * 100
        )

    @staticmethod
    def battery():
        """Read the system battery, excluding Bluetooth mice and peripherals."""
        for device in sorted(Path("/sys/class/power_supply").glob("*")):
            if (device / "type").read_text().strip() != "Battery":
                continue
            scope = device / "scope"
            if scope.exists() and scope.read_text().strip() == "Device":
                continue
            return {
                "percent": int((device / "capacity").read_text()),
                "status": (device / "status").read_text().strip(),
            }
        return None

    @staticmethod
    def fans(action="status", value=None):
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
            connection.settimeout(3)
            connection.connect("/run/mono-fans/control.sock")
            connection.sendall(
                json.dumps({"action": action, "value": value}).encode() + b"\n"
            )
            with connection.makefile("rb") as reply:
                result = json.loads(reply.readline(4096))
            if not result.get("ok"):
                raise ValueError(result.get("error", "Fan control failed"))
            return result

    def status(self):
        if not self.cache or time.monotonic() - self.updated > STATUS_CACHE_SECONDS:
            data = {"online": True, "launchers": self.launchers()}
            for name, read in (
                ("laptop", self.laptop_brightness),
                ("monitor", self.monitor_brightness),
                ("volume", self.volume),
                ("profile", lambda: run("powerprofilesctl", "get")),
                ("fans", self.fans),
                ("battery", self.battery),
                ("hermes", self.hermes_status),
                (
                    "microphone_muted",
                    lambda: (
                        "[MUTED]"
                        in run("wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@")
                    ),
                ),
                ("applications", self.applications),
                (
                    "media_status",
                    lambda: run("playerctl", "--player=playerctld,%any", "status"),
                ),
            ):
                try:
                    data[name] = read()
                except (ValueError, TypeError, OSError, subprocess.SubprocessError):
                    data[name] = None
            data["media_title"] = None
            if data["media_status"] is not None:
                try:
                    data["media_title"] = run(
                        "playerctl",
                        "--player=" + PLAYER,
                        "metadata",
                        "--format",
                        "{{artist}} — {{title}}",
                    )
                except (OSError, subprocess.SubprocessError):
                    pass
            self.cache, self.updated = data, time.monotonic()
        return self.cache

    def metrics(self):
        """Read cheap kernel counters on demand, shared by all dashboard viewers."""
        if (
            self._metrics_cache
            and time.monotonic() - self._metrics_updated < METRICS_CACHE_SECONDS
        ):
            return self._metrics_cache
        with Path("/proc/stat").open() as counters:
            cpu = [int(n) for n in counters.readline().split()[1:9]]
        total, idle = sum(cpu), cpu[3] + cpu[4]
        percent = None
        if self._cpu_sample:
            previous_total, previous_idle = self._cpu_sample
            elapsed = total - previous_total
            if elapsed > 0:
                percent = round(100 * (1 - (idle - previous_idle) / elapsed), 1)
        self._cpu_sample = (total, idle)
        memory = {}
        for line in Path("/proc/meminfo").read_text().splitlines():
            key, value = line.split(":", 1)
            memory[key] = int(value.split()[0])
        disk = shutil.disk_usage(Path.home())
        self._metrics_cache = {
            "cpu_percent": percent,
            "load_1m": round(os.getloadavg()[0], 2),
            "uptime_hours": round(
                float(Path("/proc/uptime").read_text().split()[0]) / 3600, 1
            ),
            "memory_percent": round(
                100 * (1 - memory["MemAvailable"] / memory["MemTotal"]), 1
            ),
            "memory_used_gib": round(
                (memory["MemTotal"] - memory["MemAvailable"]) / 1048576, 1
            ),
            "memory_total_gib": round(memory["MemTotal"] / 1048576, 1),
            "disk_percent": round(100 * disk.used / disk.total, 1),
            "disk_free_gib": round(disk.free / 1073741824, 1),
        }
        self._metrics_updated = time.monotonic()
        return self._metrics_cache

    def _cancel_tap(self):
        if self.pending_tap is not None:
            self.pending_tap.cancel()
            self.pending_tap = None

    def _media_tap(self):
        # The HTTP handler holds self.lock. Return promptly so HA can send tap two.
        now = time.monotonic()
        if self.pending_tap is not None:
            self._cancel_tap()
            if now < self.tap_deadline:
                return self.action("media_forward_10")
            # The timer was waiting for the controller lock.
            run("playerctl", "--player=" + PLAYER, "play-pause")

        def single_tap():
            with self.lock:
                if self.pending_tap is not timer:
                    return
                self.pending_tap = None
                try:
                    run("playerctl", "--player=" + PLAYER, "play-pause")
                except (OSError, subprocess.SubprocessError):
                    print("Deferred play/pause failed", flush=True)
                self.updated = 0

        self.tap_deadline = now + DOUBLE_TAP_SECONDS
        timer = threading.Timer(DOUBLE_TAP_SECONDS, single_tap)
        timer.daemon = True
        self.pending_tap = timer
        timer.start()
        return {"ok": True, "pending": True}

    def action(self, action, value=None):
        media_commands = {
            "media_play": "play",
            "media_pause": "pause",
            "media_play_pause": "play-pause",
            "media_next": "next",
            "media_previous": "previous",
            "media_stop": "stop",
        }
        if action == "media_play_pause" and self.media_double_tap:
            return self._media_tap()
        if action in media_commands or action == "media_forward_10":
            self._cancel_tap()

        if action == "hermes_service":
            return self.control_hermes(value)
        elif action == "launch_app":
            return self.launch_application(value)
        elif action == "close_app":
            return self.close_application(value)
        elif action == "preset":
            if not isinstance(value, dict):
                raise ValueError("Expected preset settings")
            name = value.get("name")
            message = value.get("message", "")
            if not isinstance(message, str) or len(message) > 4000:
                raise ValueError("Message is too long")
            if name == "codex ui":
                argv = [
                    "xdg-open",
                    "codex://new?"
                    + urlencode({"prompt": message, "path": str(Path.home())}),
                ]
            elif name == "codex cli":
                argv = ["kitty", "--", str(Path.home() / ".local/bin/codex")]
                if message:
                    argv.append(message)
            elif name == "custom script":
                script = Path(value.get("script", "")).expanduser().resolve()
                if not script.is_relative_to(Path.home()) or not script.is_file():
                    raise ValueError("Script must be a file in your home directory")
                if script.stat().st_uid != os.getuid() or not os.access(
                    script, os.X_OK
                ):
                    raise ValueError("Script must be owned by you and executable")
                argv = [str(script)] + ([message] if message else [])
            else:
                raise ValueError("Unknown preset")
            delay = value.get("delay_seconds", 0)
            if (
                isinstance(delay, bool)
                or not isinstance(delay, int)
                or not 0 <= delay <= 604800
            ):
                raise ValueError("Delay must be between zero and seven days")
            unit = "mono-pc-preset-" + secrets.token_hex(6)
            command = [
                "systemd-run",
                "--user",
                "--collect",
                "--quiet",
                "--service-type=exec",
                "--unit=" + unit,
                "--working-directory=" + str(Path.home()),
            ]
            if delay:
                command += [
                    "--on-active=" + str(delay) + "s",
                    "--timer-property=AccuracySec=1s",
                ]
            run(*command, "--", *argv)
            return {"ok": True, "preset": name, "delay_seconds": delay, "unit": unit}
        elif action == "cancel_presets":
            timers = run(
                "systemctl",
                "--user",
                "list-units",
                "--type=timer",
                "--state=active",
                "--plain",
                "--no-legend",
                "mono-pc-preset-*.timer",
            )
            for line in timers.splitlines():
                unit = line.split()[0]
                if unit.startswith("mono-pc-preset-") and unit.endswith(".timer"):
                    run("systemctl", "--user", "stop", unit)
            return {"ok": True}
        elif action == "media_forward_10":
            run("playerctl", "--player=" + PLAYER, "position", "10+")
        elif action in media_commands:
            run("playerctl", "--player=" + PLAYER, media_commands[action])
        elif action in ("fan_mode", "fan_speed"):
            self.fans("mode" if action == "fan_mode" else "speed", value)
        elif action == "profile":
            if value not in ("power-saver", "balanced", "performance"):
                raise ValueError("Unknown power profile")
            run("powerprofilesctl", "set", value)
        elif action == "microphone_mute":
            if not isinstance(value, bool):
                raise ValueError("Microphone mute value must be a boolean")
            run("wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "1" if value else "0")
        elif action in ("laptop", "monitor", "volume"):
            if (
                isinstance(value, bool)
                or not isinstance(value, (float, int))
                or not 0 <= value <= 100
            ):
                raise ValueError("Value must be between 0 and 100")
            level = str(round(value))
            if action == "laptop":
                run("brightnessctl", "set", level + "%")
            elif action == "monitor":
                with self.monitor_lock:
                    run("ddcutil", "setvcp", "10", level)
                    self.monitor_value = round(value)
                    self.monitor_updated = time.monotonic()
            else:
                run("wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", level + "%")
        elif action in ("displays_on", "displays_off"):
            mode = "on" if action.endswith("_on") else "off"
            self.desktop(
                "eval", 'hl.dispatch(hl.dsp.dpms({ action = "' + mode + '" }))'
            )
        elif action == "lock":
            self.desktop("eval", 'hl.dispatch(hl.dsp.exec_cmd("hyprlock"))')
        elif action in ("reboot", "shutdown", "suspend"):
            command = {
                "shutdown": "poweroff",
                "reboot": "reboot",
                "suspend": "suspend",
            }[action]
            # logind applies the user's existing local power permissions.
            run("systemctl", "--no-ask-password", command)
        else:
            raise ValueError("Unknown action")
        self.updated = 0
        return {"ok": True}


def serve(config):
    controller = Controller(
        media_double_tap=config.get("media_double_tap", False), monitor_enabled=config.get("monitor_enabled", True),
        launcher_enabled=config.get("launcher_enabled", True),
        hermes_enabled=config.get("hermes_enabled", False),
    )

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            pass  # Never log tokens or request contents.

        def reply(self, code, data):
            body = json.dumps(data).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def authorized(self):
            self.connection.settimeout(5)
            return hmac.compare_digest(
                self.headers.get("Authorization", ""), "Bearer " + config["token"]
            )

        def do_GET(self):
            if not self.authorized():
                return self.reply(401, {"error": "Unauthorized"})
            if self.path not in ("/status", "/metrics"):
                return self.reply(404, {"error": "Not found"})
            try:
                lock = (
                    controller.metrics_lock
                    if self.path == "/metrics"
                    else controller.lock
                )
                with lock:
                    data = (
                        controller.metrics()
                        if self.path == "/metrics"
                        else controller.status()
                    )
                self.reply(200, data)
            except (ValueError, OSError, subprocess.SubprocessError):
                self.reply(503, {"error": "Readings unavailable"})

        def do_POST(self):
            if not self.authorized():
                return self.reply(401, {"error": "Unauthorized"})
            if self.path != "/action":
                return self.reply(404, {"error": "Not found"})
            try:
                length = int(self.headers.get("Content-Length", "0"))
                if not 0 < length <= 16384:
                    raise ValueError("Invalid request size")
                data = json.loads(self.rfile.read(length))
                if not isinstance(data, dict):
                    raise TypeError("Expected object")
                with controller.lock:
                    result = controller.action(data.get("action"), data.get("value"))
                self.reply(200, result)
            except (ValueError, TypeError, OSError, subprocess.SubprocessError):
                self.reply(
                    400,
                    {
                        "error": "Command failed or invalid request; check desktop availability and permissions"
                    },
                )

    ThreadingHTTPServer((config["host"], config["port"]), Handler).serve_forever()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--init", action="store_true")
    args = parser.parse_args()
    if args.init:
        args.config.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        if not args.config.exists():
            with open(
                args.config, "x", opener=lambda path, flags: os.open(path, flags, 0o600)
            ) as f:
                json.dump(
                    {
                        "host": "127.0.0.1",
                        "port": 18790,
                        "token": secrets.token_urlsafe(32),
                    },
                    f,
                )
        return
    config = json.loads(args.config.read_text())
    if len(config["token"]) < 32:
        raise ValueError("Token too short")
    serve(config)


if __name__ == "__main__":
    main()
