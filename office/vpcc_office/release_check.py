"""Offline smoke check for the installed executable, with disposable data only."""
import argparse
import json
import os
from pathlib import Path
import tempfile


def run(argv):
    parser = argparse.ArgumentParser()
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--report", required=True)
    args = parser.parse_args(argv)
    os.environ["QT_QPA_PLATFORM"] = "offscreen"
    from PySide6.QtWidgets import QApplication
    from PySide6.QtGui import QFontDatabase
    from PySide6.QtCore import QSize
    from pypdf import PdfWriter
    from .services.office import Office
    from .ui.window import Window
    from .ui.theme import STYLE
    from .version import VERSION
    app = QApplication.instance() or QApplication([])
    app.setStyle("Fusion")
    app.setStyleSheet(STYLE)
    for name in ("arial.ttf", "segoeui.ttf"):
        QFontDatabase.addApplicationFont(str(Path(os.environ.get("WINDIR", "C:/Windows")) / "Fonts" / name))
    result = {"version": VERSION, "success": False}
    try:
        with tempfile.TemporaryDirectory(prefix="vpcc-release-check-") as temp:
            root = Path(temp)
            office = Office(root / "data")
            window = None
            try:
                office.add_user("release-check", "temporary-test-only", "Quản trị")
                if not office.login("release-check", "temporary-test-only"):
                    raise RuntimeError("Offline login failed")
                original = root / "sample.pdf"
                writer = PdfWriter()
                writer.add_blank_page(width=300, height=400)
                writer.write(original)
                writer.close()
                source = office.import_pdf(original)
                before = source.read_bytes()
                window = Window(office)
                window.refresh(source)
                window.resize(1000, 650)
                window.show()
                app.processEvents()
                window.apply_edit("rotate", [1])
                window.undo_button.click()
                if window.draft.dirty:
                    raise RuntimeError("Undo failed")
                window.redo_button.click()
                if not window.draft.dirty or len(office.files()) != 1:
                    raise RuntimeError("Draft was not kept in memory")
                window.save_draft_button.click()
                app.processEvents()
                if window.draft.dirty or len(office.files()) != 2 or source.read_bytes() != before:
                    raise RuntimeError("Save or original preservation failed")
                image = window.pdf.render(0, QSize(160, 160))
                if image.isNull():
                    raise RuntimeError("Qt PDF rendering failed")
                if not window.grab().save(str(Path(args.report).with_suffix(".png"))):
                    raise RuntimeError("UI screenshot failed")
                result.update(success=True, checks=["sqlite", "offline-login", "pdf-import", "draft", "undo", "redo", "save-version", "original-preserved", "qt-pdf-render", "ui"])
            finally:
                if window:
                    window.close()
                    app.processEvents()
                office.close()
    except Exception as exc:
        result["error"] = str(exc)
    Path(args.report).write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0 if result["success"] else 1
