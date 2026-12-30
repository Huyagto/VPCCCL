from contextlib import closing
import json
from pathlib import Path
import sys
import tempfile
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'office'))
from vpcc_office.services.storage import StorageSettings, initialize_local
from vpcc_office.services.office import Office


class StorageTests(unittest.TestCase):
    def test_user_selects_folder_and_portable_copy_keeps_source(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve(); app = root/'app'; app.mkdir()
            profile = root/'profile'
            with closing(Office(profile)) as office:
                office.add_user('fixture', 'password', 'Quản trị')
            manager = StorageSettings(app, profile)
            settings = initialize_local(manager, {'mode':'portable'}, source=profile)
            self.assertEqual(manager.resolve(manager.load())['root'], app/'VPCCOffice-data')
            self.assertTrue((profile/'office.sqlite3').is_file())
            with closing(Office(app/'VPCCOffice-data')) as office:
                self.assertTrue(office.login('fixture','password'))
            (app/'VPCCOffice-data/office-store.json').unlink()
            with self.assertRaises(ValueError): manager.resolve(settings)

    def test_audit_records_machine_without_sensitive_values(self):
        with tempfile.TemporaryDirectory() as temporary:
            with closing(Office(Path(temporary))) as office:
                office.add_user('fixture','password','Quản trị')
                details = json.loads(office.db.execute('SELECT details_json FROM events').fetchone()[0])
                self.assertTrue(details['machine'])
                self.assertNotIn('password',json.dumps(details))

    def test_first_run_dialog_saves_selected_location(self):
        from PySide6.QtWidgets import QApplication
        from vpcc_office.ui.storage_setup import StorageSetup
        import time
        app = QApplication.instance() or QApplication([])
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve(); (root/'app').mkdir()
            manager = StorageSettings(root/'app', root/'profile')
            dialog = StorageSetup(manager)
            dialog.show(); dialog.mode.setCurrentIndex(2); dialog.path.setText(str(root/'chosen'))
            dialog.finish.click()
            deadline = time.monotonic()+10
            while dialog.isVisible():
                app.processEvents(); time.sleep(.02)
                if time.monotonic()>deadline: self.fail(dialog.status.text())
            self.assertEqual(manager.resolve(manager.load())['root'],root/'chosen')
            self.assertTrue((root/'chosen/office.sqlite3').is_file())
