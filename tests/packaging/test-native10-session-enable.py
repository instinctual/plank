"""Exercise the packaged GNOME login helper without touching user settings."""
from pathlib import Path
import runpy
import unittest
from unittest.mock import Mock

helper = Path(__file__).resolve().parents[2] / "packaging/host/linux/native10/plank-native10-enable"
module = runpy.run_path(str(helper))
uuid = module["UUID"]


class SessionEnableTests(unittest.TestCase):
    def settings(self, enabled=(), disabled=(), global_disable=False, writable=True):
        settings = Mock()
        settings.get_strv.side_effect = {"enabled-extensions": enabled, "disabled-extensions": disabled}.__getitem__
        settings.get_boolean.return_value = global_disable
        settings.is_writable.return_value = writable
        return settings

    def test_first_and_existing_users(self):
        for initial in ([], ["other", "another"]):
            settings = self.settings(initial)
            module["enable"](settings)
            settings.set_strv.assert_called_once_with("enabled-extensions", [*initial, uuid])

    def test_respect_user_and_admin_settings(self):
        for settings in (self.settings(enabled=[uuid]), self.settings(disabled=[uuid]),
                         self.settings(global_disable=True), self.settings(writable=False)):
            module["enable"](settings)
            settings.set_strv.assert_not_called()


if __name__ == "__main__":
    unittest.main()
