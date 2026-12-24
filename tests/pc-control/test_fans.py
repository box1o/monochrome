"""Fan curve safety and firmware restoration tests without hardware writes."""

import importlib.util
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location(
    "fans", Path(__file__).parents[2] / "scripts/pc-control/fan_service.py"
)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class FanTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.device = self.root / "hwmon0"
        self.device.mkdir()
        (self.device / "name").write_text("asus_custom_fan_curve")
        for fan in (1, 2):
            (self.device / f"pwm{fan}_enable").write_text("2")
            for point in range(1, 9):
                (self.device / f"pwm{fan}_auto_point{point}_temp").write_text(
                    str((25 + point * 10) if fan == 1 else (30 + point * 6))
                )
                (self.device / f"pwm{fan}_auto_point{point}_pwm").write_text(
                    str(point * 20)
                )
        self.fans = module.Fans(self.root)

    def test_manual_preserves_full_cooling_at_high_temperature(self):
        self.fans.request({"action": "speed", "value": 40})
        self.fans.request({"action": "mode", "value": "manual"})
        for fan in (1, 2):
            self.assertEqual(
                (self.device / f"pwm{fan}_auto_point1_pwm").read_text(), "102"
            )
            self.assertEqual(
                (self.device / f"pwm{fan}_auto_point8_pwm").read_text(), "255"
            )

    def test_turbo_then_auto_restores_original_curve(self):
        self.fans.request({"action": "mode", "value": "turbo"})
        self.assertTrue(all(p.read_text() == "255" for p in self.device.glob("*_pwm")))
        self.fans.request({"action": "mode", "value": "auto"})
        self.assertTrue(all(p.read_text() == v for p, v in self.fans.original.items()))
        self.assertEqual(self.fans.request({"action": "status"})["mode"], "auto")

    def test_invalid_inputs_do_not_change_mode(self):
        for value in (0, 39, 101, True, "100", float("nan"), float("inf")):
            with self.assertRaises(ValueError):
                self.fans.request({"action": "speed", "value": value})
        with self.assertRaises(ValueError):
            self.fans.request({"action": "mode", "value": "off"})
        self.assertEqual(self.fans.mode, "auto")

    def test_speed_selection_does_not_enable_manual(self):
        self.fans.request({"action": "speed", "value": 75})
        self.assertEqual(self.fans.mode, "auto")
        self.assertEqual(self.fans.percent, 75)


if __name__ == "__main__":
    unittest.main()
