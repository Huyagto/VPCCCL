"""Inspect Office widgets at minimum size using temporary, disposable data."""
import json
import os
from pathlib import Path
import sys
import tempfile

os.environ["QT_QPA_PLATFORM"] = "offscreen"
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "office"))
from PySide6.QtTest import QTest
from PySide6.QtCore import Qt
from PySide6.QtGui import QFontDatabase
from PySide6.QtWidgets import QApplication, QPushButton
from pypdf import PdfWriter
from vpcc_office.services.office import Office
from vpcc_office.config import ROLES
from vpcc_office.ui.window import Window
from vpcc_office.ui.theme import STYLE


def main():
    output = ROOT / "tests/results/office-review-20261224"
    output.mkdir(parents=True, exist_ok=True)
    app = QApplication.instance() or QApplication([])
    for name in ("arial.ttf", "segoeui.ttf"):
        QFontDatabase.addApplicationFont(str(Path(os.environ.get("WINDIR", "C:/Windows")) / "Fonts" / name))
    app.setStyle("Fusion")
    app.setStyleSheet(STYLE)
    evidence = []
    with tempfile.TemporaryDirectory() as temp:
        office = Office(Path(temp) / "data")
        office.add_user("review", "review123", ROLES[0])
        office.login("review", "review123")
        source = Path(temp) / "review.pdf"
        writer = PdfWriter()
        for _ in range(3):
            writer.add_blank_page(width=595, height=842)
        writer.write(source)
        writer.close()
        imported = office.import_pdf(source)
        window = Window(office)
        window.refresh(imported)
        window.resize(1000, 650)
        window.show()
        QTest.qWait(150)
        for index in range(window.tabs.count()):
            window.tabs.setCurrentIndex(index)
            QTest.qWait(100)
            outside = []
            tab = window.tabs.widget(index)
            for button in tab.findChildren(QPushButton):
                point = button.mapTo(tab, button.rect().topLeft())
                if point.x() < 0 or point.x() + button.width() > tab.width():
                    outside.append(button.text())
            window.grab().save(str(output / f"minimum-tab-{index}.png"))
            evidence.append({"tab": index, "size": [window.width(), window.height()],
                             "tab_width": tab.width(), "buttons_outside": outside})
        count = len(office.files())
        window.apply_edit("rotate", [1])
        QTest.mouseClick(window.undo_button, Qt.MouseButton.LeftButton)
        assert not window.draft.dirty
        QTest.mouseClick(window.redo_button, Qt.MouseButton.LeftButton)
        assert window.draft.dirty and len(office.files()) == count
        QTest.mouseClick(window.save_draft_button, Qt.MouseButton.LeftButton)
        assert not window.draft.dirty and len(office.files()) == count + 1
        window.show_dossiers()
        QTest.qWait(200)
        window.grab().save(str(output / "minimum-dossiers.png"))
        evidence.append({"dossiers_size": [window.width(), window.height()],
                         "undo_redo_save_buttons": "passed"})
        window.close()
        app.processEvents()
        office.close()
    (output / "review.json").write_text(json.dumps(evidence, indent=2), encoding="utf-8")
    print(json.dumps(evidence))


if __name__ == "__main__":
    main()
