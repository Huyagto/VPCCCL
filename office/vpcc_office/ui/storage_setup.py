"""First-run and later storage choices, shared by portable EXE and MSI installs."""
from pathlib import Path
from PySide6.QtCore import QThread, Signal
from PySide6.QtWidgets import (
    QCheckBox, QComboBox, QDialog, QFileDialog, QFormLayout, QHBoxLayout,
    QLabel, QLineEdit, QProgressBar, QPushButton, QVBoxLayout,
)
from ..services.storage import initialize_host, initialize_local


class StorageJob(QThread):
    result = Signal(object)
    failed = Signal(str)

    def __init__(self, function, parent):
        super().__init__(parent)
        self.function = function

    def run(self):
        try: self.result.emit(self.function())
        except Exception as exc: self.failed.emit(str(exc))
        finally: self.function = None


class StorageSetup(QDialog):
    modes = ("existing", "portable", "folder", "shared", "host")

    def __init__(self, manager, previous=None, parent=None):
        super().__init__(parent)
        self.manager, self.selection, self.job = manager, None, None
        self.source = None
        try:
            current = manager.resolve(previous or {"mode": "existing"})
            if not current["connection"] and (current["root"] / "office.sqlite3").is_file(): self.source = current["root"]
        except Exception:
            pass
        self.setWindowTitle("VPCC Office · Chọn nơi lưu dữ liệu")
        self.setMinimumWidth(640)
        layout = QVBoxLayout(self)
        title = QLabel("Dữ liệu của bạn được lưu ở đâu?"); title.setObjectName("heading")
        layout.addWidget(title)
        note = QLabel("Chọn khi thiết lập, không cần định sẵn lúc làm app. Có thể đổi lại tại Trợ giúp → Nơi lưu dữ liệu.")
        note.setWordWrap(True); layout.addWidget(note)
        form = QFormLayout(); layout.addLayout(form)
        self.mode = QComboBox()
        self.mode.addItems(["Tiếp tục dữ liệu cũ trên máy", "Mang dữ liệu theo thư mục app (portable)",
                            "Lưu tại thư mục tôi chọn", "Kết nối kho chung nhiều máy", "Máy này giữ kho chung nhiều máy"])
        form.addRow("Cách sử dụng", self.mode)
        path_row = QHBoxLayout()
        self.path = QLineEdit(); self.browse = QPushButton("Chọn…")
        self.browse.clicked.connect(self.pick)
        path_row.addWidget(self.path, 1); path_row.addWidget(self.browse)
        self.path_label = QLabel("Thư mục dữ liệu")
        form.addRow(self.path_label, path_row)
        self.description = QLabel(); self.description.setWordWrap(True); layout.addWidget(self.description)
        self.copy = QCheckBox("Sao chép dữ liệu đang có; giữ nguyên kho cũ")
        self.copy.setChecked(bool(self.source)); layout.addWidget(self.copy)
        self.share_label = QLabel("Đường dẫn chia sẻ (nếu đã có)")
        self.share = QLineEdit(); self.share.setPlaceholderText(r"\\MAY-KHO\Office — có thể cấu hình sau")
        form.addRow(self.share_label, self.share)
        self.name_label, self.password_label = QLabel("Quản trị đầu tiên"), QLabel("Mật khẩu quản trị")
        self.name, self.password = QLineEdit(), QLineEdit(); self.password.setEchoMode(QLineEdit.EchoMode.Password)
        self.password.setPlaceholderText("Ít nhất 6 ký tự; chỉ dùng khi tạo kho mới")
        form.addRow(self.name_label, self.name); form.addRow(self.password_label, self.password)
        self.progress = QProgressBar(); self.progress.setRange(0, 0); self.progress.hide(); layout.addWidget(self.progress)
        self.status = QLabel(); self.status.setWordWrap(True); layout.addWidget(self.status)
        buttons = QHBoxLayout(); buttons.addStretch()
        self.cancel, self.finish = QPushButton("Để sau / Đóng"), QPushButton("Lưu và bắt đầu")
        self.finish.setObjectName("primary")
        self.cancel.clicked.connect(self.reject); self.finish.clicked.connect(self.submit)
        buttons.addWidget(self.cancel); buttons.addWidget(self.finish); layout.addLayout(buttons)
        self.mode.currentIndexChanged.connect(self.update_mode)
        self.copy.toggled.connect(self.update_accounts)
        if previous and previous.get("mode") in self.modes: self.mode.setCurrentIndex(self.modes.index(previous["mode"]))
        self.update_mode()
        if previous:
            self.path.setText(previous.get("path", previous.get("connection", previous.get("host_folder", self.path.text()))))

    def update_mode(self):
        mode = self.modes[self.mode.currentIndex()]
        automatic = mode in {"existing", "portable"}
        self.path.setEnabled(not automatic); self.browse.setEnabled(not automatic)
        self.path_label.setText("Tệp kết nối kho chung" if mode == "shared" else "Thư mục dữ liệu")
        if mode == "existing": self.path.setText(str(self.manager.profile))
        elif mode == "portable": self.path.setText(str(self.manager.app_folder / "VPCCOffice-data"))
        else: self.path.clear()
        descriptions = {
            "existing": "Giữ nguyên tài khoản, PDF và lịch sử đã lưu trên máy này.",
            "portable": "Database, PDF và tiến độ nằm trong thư mục VPCCOffice-data cạnh app. Khi chuyển máy, mang cả thư mục app và dữ liệu.",
            "folder": "Chọn kho Office có sẵn hoặc nơi tạo kho mới. Đường dẫn được nhớ cho tài khoản Windows này.",
            "shared": "Chọn office-connection.json tại kho chung. Nhiều máy truy cập qua LAN; không mở trực tiếp SQLite trên ổ mạng.",
            "host": "Chọn nơi máy này giữ database và PDF. Dịch vụ dữ liệu được khởi chạy tự động khi mở Office trên máy này; các máy khác kết nối qua LAN.",
        }
        self.description.setText(descriptions[mode])
        self.copy.setVisible(mode in {"portable", "folder", "host"} and bool(self.source))
        for control in (self.share_label, self.share): control.setVisible(mode == "host")
        self.update_accounts()

    def update_accounts(self):
        fresh_host = self.modes[self.mode.currentIndex()] == "host" and not (self.source and self.copy.isChecked())
        for widget in (self.name_label, self.name, self.password_label, self.password): widget.setVisible(fresh_host)

    def pick(self):
        if self.modes[self.mode.currentIndex()] == "shared":
            path, _ = QFileDialog.getOpenFileName(self, "Chọn cấu hình kho chung", self.path.text(), "Office connection (office-connection.json);;JSON (*.json)")
        else:
            path = QFileDialog.getExistingDirectory(self, "Chọn nơi lưu dữ liệu", self.path.text())
        if path: self.path.setText(path)

    def submit(self):
        if self.job and self.job.isRunning(): return
        mode = self.modes[self.mode.currentIndex()]
        path = self.path.text().strip()
        if not path:
            self.status.setText("Chọn thư mục hoặc tệp kết nối trước khi tiếp tục."); return
        source = self.source if self.copy.isVisible() and self.copy.isChecked() else None
        settings = {"mode": mode}
        if mode == "folder": settings["path"] = str(Path(path).resolve())
        if mode == "shared": settings["connection"] = str(Path(path).resolve())
        name, password = self.name.text(), self.password.text()
        share = self.share.text().strip() or None
        def work():
            if mode == "host": return initialize_host(self.manager, path, source=source, name=name, password=password, share_path=share)
            if mode == "shared": self.manager.save(settings); return settings
            legacy = self.manager.app_folder.parent if self.manager.app_folder.name.casefold() == "dist" else self.manager.app_folder
            return initialize_local(self.manager, settings, source=source, legacy_root=legacy)
        for widget in (self.mode, self.path, self.browse, self.copy, self.name, self.password, self.share, self.finish, self.cancel): widget.setEnabled(False)
        self.progress.show(); self.status.setText("Đang chuẩn bị kho dữ liệu. Kho cũ được giữ nguyên; không tắt app trong bước này.")
        self.job = StorageJob(work, self)
        self.job.result.connect(self.completed)
        self.job.failed.connect(self.failed)
        self.job.finished.connect(self.finished_job)
        self.job.start()

    def completed(self, settings):
        self.selection = settings

    def finished_job(self):
        self.password.clear()
        if self.selection is not None: self.accept()

    def failed(self, message):
        self.status.setText(message); self.progress.hide()
        for widget in (self.mode, self.path, self.browse, self.copy, self.name, self.password, self.share, self.finish, self.cancel): widget.setEnabled(True)
        automatic = self.modes[self.mode.currentIndex()] in {"existing", "portable"}
        self.path.setEnabled(not automatic); self.browse.setEnabled(not automatic)

    def reject(self):
        if self.job and self.job.isRunning(): return
        super().reject()

    def closeEvent(self, event):
        if self.job and self.job.isRunning(): event.ignore()
        else: super().closeEvent(event)


def run_storage_task(function, parent=None):
    """Wait for startup I/O while keeping the UI responsive."""
    dialog = QDialog(parent); dialog.setWindowTitle("Kết nối kho dữ liệu")
    layout = QVBoxLayout(dialog); label = QLabel("Đang khởi chạy dịch vụ dữ liệu…"); label.setWordWrap(True)
    layout.addWidget(label); progress = QProgressBar(); progress.setRange(0, 0); layout.addWidget(progress)
    errors = []
    job = StorageJob(function, dialog)
    job.failed.connect(errors.append)
    job.finished.connect(dialog.accept)
    job.start(); dialog.exec(); job.wait()
    if errors: raise ValueError(errors[0])
