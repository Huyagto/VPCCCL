import json
import os
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "office"))
from vpcc_office.integrations.modules import CenmModules


class ModuleTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.manager = CenmModules(self.root / "office-data", self.root / "project")

    def test_legacy_data_is_used_in_place_from_dist(self):
        project = self.root / "project"
        (project / "CENMAudit").mkdir(parents=True)
        (project / "CENMScan-backup/history").mkdir(parents=True)
        journal = project / "CENMAudit/signing-journal/important.json"
        journal.parent.mkdir()
        journal.write_text("preserve")
        self.manager.project = project / "dist"
        with patch.dict(os.environ, {}, clear=True):
            scan, audit, history = self.manager.data_paths()
        self.assertEqual(audit, project / "CENMAudit")
        self.assertEqual(history, project / "CENMScan-backup/history")
        self.assertEqual(journal.read_text(), "preserve")

    def test_fresh_install_uses_office_data(self):
        with patch.dict(os.environ, {}, clear=True):
            scan, audit, history = self.manager.data_paths()
        self.assertEqual(audit, self.manager.data / "cenm/CENMAudit")
        self.assertEqual(history, scan / "history")

    def test_start_has_no_secret_arguments_and_no_inherited_queue(self):
        modules = self.root / "modules"
        modules.mkdir()
        from vpcc_office.services.cenm_identity import CenmIdentity
        self.manager.identity = CenmIdentity('fixture-account','private-login-secret')
        with patch.object(self.manager, "module_directory", return_value=modules), \
             patch("vpcc_office.integrations.cenm.active_legacy_tools", return_value=[]), \
             patch("vpcc_office.integrations.modules.subprocess.Popen") as popen, \
             patch.dict(os.environ, {"CENM_TOKEN_PIN": "private-pin", "CENM_QUEUE_PATH": "stale-queue"}):
            self.manager.launch("audit", 123)
        args, options = popen.call_args
        self.assertNotIn("private-pin", str(args))
        self.assertNotIn('private-login-secret',str(args))
        self.assertNotIn('private-login-secret',str(options['env']))
        popen.return_value.stdin.write.assert_called_once()
        popen.return_value.stdin.close.assert_called_once()
        self.assertNotIn("CENM_TOKEN_PIN", options["env"])
        self.assertNotIn("CENM_QUEUE_PATH", options["env"])
        self.assertNotIn(".exe", args[0][-1])
        self.assertEqual(options["env"]["VPCC_CENM_PARENT"], "123")

    def test_close_waits_for_fresh_idle_state_and_never_kills_worker(self):
        self.manager.process = Mock(pid=123)
        self.manager.process.poll.return_value = None
        self.manager.status_path = self.root / "status.json"
        self.manager.command_path = self.root / "command.txt"
        for state in ({}, {"utc": 0, "busy": False}, {"utc": time.time()*1000, "busy": True}):
            self.manager.status_path.write_text(json.dumps(state))
            self.assertFalse(self.manager.request_close())
            self.assertFalse(self.manager.command_path.exists())
        self.manager.status_path.write_text(json.dumps({"pid": 123, "hwnd": 456, "utc": time.time()*1000, "busy": False}))
        self.assertFalse(self.manager.request_close())
        self.assertEqual(self.manager.command_path.read_text(), "close")
        self.manager.process.kill.assert_not_called()
        self.manager.process.terminate.assert_not_called()

    def test_second_session_is_rejected(self):
        with patch("vpcc_office.integrations.cenm.active_legacy_tools", return_value=["existing"]):
            with self.assertRaises(RuntimeError):
                self.manager.launch("scan", 123)

    def test_window_blocks_busy_close_then_waits_for_native_idle_exit(self):
        from PySide6.QtWidgets import QApplication
        from vpcc_office.services.office import Office
        from vpcc_office.ui.window import Window
        app = QApplication.instance() or QApplication([])
        office = Office(self.root / "ui-data")
        office.add_user("fixture-admin", "temporary-pass", "Quản trị")
        office.login("fixture-admin", "temporary-pass")
        window = Window(office)
        manager = office.cenm_modules
        manager.process = Mock(pid=123)
        manager.process.poll.return_value = None
        manager.status_path = self.root / "status.json"
        manager.command_path = self.root / "command.txt"

        def state(busy):
            manager.status_path.write_text(json.dumps({"pid": 123, "hwnd": 456, "utc": time.time()*1000, "busy": busy}))

        try:
            window.show()
            state(True)
            with patch("vpcc_office.ui.window.QMessageBox.information") as notice:
                self.assertFalse(window.close())
                notice.assert_called_once()
            self.assertTrue(window.isVisible())
            self.assertFalse(manager.command_path.exists())
            state(False)
            self.assertFalse(window.close())
            self.assertTrue(window.isVisible())
            self.assertEqual(manager.command_path.read_text(), "close")
            # A task started just before the host consumed Close: wait safely, then retry.
            manager.command_path.unlink()
            state(True)
            window.poll_cenm_module()
            self.assertFalse(manager.command_path.exists())
            state(False)
            window.poll_cenm_module()
            self.assertTrue(manager.command_path.exists())
            manager.process.poll.return_value = 0
            manager.process.returncode = 0
            window.poll_cenm_module()
            app.processEvents()
            self.assertFalse(window.isVisible())
            manager.process.kill.assert_not_called()
            manager.process.terminate.assert_not_called()
        finally:
            manager.process.poll.return_value = 0
            manager.process.returncode = 0
            window.close()
            office.close()


if __name__ == "__main__":
    unittest.main()
