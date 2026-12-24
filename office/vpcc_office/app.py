import sys
import os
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
    data = data_directory()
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
        office = Office(data)
        start_daily_cleanup(ROOT, data)
        while True:
            login = Login(office)
            if login.exec() != QDialog.DialogCode.Accepted:
                break
            window = Window(office)
            # A local event loop lets closing the workspace return to the login dialog.
            from PySide6.QtCore import QEventLoop
            loop = QEventLoop()
            window.setAttribute(Qt.WidgetAttribute.WA_DeleteOnClose)
            window.destroyed.connect(loop.quit)
            window.show()
            loop.exec()
            office.logout()
    except Exception as exc:
        QMessageBox.critical(None, APP_NAME, f"Không thể mở hoặc tiếp tục ứng dụng:\n{exc}")
        return 1
    finally:
        if office:
            office.close()
        lock.unlock()
    return 0
