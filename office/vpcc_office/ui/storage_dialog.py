"""Analyze and clear only diagnostic files on a worker thread."""
from PySide6.QtCore import QThread, Signal
from PySide6.QtWidgets import QDialog, QHBoxLayout, QLabel, QPushButton, QTextEdit, QVBoxLayout

from ..services.maintenance import apply_plan, collect_plan


class StorageJob(QThread):
    result = Signal(object)
    failed = Signal(str)

    def __init__(self, project, plan=None, parent=None):
        super().__init__(parent)
        self.project, self.plan = project, plan

    def run(self):
        try:
            self.result.emit(apply_plan(self.plan) if self.plan is not None else collect_plan(self.project, include_tests=True))
        except Exception as exc:
            self.failed.emit(str(exc))


class StorageDialog(QDialog):
    def __init__(self, project, parent=None):
        super().__init__(parent)
        self.project, self.plan, self.job = project, None, None
        self.setWindowTitle("Dung lượng và log chẩn đoán")
        self.resize(740, 560)
        layout = QVBoxLayout(self)
        title = QLabel("Quản lý dung lượng")
        title.setObjectName("heading")
        layout.addWidget(title)
        note = QLabel("Log: giữ tối đa 30 ngày / mục tiêu 200 MB. Kết quả kiểm thử: 14 ngày / mục tiêu 512 MB. Luôn giữ tệp có hoạt động trong 48 giờ gần nhất; tệp đang khóa hoặc đã thay đổi được bỏ qua. Kết quả kiểm thử chỉ dọn khi bạn bấm nút bên dưới.")
        note.setWordWrap(True)
        layout.addWidget(note)
        protected = QLabel("Không dọn PDF của người dùng, tài khoản, báo cáo, lịch sử, hàng đợi, tiến độ, nhật ký chống ký trùng hoặc bộ trình duyệt/driver.")
        protected.setWordWrap(True)
        layout.addWidget(protected)
        self.summary = QLabel("Đang phân tích…")
        self.summary.setWordWrap(True)
        layout.addWidget(self.summary)
        self.details = QTextEdit()
        self.details.setReadOnly(True)
        layout.addWidget(self.details, 1)
        bar = QHBoxLayout()
        self.scan = QPushButton("Phân tích lại")
        self.clean = QPushButton("Dọn các tệp chẩn đoán đã liệt kê")
        self.clean.setObjectName("primary")
        self.clean.setEnabled(False)
        self.scan.clicked.connect(lambda: self.start())
        self.clean.clicked.connect(lambda: self.start(self.plan))
        bar.addWidget(self.scan)
        bar.addWidget(self.clean)
        layout.addLayout(bar)
        self.start()

    def start(self, plan=None):
        if self.job is not None and self.job.isRunning():
            return
        self.scan.setEnabled(False)
        self.clean.setEnabled(False)
        self.summary.setText("Đang dọn dữ liệu chẩn đoán…" if plan else "Đang phân tích…")
        self.job = StorageJob(self.project, plan, self)
        self.job.result.connect(self.complete)
        self.job.failed.connect(lambda message: self.summary.setText(message))
        self.job.finished.connect(lambda: self.scan.setEnabled(True))
        self.job.start()

    def complete(self, result):
        if "candidates" not in result:
            self.plan = None
            self.summary.setText(f"Đã dọn {result['removed']:,} tệp, giải phóng {result['saved']/1024**2:,.1f} MB. Bỏ qua {result['skipped']:,} tệp đang dùng/đã thay đổi. Bấm Phân tích lại để xem dung lượng mới.")
            self.details.clear()
            return
        self.plan = result
        items = result["candidates"]
        self.summary.setText(f"Log chẩn đoán: {result['log_bytes']/1024**2:,.1f} MB • Kết quả kiểm thử: {result['test_bytes']/1024**2:,.1f} MB\nCó thể dọn {len(items):,} tệp / {result['cleanup_bytes']/1024**2:,.1f} MB.")
        lines = [f"{p.path.relative_to(self.project)}  ({p.size/1024:,.0f} KB)" for p in items[:200]]
        if len(items) > 200:
            lines.append(f"… và {len(items)-200:,} tệp chẩn đoán khác trong cùng các thư mục được phép.")
        self.details.setPlainText("\n".join(lines) if lines else "Không có tệp chẩn đoán cũ cần dọn.")
        self.clean.setEnabled(bool(items))

    def reject(self):
        if self.job is None or not self.job.isRunning():
            super().reject()

    def closeEvent(self, event):
        if self.job is not None and self.job.isRunning():
            event.ignore()
        else:
            super().closeEvent(event)
