from PySide6.QtCore import QThread, Signal, Slot, Qt
from PySide6.QtWidgets import QDialog, QVBoxLayout, QLabel, QFormLayout, QLineEdit, QPushButton, QMessageBox, QComboBox
from ..config import ROLES, PROJECT_ROOT
from ..integrations.cenm import CenmSession
from ..version import APP_NAME, VERSION
import threading


class LoginJob(QThread):
    succeeded = Signal(object)
    failed = Signal(str)

    def __init__(self, username, password, root, parent):
        super().__init__(parent)
        self.username, self.password, self.root = username, password, root
        self.canceled = threading.Event()

    def run(self):
        session = None
        try:
            session = CenmSession(PROJECT_ROOT, self.root, canceled=self.canceled)
            session.login(self.username, self.password)
            if self.canceled.is_set():
                session.close()
            else:
                self.succeeded.emit(session)
                session = None
        except Exception as exc:
            if session:
                session.close()
            self.failed.emit(str(exc))
        finally:
            self.password = None

class Login(QDialog):
    def __init__(self, office):
        super().__init__()
        self.office = office
        self.setup = not office.has_users()
        self.job = None
        self.pending_close = False
        self.setWindowTitle(f"{APP_NAME} {VERSION} • Đăng nhập")
        self.setMinimumWidth(470)
        layout = QVBoxLayout(self)
        heading = QLabel(APP_NAME)
        heading.setObjectName("heading")
        layout.addWidget(heading)
        layout.addWidget(QLabel(f"Quản lý tài liệu văn phòng · Phiên bản {VERSION}"))
        layout.addWidget(QLabel("Dùng tài khoản CENM để tra cứu và mở hồ sơ PDF."))
        fields = QFormLayout()
        self.mode = QComboBox()
        self.mode.addItems(["Tài khoản CENM trực tuyến", "Dữ liệu trên máy (ngoại tuyến)"])
        if getattr(office, "shared", False):
            self.mode.setItemText(0, "Kho chung và tra cứu CENM")
            self.mode.setItemText(1, "Kho dữ liệu chung trong văn phòng")
            self.mode.setCurrentIndex(1)
        fields.addRow("Chế độ", self.mode)
        self.name = QLineEdit()
        self.password = QLineEdit()
        self.password.setEchoMode(QLineEdit.EchoMode.Password)
        self.password.setPlaceholderText("Ít nhất 6 ký tự")
        fields.addRow("Tài khoản", self.name)
        fields.addRow("Mật khẩu", self.password)
        layout.addLayout(fields)
        self.button = QPushButton("Đăng nhập CENM")
        self.button.setObjectName("primary")
        self.button.clicked.connect(self.submit)
        self.password.returnPressed.connect(self.submit)
        layout.addWidget(self.button)
        self.status = QLabel("Thông tin đăng nhập dùng để truy cập hồ sơ CENM của bạn.")
        self.status.setWordWrap(True)
        layout.addWidget(self.status)
        self.mode.currentIndexChanged.connect(self.update_mode)
        if getattr(office, "shared", False): self.update_mode()

    def update_mode(self):
        offline = self.mode.currentIndex() == 1
        if getattr(self.office, "shared", False):
            self.button.setText("Đăng nhập kho chung" if offline else "Đăng nhập kho chung và CENM")
            self.status.setText(f"Kho chung: {self.office.url}. Cần kết nối mạng văn phòng; không tự chuyển sang dữ liệu riêng trên máy.")
            return
        self.button.setText("Tạo quản trị trên máy" if offline and self.setup else "Đăng nhập trên máy" if offline else "Đăng nhập CENM")
        self.status.setText("Chế độ ngoại tuyến không xác thực CENM; chỉ dùng PDF và hồ sơ đã lưu trên máy."
                            if offline else "Cần mạng và Chrome. Đóng công cụ Scan/Audit trước khi mở phiên tra cứu.")

    def submit(self):
        if self.job and self.job.isRunning():
            return
        if self.mode.currentIndex() == 0:
            if not self.name.text().strip() or not self.password.text():
                self.status.setText("Nhập tài khoản và mật khẩu CENM.")
                return
            if getattr(self.office, "shared", False):
                try:
                    if not self.office.login(self.name.text(), self.password.text()):
                        raise ValueError("Sai tài khoản hoặc mật khẩu kho chung.")
                    self.office.acquire_cenm()
                except Exception as exc:
                    self.status.setText(str(exc))
                    return
            self.button.setEnabled(False)
            self.mode.setEnabled(False)
            self.name.setEnabled(False)
            self.password.setEnabled(False)
            self.status.setText("Đang xác thực với CENM…")
            self.job = LoginJob(self.name.text(), self.password.text(), self.office.root, self)
            self.job.succeeded.connect(self.online_success, Qt.ConnectionType.QueuedConnection)
            self.job.failed.connect(self.online_failure, Qt.ConnectionType.QueuedConnection)
            self.job.finished.connect(self.job_finished, Qt.ConnectionType.QueuedConnection)
            self.job.start()
            return
        try:
            if self.setup:
                self.office.add_user(self.name.text(), self.password.text(), ROLES[0])
                self.setup = False
            if not self.office.login(self.name.text(), self.password.text()):
                raise ValueError("Sai tài khoản, mật khẩu hoặc tài khoản đã khóa.")
            self.accept()
        except Exception as exc:
            QMessageBox.warning(self, "Không thể đăng nhập", str(exc))

    @Slot(object)
    def online_success(self, session):
        if self.pending_close:
            session.close()
            return
        try:
            self.office.accept_cenm_login(session, self.password.text())
            self.password.clear()
            self.accept()
        except Exception as exc:
            session.close()
            self.online_failure(str(exc))

    @Slot(str)
    def online_failure(self, message):
        self.status.setText(message)

    @Slot()
    def job_finished(self):
        if getattr(self.office, "shared", False) and not self.office.cenm_session:
            try: self.office.release_cenm()
            except Exception as exc: self.status.setText(str(exc))
        self.button.setEnabled(True)
        self.mode.setEnabled(True)
        self.name.setEnabled(True)
        self.password.setEnabled(True)
        if self.pending_close:
            super().reject()

    def reject(self):
        if self.job and self.job.isRunning():
            self.pending_close = True
            self.job.canceled.set()
            self.status.setText("Đang hủy và đóng phiên tra cứu…")
        else:
            super().reject()

    def closeEvent(self, event):
        if self.job and self.job.isRunning():
            self.reject()
            event.ignore()
        else:
            super().closeEvent(event)
