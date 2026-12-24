"""Date-first CENM lookup with account-scoped cache and serial background reads."""
import threading
from PySide6.QtCore import QDate, QThread, QTimer, Qt, Signal, Slot
from PySide6.QtWidgets import (QWidget, QVBoxLayout, QHBoxLayout, QLabel, QDateEdit,
    QLineEdit, QPushButton, QTableWidget, QTableWidgetItem, QHeaderView, QListWidget,
    QListWidgetItem, QAbstractItemView)
from ..integrations.cenm import matches_dossier


class LookupJob(QThread):
    result = Signal(object)
    failed = Signal(str)
    progress = Signal(str)

    def __init__(self, session, operation, parent):
        super().__init__(parent)
        self.session, self.operation = session, operation
        self.canceled = threading.Event()

    def run(self):
        old = self.session.canceled
        self.session.canceled = self.canceled
        try:
            result = self.operation(self.session, self)
            if not self.canceled.is_set():
                self.result.emit(result)
        except Exception as exc:
            self.failed.emit(str(exc))
        finally:
            self.session.canceled = old


class DossierPanel(QWidget):
    pdfReady = Signal(object)
    loginRequested = Signal()
    idle = Signal()

    def __init__(self, office, parent=None):
        super().__init__(parent)
        self.office = office
        self.job = None
        self.pending_day = None
        self.rows = []
        self.current_dossier = None
        layout = QVBoxLayout(self)
        heading = QLabel("Tra cứu hồ sơ CENM")
        heading.setObjectName("documentTitle")
        layout.addWidget(heading)
        hint = QLabel("Chọn ngày để xem hồ sơ. Nhập SCC hoặc tên để lọc nhanh.")
        hint.setWordWrap(True)
        layout.addWidget(hint)
        date_bar = QHBoxLayout()
        self.day = QDateEdit(QDate.currentDate())
        self.day.setDisplayFormat("dd/MM/yyyy")
        self.day.setCalendarPopup(True)
        self.day.setKeyboardTracking(False)
        self.refresh_button = QPushButton("Lấy hồ sơ")
        date_bar.addWidget(self.day, 1)
        date_bar.addWidget(self.refresh_button)
        layout.addLayout(date_bar)
        self.query = QLineEdit()
        self.query.setPlaceholderText("SCC, tên khách hàng hoặc số hồ sơ…")
        self.query.textChanged.connect(self.filter_rows)
        layout.addWidget(self.query)
        self.status = QLabel()
        self.status.setWordWrap(True)
        layout.addWidget(self.status)
        self.connect_button = QPushButton("Đăng nhập CENM…")
        self.connect_button.clicked.connect(self.loginRequested)
        layout.addWidget(self.connect_button)
        self.table = QTableWidget(0, 2)
        self.table.setHorizontalHeaderLabels(["SCC", "Tên / hồ sơ"])
        self.table.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.table.setSelectionMode(QAbstractItemView.SelectionMode.SingleSelection)
        self.table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        self.table.verticalHeader().hide()
        self.table.horizontalHeader().setSectionResizeMode(0, QHeaderView.ResizeMode.ResizeToContents)
        self.table.horizontalHeader().setSectionResizeMode(1, QHeaderView.ResizeMode.Stretch)
        self.table.itemSelectionChanged.connect(self.select_dossier)
        layout.addWidget(self.table, 2)
        layout.addWidget(QLabel("PDF đính kèm"))
        self.files = QListWidget()
        self.files.currentItemChanged.connect(lambda: self.open_button.setEnabled(self.files.currentItem() is not None and not self.busy))
        self.files.itemDoubleClicked.connect(lambda: self.open_pdf())
        layout.addWidget(self.files, 1)
        self.open_button = QPushButton("Mở PDF trên trang chính")
        self.open_button.setObjectName("primary")
        self.open_button.setEnabled(False)
        self.open_button.clicked.connect(self.open_pdf)
        layout.addWidget(self.open_button)
        self.timer = QTimer(self)
        self.timer.setSingleShot(True)
        self.timer.setInterval(400)
        self.timer.timeout.connect(self.lookup)
        self.day.dateChanged.connect(lambda: self.changed_day())
        self.refresh_button.clicked.connect(self.lookup)
        self.connect_button.setVisible(not self.online)
        self.show_cache()
        if self.online:
            self.timer.start()

    @property
    def online(self):
        return bool(self.office.cenm_session and self.office.cenm_session.authenticated)

    @property
    def busy(self):
        # Keep the slot owned until its queued result/finished signals are consumed.
        # A native thread can finish before the UI processes those signals.
        return self.job is not None

    def selected_date(self):
        return self.day.date().toString("yyyy-MM-dd")

    def changed_day(self):
        self.show_cache()
        self.table.setEnabled(not self.online)
        self.timer.start()

    def show_cache(self):
        self.rows, stamp = self.office.cached_cenm_day(self.selected_date())
        self.filter_rows()
        self.status.setText(f"Dữ liệu đã lưu lúc {stamp} UTC • {len(self.rows)} hồ sơ." if stamp else
                            "Chưa có hồ sơ được lưu cho ngày này. Đăng nhập CENM để lấy dữ liệu." if not self.online else "Đang chờ lấy hồ sơ của ngày đã chọn…")

    def filter_rows(self):
        self.table.blockSignals(True)
        filtered = [r for r in self.rows if matches_dossier(r, self.query.text())]
        self.table.setRowCount(len(filtered))
        for index, row in enumerate(filtered):
            cell = QTableWidgetItem(row["scc"] or "—")
            cell.setData(Qt.ItemDataRole.UserRole, row)
            self.table.setItem(index, 0, cell)
            title = QTableWidgetItem(row["name"] or row["number"])
            title.setToolTip(row.get("search_text", row["number"]))
            self.table.setItem(index, 1, title)
        self.table.blockSignals(False)
        self.files.clear()
        self.current_dossier = None
        self.open_button.setEnabled(False)

    def run_job(self, operation, success):
        if self.busy:
            return False
        if not self.online:
            self.show_cache()
            return False
        self.table.setEnabled(False)
        self.open_button.setEnabled(False)
        self.refresh_button.setEnabled(False)
        self.job = LookupJob(self.office.cenm_session, operation, self)
        self._success_callback = success
        self.job.result.connect(self.receive_result, Qt.ConnectionType.QueuedConnection)
        self.job.failed.connect(self.failed, Qt.ConnectionType.QueuedConnection)
        self.job.progress.connect(self.status.setText, Qt.ConnectionType.QueuedConnection)
        self.job.finished.connect(self.finished, Qt.ConnectionType.QueuedConnection)
        self.job.start()
        return True

    def deliver(self, callback, value):
        try:
            callback(value)
        except Exception as exc:
            self.failed(str(exc))

    @Slot(object)
    def receive_result(self, value):
        self.deliver(self._success_callback, value)

    def lookup(self):
        day = self.selected_date()
        if self.busy:
            self.pending_day = day
            self.status.setText("Đã ghi nhận ngày mới; đang chờ lượt đọc hiện tại kết thúc…")
            return
        if not self.online:
            self.show_cache()
            return
        self.status.setText("Đang lấy danh sách hồ sơ từ CENM…")
        def operation(session, job):
            return session.lookup_date(day, lambda page, total: job.progress.emit(f"Đang đọc trang {page}/{total}…") or not job.canceled.is_set())
        def success(rows):
            self.office.cache_cenm_day(day, rows)
            if day == self.selected_date():
                self.rows = rows
                self.filter_rows()
                self.status.setText(f"{len(rows)} hồ sơ ngày {self.day.text()} • Dữ liệu CENM mới nhất.")
        self.run_job(operation, success)

    def select_dossier(self):
        if self.busy or not self.table.selectedItems():
            return
        row = self.table.item(self.table.currentRow(), 0).data(Qt.ItemDataRole.UserRole)
        self.current_dossier = row["id"]
        self.files.clear()
        self.open_button.setEnabled(False)
        if not self.online:
            self.show_files(self.office.cached_cenm_attachments(row["id"]))
            return
        self.status.setText("Đang lấy PDF của hồ sơ đã chọn…")
        def success(files):
            self.show_files(files)
            self.status.setText(f"{len(files)} tệp đính kèm • SCC {row['scc']}.")
        self.run_job(lambda session, job: session.attachments(row["id"]), success)

    def show_files(self, files):
        self.files.clear()
        for file in files:
            item = QListWidgetItem(file["name"])
            item.setData(Qt.ItemDataRole.UserRole, file)
            self.files.addItem(item)

    def open_pdf(self):
        if self.busy or not self.files.currentItem() or not self.current_dossier:
            return
        attachment = self.files.currentItem().data(Qt.ItemDataRole.UserRole)
        dossier = self.current_dossier
        if attachment.get("cached_path"):
            self.pdfReady.emit(attachment["cached_path"])
            return
        self.status.setText("Đang tải PDF để xem…")
        def success(content):
            try:
                path = self.office.receive_cenm_pdf(dossier, attachment, content)
                self.status.setText("Đã mở PDF gốc. Chỉnh sửa chỉ được lưu khi bạn bấm Lưu bản mới.")
                self.pdfReady.emit(path)
            except Exception as exc:
                self.failed(str(exc))
        self.run_job(lambda session, job: session.download(dossier, attachment), success)

    @Slot(str)
    def failed(self, message):
        self.status.setText(message)
        self.connect_button.setVisible(not self.online)

    @Slot()
    def finished(self):
        old = self.job
        self.job = None
        if old:
            old.deleteLater()
        self.table.setEnabled(True)
        self.refresh_button.setEnabled(True)
        self.open_button.setEnabled(self.files.currentItem() is not None)
        self.idle.emit()
        if self.pending_day:
            self.pending_day = None
            QTimer.singleShot(0, self.lookup)

    def stop(self):
        self.timer.stop()
        self.pending_day = None
        if self.busy:
            self.job.canceled.set()
            self.status.setText("Đang hủy lượt đọc CENM…")
            return False
        return True
