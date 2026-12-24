from contextlib import closing
from io import BytesIO
import os
from pathlib import Path
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"office"))
from pypdf import PdfWriter
from vpcc_office.services.office import Office


class SessionFixture:
    username="employee"
    authenticated=True

    def __init__(self):
        self.canceled=threading.Event()
        self.days=[]

    def lookup_date(self, day, progress=None):
        self.days.append(day)
        if progress: progress(1,1)
        return [{"id":"1","date":day,"scc":"001","name":"Nguyễn Văn A","number":"HS01","search_text":"Nguyễn Văn A","page":1},
                {"id":"2","date":day,"scc":"002","name":"Trần Thị B","number":"HS02","search_text":"Trần Thị B","page":1}]

    def attachments(self, dossier):
        return [{"id":"file-"+dossier,"name":"Hồ sơ.pdf","type":"VB"}]

    def download(self, dossier, attachment):
        writer=PdfWriter(); writer.add_blank_page(width=300,height=400)
        output=BytesIO();writer.write(output);writer.close();return output.getvalue()

    def close(self): self.authenticated=False

    def login(self, username, password):
        self.username=username
        self.authenticated=True


class CenmUiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        os.environ.setdefault("QT_QPA_PLATFORM","offscreen")
        from PySide6.QtWidgets import QApplication
        from PySide6.QtGui import QFontDatabase
        cls.app=QApplication.instance() or QApplication([])
        for font in ("arial.ttf","segoeui.ttf"):
            QFontDatabase.addApplicationFont(str(Path(os.environ.get("WINDIR","C:/Windows"))/"Fonts"/font))

    def wait_for(self, callback):
        from PySide6.QtTest import QTest
        deadline=time.monotonic()+5
        while not callback():
            if time.monotonic()>deadline:self.fail("UI worker did not finish")
            QTest.qWait(20)

    def test_date_automatically_lists_filters_opens_pdf_and_saves_only_on_click(self):
        from PySide6.QtCore import QDate, Qt
        from PySide6.QtTest import QTest
        from vpcc_office.ui.window import Window
        from vpcc_office.ui.theme import STYLE
        with tempfile.TemporaryDirectory() as temp, closing(Office(Path(temp))) as office:
            session=SessionFixture()
            office.accept_cenm_login(session,"123456")
            window=Window(office)
            self.app.setStyle("Fusion");self.app.setStyleSheet(STYLE)
            window.resize(1360,880);window.show()
            panel=window.lookup_panel
            panel.day.setDate(QDate(2026,12,16))
            self.wait_for(lambda: not panel.busy and panel.table.rowCount()==2)
            self.assertEqual(session.days[-1],"2026-12-16")
            panel.query.setText("nguyen")
            self.assertEqual(panel.table.rowCount(),1)
            panel.table.selectRow(0)
            self.wait_for(lambda: not panel.busy and panel.files.count()==1)
            panel.files.setCurrentRow(0)
            QTest.mouseClick(panel.open_button,Qt.MouseButton.LeftButton)
            self.wait_for(lambda: not panel.busy and window.draft is not None)
            self.assertEqual(window.pdf.pageCount(),1)
            initial=len(office.files())
            QTest.qWait(350)
            before_image = window.viewer.viewport().grab().toImage()
            window.apply_edit("text",[1],"Bản sửa chưa lưu",options={"x":10,"y":10})
            self.assertEqual(len(office.files()),initial)
            self.assertIn("chưa",window.pdf.getAllText(0).text())
            QTest.qWait(350)
            after_image = window.viewer.viewport().grab().toImage()
            self.assertEqual(before_image.size(), after_image.size())
            self.assertNotEqual(bytes(before_image.constBits()), bytes(after_image.constBits()))
            folder=Path(__file__).parent/"results";folder.mkdir(exist_ok=True)
            window.grab().save(str(folder/"office-draft-cenm.png"))
            QTest.mouseClick(window.save_draft_button,Qt.MouseButton.LeftButton)
            self.assertEqual(len(office.files()),initial+1)
            self.assertFalse(window.draft.dirty)
            window.close()

    def test_online_login_worker_maps_the_verified_account_on_ui_thread(self):
        from vpcc_office.ui.login import Login
        from PySide6.QtWidgets import QDialog
        with tempfile.TemporaryDirectory() as temp, closing(Office(Path(temp))) as office:
            session=SessionFixture()
            dialog=Login(office)
            dialog.name.setText("employee")
            dialog.password.setText("server-password")
            with patch("vpcc_office.ui.login.CenmSession",return_value=session):
                dialog.submit()
                self.assertFalse(dialog.password.isEnabled())
                self.wait_for(lambda: dialog.button.isEnabled())
            self.assertEqual(dialog.result(),QDialog.DialogCode.Accepted)
            self.assertEqual(office.current["name"],"employee")
            self.assertTrue(office.login("employee","server-password"))
            self.assertEqual(dialog.password.text(),"")
            dialog.deleteLater()


if __name__ == "__main__":unittest.main()
