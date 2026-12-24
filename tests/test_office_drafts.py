import hashlib
from io import BytesIO
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"office"))
from pypdf import PdfReader, PdfWriter
from vpcc_office.services.office import Office
from vpcc_office.config import ROLES


class DraftTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtWidgets import QApplication, QDialog
        from PySide6.QtGui import QFontDatabase
        cls.app = QApplication.instance() or QApplication([])
        for name in ("arial.ttf", "segoeui.ttf"):
            QFontDatabase.addApplicationFont(str(Path(os.environ.get("WINDIR", "C:/Windows"))/"Fonts"/name))

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.office = Office(self.root/"data")
        self.office.add_user("admin", "123456", ROLES[0])
        self.office.login("admin", "123456")
        path = self.root/"source.pdf"
        writer = PdfWriter()
        for _ in range(3):
            writer.add_blank_page(width=300, height=400)
        writer.write(path)
        writer.close()
        self.source = self.office.import_pdf(path)

    def tearDown(self):
        self.office.close()
        self.temp.cleanup()

    def counts(self):
        return (len(self.office.files()), self.office.db.execute("SELECT COUNT(*) FROM events").fetchone()[0])

    def test_changes_undo_redo_do_not_publish_until_save(self):
        before = self.counts()
        original = self.source.read_bytes()
        draft = self.office.new_draft(self.source)
        draft.apply("rotate", [1])
        rotated = draft.content
        self.assertEqual(PdfReader(BytesIO(rotated)).pages[0].rotation, 90)
        draft.apply("delete", [3])
        self.assertEqual(draft.page_count, 2)
        draft.undo()
        self.assertEqual(draft.content, rotated)
        draft.redo()
        self.assertEqual(draft.page_count, 2)
        self.assertEqual(self.counts(), before)
        self.assertEqual(self.source.read_bytes(), original)
        saved = self.office.save_draft(draft)
        self.assertEqual(saved.read_bytes(), draft.content)
        self.assertEqual(self.office.document_info(saved)["version"], 2)
        self.assertEqual(self.counts(), (before[0]+1, before[1]+1))
        self.assertEqual(self.office.document_history(saved)[0]["action"], "draft_saved")

    def test_invalid_edit_branch_redaction_and_conflict(self):
        draft = self.office.new_draft(self.source)
        original = draft.content
        before = self.counts()
        with self.assertRaises(ValueError):
            draft.apply("delete", [1,2,3])
        self.assertEqual(draft.content, original)
        draft.apply("delete", [3])
        draft.undo()
        draft.apply("rotate", [1])
        self.assertFalse(draft.can_redo)
        draft.redact({1: [(.1,.1,.2,.2)]}, dpi=150)
        self.assertEqual(self.counts(), before)
        draft.undo()
        self.assertEqual(PdfReader(BytesIO(draft.content)).pages[0].rotation, 90)
        self.source.write_bytes(original+b"\n% changed outside")
        with self.assertRaises(ValueError):
            self.office.save_draft(draft)
        self.assertTrue(draft.dirty)
        self.assertEqual(self.counts(), before)
        self.assertFalse(list(self.office.documents.glob("*.tmp")))

    def test_main_view_displays_draft_and_preserves_it_during_search(self):
        from vpcc_office.ui.window import Window
        window = Window(self.office)
        window.refresh(self.source)
        before = self.counts()
        self.assertIn("source.pdf", window.files.item(0).text())
        self.assertIn("Bản 1", window.files.item(0).text())
        self.assertNotIn("\n0 KB", window.files.item(0).text())
        window.apply_edit("text", [1], "Bản nháp tiếng Việt", options={"x":10,"y":10})
        self.assertIn("nháp", window.pdf.getAllText(0).text())
        self.assertTrue(window.save_draft_button.isEnabled())
        self.assertTrue(window.undo_button.isEnabled())
        window.search.setText("does-not-match")
        self.assertEqual(window.selected(), self.source)
        self.assertTrue(window.draft.dirty)
        self.assertEqual(self.counts(), before)
        window.undo_draft()
        self.assertFalse(window.draft.dirty)
        window.redo_draft()
        self.assertTrue(window.draft.dirty)
        with patch.object(window, "confirm_leave_draft", return_value=False):
            self.assertFalse(window.close())
        saved = window.save_draft()
        self.assertTrue(saved.exists())
        self.assertFalse(window.draft.dirty)
        self.assertIn("nháp", window.pdf.getAllText(0).text())
        window.close()

    def test_large_view_is_the_current_draft_without_saving(self):
        from PySide6.QtCore import QTimer
        from PySide6.QtWidgets import QApplication, QDialog
        from PySide6.QtPdfWidgets import QPdfView
        from vpcc_office.ui.window import Window
        window = Window(self.office)
        window.refresh(self.source)
        window.apply_edit("delete", [3])
        window.go_page(2)
        before = self.counts()
        observed = []
        def inspect():
            modal = next((d for d in window.findChildren(QDialog) if d.isVisible()), None)
            if modal is None:
                QTimer.singleShot(30, inspect)
                return
            viewer = modal.findChild(QPdfView)
            observed.append((viewer.document().pageCount(), viewer.pageNavigator().currentPage()))
            modal.accept()
        QTimer.singleShot(20, inspect)
        window.large_preview()
        self.assertEqual(observed, [(2, 1)])
        self.assertEqual(self.counts(), before)
        window.discard_draft()
        window.close()

    def test_failed_save_preserves_the_draft_and_does_not_leave_a_new_file(self):
        import sqlite3
        draft=self.office.new_draft(self.source)
        draft.apply("rotate",[1])
        before=self.counts()
        with patch.object(self.office.catalog,"register",side_effect=sqlite3.OperationalError("fixture disk full")):
            with self.assertRaises(sqlite3.OperationalError):
                self.office.save_draft(draft)
        self.assertTrue(draft.dirty)
        self.assertEqual(self.counts(),before)
        self.assertEqual(list(self.office.documents.glob("*.pdf")),[self.source])

    def test_failed_save_from_close_dialog_keeps_window_and_draft(self):
        from PySide6.QtCore import QTimer
        from PySide6.QtWidgets import QMessageBox
        from vpcc_office.ui.window import Window
        window=Window(self.office)
        window.refresh(self.source)
        window.apply_edit("rotate",[1])
        window.show()
        before=self.counts()
        def choose_save():
            box=next(box for box in window.findChildren(QMessageBox) if box.isVisible())
            next(button for button in box.buttons() if button.text()=="Lưu bản mới").click()
        QTimer.singleShot(20,choose_save)
        with patch.object(self.office,"save_draft",side_effect=OSError("fixture disk full")), \
             patch.object(QMessageBox,"warning") as warning:
            self.assertFalse(window.close())
            warning.assert_called_once()
        self.assertTrue(window.isVisible())
        self.assertTrue(window.draft.dirty)
        self.assertEqual(self.counts(),before)
        window.discard_draft()
        window.close()


if __name__ == "__main__":
    unittest.main()
