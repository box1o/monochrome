"""Narrow root helper for ASUS fan curves; accepts only the desktop user's socket.

The embedded controller runs the curve. No temperature polling or shell commands.
Automatic control is restored on service start, stop and failed curve writes.
"""

import argparse
import json
import logging
import math
import os
import pwd
import signal
import socket
import socketserver
import struct
from pathlib import Path

LOGGER = logging.getLogger(__name__)
SOCKET = "/run/mono-fans/control.sock"


class Fans:
    def __init__(self, root=Path("/sys/class/hwmon")):
        self.device = next(
            p
            for p in root.glob("hwmon*")
            if (p / "name").read_text().strip() == "asus_custom_fan_curve"
        )
        self.original = {
            p: p.read_text().strip() for p in self.device.glob("pwm[12]_auto_point*")
        }
        if len(self.original) != 32:
            raise RuntimeError("Expected two complete eight-point ASUS fan curves")
        self.percent = 60
        self.mode = "auto"
        self.auto()

    def auto(self):
        for fan in (1, 2):
            (self.device / f"pwm{fan}_enable").write_text("2")
        for path, value in self.original.items():
            path.write_text(value)
        # Writing a curve can disable it; explicitly leave both in firmware auto.
        for fan in (1, 2):
            (self.device / f"pwm{fan}_enable").write_text("2")
        self.mode = "auto"

    def curve(self, percent):
        try:
            for fan in (1, 2):
                for point in range(1, 9):
                    temp = int(
                        self.original[self.device / f"pwm{fan}_auto_point{point}_temp"]
                    )
                    # Keep the high-temperature end of the curve at full cooling.
                    duty = (
                        255 if temp >= 80 or point == 8 else round(percent * 255 / 100)
                    )
                    (self.device / f"pwm{fan}_auto_point{point}_pwm").write_text(
                        str(duty)
                    )
                (self.device / f"pwm{fan}_enable").write_text("1")
        except OSError:
            self.auto()
            raise

    def request(self, request):
        action, value = request.get("action"), request.get("value")
        if action == "mode":
            if value not in ("auto", "manual", "turbo"):
                raise ValueError("Mode must be auto, manual or turbo")
            if value == "auto":
                self.auto()
            else:
                self.curve(100 if value == "turbo" else self.percent)
                self.mode = value
        elif action == "speed":
            if (
                isinstance(value, bool)
                or not isinstance(value, (int, float))
                or not math.isfinite(value)
                or not 40 <= value <= 100
            ):
                raise ValueError("Fan speed must be 40 to 100 percent")
            self.percent = round(value)
            if self.mode == "manual":
                self.curve(self.percent)
        elif action != "status":
            raise ValueError("Unsupported fan action")
        enabled = [
            (self.device / f"pwm{fan}_enable").read_text().strip() for fan in (1, 2)
        ]
        if enabled != ["1", "1"]:
            self.mode = "auto"
        return {"mode": self.mode, "percent": self.percent}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--user", required=True)
    args = parser.parse_args()
    uid = pwd.getpwnam(args.user).pw_uid
    fans = Fans()

    class Handler(socketserver.StreamRequestHandler):
        def handle(self):
            self.connection.settimeout(3)
            _, peer_uid, _ = struct.unpack(
                "3i",
                self.connection.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12),
            )
            if peer_uid != uid:
                return
            try:
                line = self.rfile.readline(1025)
                if len(line) > 1024:
                    raise ValueError("Request too large")
                result = fans.request(json.loads(line))
                self.wfile.write(json.dumps({"ok": True, **result}).encode() + b"\n")
            except (ValueError, TypeError, AttributeError, OSError) as error:
                LOGGER.warning("Fan request rejected: %s", error)
                self.wfile.write(
                    json.dumps({"ok": False, "error": str(error)}).encode() + b"\n"
                )

    path = Path(SOCKET)
    path.unlink(missing_ok=True)

    def terminate(*_):
        raise SystemExit(0)

    signal.signal(signal.SIGTERM, terminate)
    try:
        with socketserver.UnixStreamServer(SOCKET, Handler) as server:
            os.chmod(SOCKET, 0o600)
            os.chown(SOCKET, uid, -1)
            server.serve_forever(poll_interval=1)
    finally:
        fans.auto()
        path.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
