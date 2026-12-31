"""Offline smoke check for the installed executable, with disposable data only."""
import argparse
import json
import os
from pathlib import Path
import tempfile
import time


def check_embedded_modules(app, window, root):
    import ctypes
    os.environ.update(CENM_DATA_DIR=str(root / "scan"), CENM_AUDIT_DATA_DIR=str(root / "audit"),
                      CENM_HISTORY_DIR=str(root / "scan/history"))
    kernel = ctypes.WinDLL("user32", use_last_error=True)
    kernel.GetParent.argtypes = [ctypes.c_void_p]
    kernel.GetParent.restype = ctypes.c_void_p
    manager = window.office.cenm_modules
    from .services.cenm_identity import CenmIdentity
    # Isolated UI fixture; no real server credentials or CENM requests.
    window.office.cenm_identity = CenmIdentity('release-check','temporary-test-only')

    def wait_until(predicate):
        end = time.monotonic() + 30
        while time.monotonic() < end:
            app.processEvents()
            if predicate():
                return
            if not manager.active and manager.process.returncode:
                raise RuntimeError("Internal CENM host failed to start")
            time.sleep(.025)
        raise RuntimeError("Internal CENM host did not respond")

    checks = []
    for mode in ("audit", "scan"):
        window.open_cenm_module(mode)
        wait_until(lambda: manager.state().get("ready"))
        state = manager.state()
        if state["busy"] or kernel.GetParent(state["hwnd"]) != int(window.cenm_panels[mode].surface.winId()):
            raise RuntimeError("CENM interface was not embedded inside Office")
        # Enumeration verifies that the native child controls are present, not just a blank HWND.
        titles = []
        callback_type = ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.c_void_p, ctypes.c_void_p)
        kernel.GetWindowTextW.argtypes = [ctypes.c_void_p, ctypes.c_wchar_p, ctypes.c_int]
        kernel.EnumChildWindows.argtypes = [ctypes.c_void_p, callback_type, ctypes.c_void_p]

        @callback_type
        def inspect(handle, _):
            text = ctypes.create_unicode_buffer(512)
            kernel.GetWindowTextW(handle, text, 512)
            titles.append(text.value)
            return True

        kernel.EnumChildWindows(state["hwnd"], inspect, None)
        if not any(("Ký theo khoảng ngày" if mode == "audit" else "Lịch sử thùng") in text for text in titles):
            raise RuntimeError("Missing native CENM controls")
        window.close_cenm_module()
        wait_until(lambda: not manager.active)
        checks.extend([mode + "-embedded-controls", mode + "-idle-close"])
    return checks


def run(argv):
    parser = argparse.ArgumentParser()
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--report", required=True)
    parser.add_argument("--native-modules", action="store_true")
    parser.add_argument("--shared-store", action="store_true")
    args = parser.parse_args(argv)
    if args.native_modules:
        os.environ.pop("QT_QPA_PLATFORM", None)
    else:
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
                if args.native_modules:
                    result["checks"].extend(check_embedded_modules(app, window, root))
                if args.shared_store:
                    from .server.smoke import run as check_shared
                    result["checks"].extend(check_shared(root / "lan"))
            finally:
                if window:
                    window.close()
                    app.processEvents()
                office.close()
    except Exception as exc:
        result["success"] = False
        result["error"] = str(exc)
    Path(args.report).write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0 if result["success"] else 1
