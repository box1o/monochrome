"""Small authenticated desktop controller. No shell parsing or root privileges."""

import argparse
import hmac
import json
import os
import re
import secrets
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlencode


def run(*args):
    result = subprocess.run(
        args, capture_output=True, text=True, timeout=12, check=True
    )
    return result.stdout.strip()


class Controller:
    def __init__(self):
        self.lock = threading.Lock()
        self.cache = {}
        self.updated = 0
        self.monitor_value = None
        self.monitor_updated = 0
        self.monitor_lock = threading.Lock()

    def monitor_brightness(self):
        # DDC discovery is expensive and may stall on sleeping displays. Never
        # make dashboard status or other controls wait for that hardware probe.
        if time.monotonic() - self.monitor_updated > 120:
            if self.monitor_lock.acquire(blocking=False):
                self.monitor_updated = time.monotonic()
                threading.Thread(target=self._read_monitor, daemon=True).start()
        return self.monitor_value

    def _read_monitor(self):
        try:
            self.monitor_value = int(run("ddcutil", "getvcp", "10", "--brief").split()[-2])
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
            raise ValueError("Invalid desktop window list")
        return [
            window for window in clients
            if isinstance(window, dict) and isinstance(window.get("class"), str) and window["class"]
            and window.get("mapped", True)
            and isinstance(window.get("address"), str)
            and re.fullmatch(r"0x[0-9a-fA-F]+", window["address"])
        ]

    def applications(self):
        # Publish app classes only, never document or browser window titles.
        return sorted({window["class"].lower() for window in self.windows()})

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
                "eval", 'hl.dispatch(hl.dsp.window.close({ window = "' + selector + '" }))'
            )
            if "error" in result.lower():
                raise ValueError("Window close request failed")
        self.updated = 0
        return {"ok": True, "requested_windows": len(windows)}

    def status(self):
        if time.monotonic() - self.updated > 5:
            data = {"online": True}
            for name, read in (
                (
                    "laptop",
                    lambda: int(run("brightnessctl", "-m").split(",")[3].rstrip("%")),
                ),
                (
                    "monitor",
                    self.monitor_brightness,
                ),
                (
                    "volume",
                    lambda: round(
                        float(
                            run("wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@").split()[
                                1
                            ]
                        )
                        * 100
                    ),
                ),
                ("profile", lambda: run("powerprofilesctl", "get")),
                ("applications", self.applications),
                ("media_status", lambda: run("playerctl", "--player=playerctld,%any", "status")),
                ("media_title", lambda: run("playerctl", "--player=playerctld,%any", "metadata", "--format", "{{artist}} — {{title}}")),
            ):
                try:
                    data[name] = read()
                except (ValueError, TypeError, OSError, subprocess.SubprocessError):
                    data[name] = None
            self.cache, self.updated = data, time.monotonic()
        return self.cache

    def action(self, action, value=None):
        media_commands = {
            "media_play": "play",
            "media_pause": "pause",
            "media_play_pause": "play-pause",
            "media_next": "next",
            "media_previous": "previous",
            "media_stop": "stop",
        }
        if action == "close_app":
            return self.close_application(value)
        elif action == "preset":
            if not isinstance(value, dict):
                raise ValueError("Expected preset settings")
            name = value.get("name")
            message = value.get("message", "")
            if not isinstance(message, str) or len(message) > 4000:
                raise ValueError("Message is too long")
            if name == "codex ui":
                argv = ["xdg-open", "codex://new?" + urlencode({"prompt": message, "path": str(Path.home())})]
            elif name == "codex cli":
                argv = ["kitty", "--", str(Path.home() / ".local/bin/codex")]
                if message:
                    argv.append(message)
            elif name == "custom script":
                script = Path(value.get("script", "")).expanduser().resolve()
                if not script.is_relative_to(Path.home()) or not script.is_file():
                    raise ValueError("Script must be a file in your home directory")
                if script.stat().st_uid != os.getuid() or not os.access(script, os.X_OK):
                    raise ValueError("Script must be owned by you and executable")
                argv = [str(script)] + ([message] if message else [])
            else:
                raise ValueError("Unknown preset")
            delay = value.get("delay_seconds", 0)
            if isinstance(delay, bool) or not isinstance(delay, int) or not 0 <= delay <= 604800:
                raise ValueError("Delay must be between zero and seven days")
            unit = "mono-pc-preset-" + secrets.token_hex(6)
            command = ["systemd-run", "--user", "--collect", "--quiet", "--service-type=exec",
                       "--unit=" + unit, "--working-directory=" + str(Path.home())]
            if delay:
                command += ["--on-active=" + str(delay) + "s", "--timer-property=AccuracySec=1s"]
            run(*command, "--", *argv)
            return {"ok": True, "preset": name, "delay_seconds": delay, "unit": unit}
        elif action == "cancel_presets":
            timers = run("systemctl", "--user", "list-units", "--type=timer", "--state=active",
                         "--plain", "--no-legend", "mono-pc-preset-*.timer")
            for line in timers.splitlines():
                unit = line.split()[0]
                if unit.startswith("mono-pc-preset-") and unit.endswith(".timer"):
                    run("systemctl", "--user", "stop", unit)
            return {"ok": True}
        elif action in media_commands:
            run("playerctl", "--player=playerctld,%any", media_commands[action])
        elif action == "profile":
            if value not in ("power-saver", "balanced", "performance"):
                raise ValueError("Unknown power profile")
            run("powerprofilesctl", "set", value)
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
    controller = Controller()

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
            if self.path != "/status":
                return self.reply(404, {"error": "Not found"})
            with controller.lock:
                self.reply(200, controller.status())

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
