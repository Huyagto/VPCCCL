import sys
import os
import json
from pathlib import Path
from PySide6.QtCore import Qt, QLockFile
from PySide6.QtGui import QIcon
from PySide6.QtWidgets import QApplication, QDialog, QMessageBox
from .config import PROJECT_ROOT as ROOT, data_directory
from .services.office import Office
from .services.maintenance import start_daily_cleanup
from .ui.login import Login
from .ui.window import Window
from .ui.theme import STYLE
from .version import APP_NAME, VERSION

def main():
    app = QApplication(sys.argv)
    app.setApplicationName(APP_NAME)
    app.setApplicationVersion(VERSION)
    app.setOrganizationName("VPCC")
    app.setWindowIcon(QIcon(str(Path(__file__).parent / "assets/app.svg")))
    if os.name == "nt":
        import ctypes
        ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("VPCC.Office")
    app.setStyle("Fusion")
    app.setStyleSheet(STYLE)
    app.setQuitOnLastWindowClosed(False)
    from .services.storage import StorageSettings, ensure_host
    from .ui.storage_setup import StorageSetup, run_storage_task
    manager = StorageSettings()
    try:
        settings = manager.load()
    except (OSError, ValueError) as exc:
        QMessageBox.warning(None, APP_NAME, f"Không đọc được cấu hình kho. Hãy chọn lại nơi lưu:\n{exc}")
        settings = None
    if settings is None or "--storage-setup" in sys.argv:
        setup = StorageSetup(manager, settings)
        if setup.exec() != QDialog.DialogCode.Accepted: return 0
        settings = setup.selection
    try:
        resolved = manager.resolve(settings)
        if resolved["mode"] == "host":
            run_storage_task(lambda: ensure_host(resolved, manager.profile))
    except Exception as exc:
        QMessageBox.critical(None, APP_NAME, f"Không mở được kho đã chọn:\n{exc}")
        return 1
    data = resolved["root"]
    try:
        data.mkdir(parents=True, exist_ok=True)
    except OSError as exc:
        QMessageBox.critical(None, APP_NAME, f"Không mở được kho dữ liệu trên máy:\n{exc}")
        return 1
    lock = QLockFile(str(data / "office.lock"))
    lock.setStaleLockTime(0)
    if not lock.tryLock(0):
        QMessageBox.information(None, APP_NAME, "VPCC Office đang mở hoặc kho dữ liệu đang được sử dụng. Hãy trở lại cửa sổ đã mở.")
        return 0
    office = None
    try:
        if resolved["connection"]:
            from .services.shared import SharedOffice
            office = SharedOffice(data, resolved["connection"])
        else:
            office = Office(data)
            if resolved["mode"] in {"portable", "folder"}:
                office.cenm_shared_root = data / "cenm"
        start_daily_cleanup(ROOT, data)
        while True:
            login = Login(office)
            if login.exec() != QDialog.DialogCode.Accepted:
                break
            window = Window(office)
            change_storage = []
            # A local event loop lets closing the workspace return to the login dialog.
            from PySide6.QtCore import QEventLoop
            loop = QEventLoop()
            window.setAttribute(Qt.WidgetAttribute.WA_DeleteOnClose)
            window.destroyed.connect(loop.quit)
            window.show()
            # Capture the user's storage request before Qt deletes the window.
            def capture_storage():
                change_storage.append(getattr(window, "storage_change_requested", False))
            window.destroyed.connect(capture_storage)
            loop.exec()
            office.logout()
            if any(change_storage):
                office.close(); office = None
                lock.unlock()
                import subprocess
                args = [sys.executable]
                if not getattr(sys, "frozen", False): args.append(str(ROOT / "office/main.py"))
                subprocess.Popen([*args, "--storage-setup"], creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
                break
    except Exception as exc:
        QMessageBox.critical(None, APP_NAME, f"Không thể mở hoặc tiếp tục ứng dụng:\n{exc}")
        return 1
    finally:
        try:
            if office:
                try:
                    office.close()
                except (ConnectionError, PermissionError, ValueError):
                    # A failed LAN logout must not mask the operation error or retain the local app lock.
                    # Server-side CENM reservations remain intact; no automatic unlock on network loss.
                    pass
        finally:
            lock.unlock()
    return 0
