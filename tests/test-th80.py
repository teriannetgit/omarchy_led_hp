"""Exercise the bundled LED helper without USB access."""
import contextlib
import io
import runpy
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

helper = runpy.run_path(str(Path(__file__).resolve().parents[1] / "th80-led"))
parse = helper["parse_args"]
static = "led --effect static --brightness 3 --rainbow 0 --color 0050FF".split()


class KeyboardTests(unittest.TestCase):
    def setUp(self):
        self.cfg = bytearray(range(48))
        self.commands = []

    def send(self, cmd, data=b"", offset=0):
        self.commands.append(cmd)
        if cmd == 5:
            return self.cfg[offset:offset + 4]
        if cmd == 6:
            self.cfg[:] = data

    def test_select_control_interface_only(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            node = root / "hidraw3/device"
            node.mkdir(parents=True)
            (node / "uevent").write_text(helper["HID_ID"])
            (node / "report_descriptor").write_bytes(b"keyboard")
            self.assertIsNone(helper["find_device"](root))
            (node / "report_descriptor").write_bytes(helper["CONTROL"])
            self.assertEqual(helper["find_device"](root), Path("/dev/hidraw3"))
            (node / "uevent").write_text("HID_ID=0003:0000320F:00005088")
            self.assertIsNone(helper["find_device"](root))

    def test_packet(self):
        frame = helper["packet"](6, bytes([255, 128]), 4)
        self.assertEqual(len(frame), 64)
        self.assertEqual(frame[:10], bytes.fromhex("04 8b 01 06 02 04 00 00 ff 80"))

    def test_preserve_non_led_bytes_and_stamp_clock(self):
        updated = helper["update_led"](self.cfg, parse(static), datetime(2026, 12, 20, 18, 45, 59))
        expected = self.cfg.copy()
        expected[1:3] = bytes([6, 3])
        expected[5:9] = bytes.fromhex("00 00 50 ff")
        expected[35:42] = bytes.fromhex("59 45 18 00 20 12 26")
        self.assertEqual(updated, expected)

    def test_status_and_unchanged_settings_never_write(self):
        run = helper["run"]
        self.assertTrue(run(self.send, parse(["--json", "status"]))["ok"])
        self.assertNotIn(6, self.commands)
        self.assertEqual(run(self.send, parse(static))["led"]["color"], "0050FF")
        self.assertEqual(self.commands[-3:], [1, 6, 2])
        run(self.send, parse(static))
        self.assertEqual(self.commands.count(6), 1)

    def test_animations_and_power(self):
        for name, effect in (("wave", 1), ("spectrum", 4), ("breathing", 5)):
            argv = f"led --effect {name} --brightness 9 --speed 0 --rainbow 1".split()
            led = helper["run"](self.send, parse(argv))["led"]
            self.assertEqual((led["effect"], led["speed"], led["rainbow"]), (effect, 0, True))
        self.assertFalse(helper["run"](self.send, parse(["led", "--off"]))["led"]["on"])

    def test_short_read_aborts(self):
        self.cfg = self.cfg[:47]
        with self.assertRaises(OSError):
            helper["run"](self.send, parse(static))
        self.assertNotIn(6, self.commands)

    def test_reject_invalid_settings_and_non_led_commands(self):
        for args in (static[:-1] + ["BAD"], static + ["--speed", "10"],
                     static + ["--brightness", "0"], ["led", "--off", "--rainbow", "1"],
                     ["screen"], ["upload"], ["sync-time"]):
            with self.subTest(args=args), contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                parse(args)


if __name__ == "__main__":
    unittest.main()
