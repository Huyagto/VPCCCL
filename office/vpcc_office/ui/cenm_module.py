from PySide6.QtCore import Qt
from PySide6.QtWidgets import QWidget, QVBoxLayout, QHBoxLayout, QLabel, QPushButton, QScrollArea


class CenmModulePanel(QWidget):
    def __init__(self, mode, open_module, close_module, allowed):
        super().__init__()
        self.mode = mode
        layout = QVBoxLayout(self)
        bar = QHBoxLayout()
        self.status = QLabel("Sẵn sàng mở phiên CENM.")
        bar.addWidget(self.status, 1)
        self.open_button = QPushButton("Mở phiên ký số" if mode == "audit" else "Mở phiên scan")
        self.open_button.setEnabled(allowed)
        self.open_button.clicked.connect(open_module)
        bar.addWidget(self.open_button)
        self.close_button = QPushButton("Đóng phiên CENM")
        self.close_button.setEnabled(False)
        self.close_button.clicked.connect(close_module)
        bar.addWidget(self.close_button)
        layout.addLayout(bar)
        description = QLabel("Chọn một ngày để ký, hoặc tích Ký theo khoảng ngày để chọn ngày bắt đầu và kết thúc."
                             if mode == "audit" else "Chọn thùng và thư mục PDF để upload; xem tiến độ và lịch sử ngay trong Office.")
        description.setWordWrap(True)
        layout.addWidget(description)
        scroll = QScrollArea()
        scroll.setWidgetResizable(True)
        self.surface = QWidget()
        self.surface.setAttribute(Qt.WidgetAttribute.WA_NativeWindow)
        self.surface.setFocusPolicy(Qt.FocusPolicy.StrongFocus)
        self.surface.setMinimumSize(1000 if mode == "audit" else 1180, 780 if mode == "audit" else 800)
        scroll.setWidget(self.surface)
        layout.addWidget(scroll, 1)
        self.placeholder = QLabel("Mở phiên để hiển thị các chức năng tại đây.", self.surface)
        self.placeholder.move(24, 24)
