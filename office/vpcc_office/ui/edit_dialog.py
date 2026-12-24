from pathlib import Path
from PySide6.QtWidgets import QDialog, QVBoxLayout, QLabel, QFormLayout, QLineEdit, QPushButton, QTextEdit, QDoubleSpinBox, QSpinBox, QDialogButtonBox, QFileDialog, QMessageBox
from ..services.office import Office

class EditDialog(QDialog):
    LABELS = {"delete": "Xóa trang", "extract": "Trích trang", "rotate": "Xoay trang 90°",
              "merge": "Ghép PDF", "note": "Thêm ghi chú", "text": "Chèn chữ",
              "image": "Chèn ảnh", "reorder": "Đổi thứ tự trang"}

    def __init__(self, operation, count, current_page, parent=None):
        super().__init__(parent)
        self.operation = operation
        self.count = count
        self.second = None
        self.setWindowTitle(self.LABELS[operation])
        self.setMinimumWidth(530)
        layout = QVBoxLayout(self)
        heading = QLabel(self.LABELS[operation])
        heading.setObjectName("heading")
        layout.addWidget(heading)
        hint = QLabel(f"Tài liệu có {count} trang. Xem thay đổi trên bản nháp trước khi lưu.")
        hint.setWordWrap(True)
        layout.addWidget(hint)
        form = QFormLayout()
        layout.addLayout(form)
        self.pages = QLineEdit(str(current_page))
        self.pages.setPlaceholderText("Ví dụ: 1,3-5")
        if operation != "merge":
            if operation == "reorder":
                self.pages.setText(",".join(map(str, range(1, count+1))))
            form.addRow("Thứ tự mới" if operation == "reorder" else "Trang áp dụng", self.pages)
            self.page_hint = QLabel("Mỗi trang xuất hiện đúng một lần, ví dụ 3,1,2." if operation == "reorder"
                                    else "Có thể nhập 1,3-5 hoặc chọn toàn bộ tài liệu.")
            self.page_hint.setWordWrap(True)
            form.addRow(self.page_hint)
            if operation != "reorder":
                all_pages = QPushButton("Chọn tất cả trang")
                all_pages.clicked.connect(lambda: self.pages.setText(f"1-{count}"))
                form.addRow("", all_pages)
        self.text = QTextEdit()
        self.text.setFixedHeight(120)
        if operation in {"text", "note"}:
            self.text.setPlaceholderText("Nhập nội dung tiếng Việt…")
            form.addRow("Nội dung", self.text)
        self.file_label = QLabel("Chưa chọn tệp")
        self.file_label.setWordWrap(True)
        if operation in {"image", "merge"}:
            choose = QPushButton("Chọn ảnh…" if operation == "image" else "Chọn PDF để ghép…")
            choose.clicked.connect(self.choose_file)
            form.addRow(choose, self.file_label)
        self.x, self.y = QDoubleSpinBox(), QDoubleSpinBox()
        for widget in (self.x, self.y):
            widget.setRange(0, 2000)
            widget.setValue(20)
            widget.setSuffix(" mm")
        self.font_size = QSpinBox()
        self.font_size.setRange(6, 96)
        self.font_size.setValue(12)
        self.font_size.setSuffix(" pt")
        self.image_width = QDoubleSpinBox()
        self.image_width.setRange(1, 2000)
        self.image_width.setValue(40)
        self.image_width.setSuffix(" mm")
        if operation in {"text", "image"}:
            form.addRow("Cách mép trái", self.x)
            form.addRow("Cách mép trên", self.y)
            if operation == "text":
                form.addRow("Cỡ chữ", self.font_size)
            else:
                form.addRow("Chiều rộng ảnh", self.image_width)
            form.addRow(QLabel("Vị trí tính theo góc trên bên trái của trang."))
        self.warning = QLabel("Bản chỉnh sửa không giữ giá trị chữ ký số của bản gốc. Bản gốc được giữ lại.")
        self.warning.setWordWrap(True)
        self.warning.setObjectName("muted")
        layout.addWidget(self.warning)
        buttons = QDialogButtonBox()
        self.save_button = buttons.addButton("Áp dụng vào bản nháp", QDialogButtonBox.ButtonRole.AcceptRole)
        self.save_button.setObjectName("primary")
        buttons.addButton("Hủy", QDialogButtonBox.ButtonRole.RejectRole)
        buttons.accepted.connect(self.validate)
        buttons.rejected.connect(self.reject)
        layout.addWidget(buttons)

    def choose_file(self):
        filters = "Ảnh (*.png *.jpg *.jpeg)" if self.operation == "image" else "PDF (*.pdf)"
        path, _ = QFileDialog.getOpenFileName(self, "Chọn tệp", "", filters)
        if path:
            self.second = path
            self.file_label.setText(Path(path).name)

    def validate(self):
        try:
            self.page_values = [] if self.operation == "merge" else Office.parse_page_order(self.pages.text(), self.count)
            if self.operation == "reorder" and (len(self.page_values) != self.count or set(self.page_values) != set(range(1, self.count+1))):
                raise ValueError("Hãy nhập mỗi trang đúng một lần.")
            if self.operation == "delete" and len(set(self.page_values)) == self.count:
                raise ValueError("Không thể xóa hết trang trong tài liệu.")
            if self.operation in {"text", "note"} and not self.text.toPlainText().strip():
                raise ValueError("Nhập nội dung trước khi lưu.")
            if self.operation in {"merge", "image"} and not self.second:
                raise ValueError("Hãy chọn tệp trước khi lưu.")
            self.accept()
        except Exception as exc:
            QMessageBox.warning(self, "Kiểm tra thông tin", str(exc))

    def options(self):
        if self.operation not in {"text", "image"}:
            return {}
        values = {"x": self.x.value(), "y": self.y.value(), "font_size": self.font_size.value()}
        if self.operation == "image":
            values.update(image=self.second, image_width=self.image_width.value())
        return values
