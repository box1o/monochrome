import importlib.util
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location(
    "agent", Path(__file__).parents[2] / "scripts/pc-control/agent.py"
)
agent = importlib.util.module_from_spec(spec)
spec.loader.exec_module(agent)


class ControllerTest(unittest.TestCase):
    def setUp(self):
        self.pc = agent.Controller()

    @patch.object(agent, "run")
    def test_media_gesture(self, command):
        self.pc.action("media_play_pause")
        command.assert_called_once_with("playerctl", "--player=" + agent.PLAYER, "play-pause")
        command.reset_mock()
        pc = agent.Controller(media_double_tap=True)
        with patch.object(agent.threading, "Timer") as timer:
            for _ in range(2):
                pc.action("media_play_pause")
                callback = timer.call_args.args[1]
                pc.action("media_play_pause")
                callback()
            self.assertEqual(command.call_count, 2)
            for call in command.call_args_list:
                self.assertEqual(call.args[-2:], ("position", "10+"))
            pc.action("media_play_pause")
            timer.call_args.args[1]()
            self.assertEqual(command.call_args.args[-1], "play-pause")

    @patch.object(agent, "run")
    def test_stop_supersedes_pending_tap(self, command):
        pc = agent.Controller(media_double_tap=True)
        with patch.object(agent.threading, "Timer") as timer:
            pc.action("media_play_pause")
            pc.action("media_stop")
            timer.call_args.args[1]()
        command.assert_called_once_with("playerctl", "--player=" + agent.PLAYER, "stop")

    @patch.object(agent, "run")
    def test_late_tap_does_not_seek(self, command):
        pc = agent.Controller(media_double_tap=True)
        with patch.object(agent.threading, "Timer") as timer:
            pc.action("media_play_pause")
            pc.tap_deadline = 0
            pc.action("media_play_pause")
            timer.call_args.args[1]()
        self.assertEqual([call.args[-1] for call in command.call_args_list], ["play-pause"] * 2)

    @patch.object(agent, "run")
    def test_forward_ten_seconds(self, command):
        self.assertEqual(self.pc.action("media_forward_10"), {"ok": True})
        command.assert_called_once_with("playerctl", "--player=" + agent.PLAYER, "position", "10+")

    @patch.object(agent, "run")
    def test_hermes_controls_are_opt_in_and_unit_is_fixed(self, command):
        self.assertIsNone(self.pc.hermes_status())
        with self.assertRaises(ValueError):
            self.pc.action("hermes_service", "restart")
        command.assert_not_called()
        server = agent.Controller(hermes_enabled=True, launcher_enabled=False)
        for invalid in (None, "enable", "restart other.service", {}, True):
            with self.assertRaises(ValueError):
                server.action("hermes_service", invalid)
        command.assert_not_called()
        server.action("hermes_service", "restart")
        command.assert_called_once_with("systemctl", "--no-ask-password", "restart", "mono-hermes.service")
        command.reset_mock()
        server.action("hermes_service", "refresh")
        command.assert_not_called()
        self.assertEqual(server.launchers(), [])

    @patch.object(agent, "run", return_value="ActiveState=active\nSubState=running\nMemoryCurrent=104857600\nNRestarts=2\nUnitFileState=enabled")
    def test_hermes_service_status(self, command):
        state = agent.Controller(hermes_enabled=True).hermes_status()
        self.assertEqual(state["state"], "active")
        self.assertEqual(state["memory_mib"], 100)
        self.assertEqual(state["restarts"], 2)

    @patch.object(agent, "run")
    def test_launcher_rejects_commands_and_unknown_ids(self, command):
        for value in (None, {}, "firefox; reboot", "/usr/bin/firefox", "missing"):
            with self.assertRaises(ValueError):
                self.pc.action("launch_app", value)
        command.assert_not_called()

    @patch.object(agent.Controller, "desktop")
    @patch.object(agent, "run")
    def test_launcher_uses_fixed_desktop_entry(self, command, desktop):
        path = Path("/usr/share/applications/firefox.desktop")
        with patch.object(self.pc, "launcher_path", return_value=path):
            result = self.pc.action("launch_app", "browser")
        self.assertTrue(result["ok"])
        desktop.assert_called_once_with("-j", "monitors")
        self.assertEqual(command.call_args.args[-4:], ("--", "gio", "launch", str(path)))
        with patch.object(self.pc, "launcher_path", return_value=None):
            with self.assertRaises(ValueError):
                self.pc.action("launch_app", "browser")

    @patch.object(agent, "run")
    def test_server_without_external_monitor_does_not_probe_ddc(self, command):
        server = agent.Controller(monitor_enabled=False)
        self.assertIsNone(server.monitor_brightness())
        command.assert_not_called()

    def test_metrics_are_cached_and_do_not_launch_commands(self):
        with patch.object(agent, "run") as command:
            first = self.pc.metrics()
            second = self.pc.metrics()
        command.assert_not_called()
        self.assertIs(first, second)
        self.assertGreaterEqual(first["memory_percent"], 0)
        self.assertLessEqual(first["memory_percent"], 100)
        self.assertGreater(first["memory_total_gib"], 0)

    @patch.object(agent, "run", side_effect=OSError("unsupported"))
    def test_status_does_not_collect_system_metrics(self, command):
        with patch.object(self.pc, "metrics") as metrics:
            self.pc.status()
            metrics.assert_not_called()

    def test_single_backlight_reads_kernel_files_without_a_subprocess(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            device = root / "display"
            device.mkdir()
            (device / "brightness").write_text("30")
            (device / "max_brightness").write_text("100")
            with (
                patch.object(agent, "Path", return_value=root),
                patch.object(agent, "run") as command,
            ):
                self.assertEqual(self.pc.laptop_brightness(), 30)
            command.assert_not_called()

    def test_status_cache_and_no_metadata_query_without_a_player(self):
        def command(*args):
            if args[0] == "playerctl":
                raise OSError("No active player")
            return "balanced" if args[0] == "powerprofilesctl" else "Volume: 0.50"

        with (
            patch.object(self.pc, "laptop_brightness", return_value=50),
            patch.object(self.pc, "monitor_brightness", return_value=None),
            patch.object(self.pc, "volume", return_value=50),
            patch.object(self.pc, "applications", return_value=[]),
            patch.object(agent, "run", side_effect=command) as run,
        ):
            first = self.pc.status()
            self.assertIs(self.pc.status(), first)
            self.assertEqual(run.call_count, 3)
            self.assertIsNone(first["media_title"])
            self.pc.action("volume", 20)
            self.assertEqual(self.pc.updated, 0)
            self.pc.status()
            self.assertEqual(run.call_count, 7)

    def test_monitor_probe_never_blocks_status_and_is_rate_limited(self):
        entered, release = threading.Event(), threading.Event()

        def probe(*args):
            entered.set()
            release.wait(2)
            return "VCP 10 C 40 100"

        with patch.object(agent, "run", side_effect=probe) as command:
            start = time.monotonic()
            self.assertIsNone(self.pc.monitor_brightness())
            self.assertLess(time.monotonic() - start, 0.2)
            self.assertTrue(entered.wait(1))
            self.pc.monitor_brightness()
            self.assertEqual(command.call_count, 1)
            release.set()
            with self.pc.monitor_lock:
                pass
            self.assertEqual(self.pc.monitor_brightness(), 40)
            self.assertEqual(command.call_count, 1)

    @patch.object(agent, "run", side_effect=OSError("display asleep"))
    def test_monitor_failure_preserves_value_and_backs_off(self, command):
        self.pc.monitor_value = 60
        self.pc.monitor_brightness()
        with self.pc.monitor_lock:
            pass
        self.assertEqual(self.pc.monitor_brightness(), 60)
        self.assertEqual(command.call_count, 1)

    @patch.object(agent, "run")
    def test_power_actions_use_fixed_commands(self, run):
        for action, command in [
            ("reboot", "reboot"),
            ("shutdown", "poweroff"),
            ("suspend", "suspend"),
        ]:
            self.pc.action(action)
            run.assert_called_with("systemctl", "--no-ask-password", command)

    @patch.object(agent.Controller, "desktop")
    def test_dpms_uses_lua_dispatch(self, desktop):
        self.pc.action("displays_off")
        desktop.assert_called_once_with(
            "eval", 'hl.dispatch(hl.dsp.dpms({ action = "off" }))'
        )

    @patch.object(agent.Controller, "desktop")
    def test_lock_uses_desktop_locker_without_admin_auth(self, desktop):
        self.pc.action("lock")
        desktop.assert_called_once_with(
            "eval", 'hl.dispatch(hl.dsp.exec_cmd("hyprlock"))'
        )

    @patch.object(agent, "run")
    def test_microphone_mute_requires_explicit_boolean(self, run):
        for value in (None, 0, 1, "true", "toggle"):
            with self.assertRaises(ValueError):
                self.pc.action("microphone_mute", value)
        run.assert_not_called()
        for muted in (True, False):
            self.pc.updated = 100
            self.pc.action("microphone_mute", muted)
            run.assert_called_with(
                "wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "1" if muted else "0"
            )
            self.assertEqual(self.pc.updated, 0)

    @patch.object(agent, "run")
    def test_profile_validation(self, run):
        with self.assertRaises(ValueError):
            self.pc.action("profile", "performance; reboot")
        run.assert_not_called()
        self.pc.action("profile", "balanced")
        run.assert_called_once_with("powerprofilesctl", "set", "balanced")

    @patch.object(agent, "run")
    def test_validation_and_fixed_command_arguments(self, run):
        for value in [-1, 101, True, "50; reboot", None]:
            with self.assertRaises(ValueError):
                self.pc.action("monitor", value)
        with self.assertRaises(ValueError):
            self.pc.action("shell")
        run.assert_not_called()
        self.pc.action("monitor", 30)
        run.assert_called_once_with("ddcutil", "setvcp", "10", "30")


if __name__ == "__main__":
    unittest.main()
