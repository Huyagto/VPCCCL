"""Interactive region selection in page-image coordinates, independent of zoom."""
from __future__ import annotations

from copy import deepcopy
import hashlib
import math
from pathlib import Path

from PySide6.QtCore import QBuffer, QIODevice, QPointF, QRectF, QSize, Qt, Signal
from PySide6.QtGui import QBrush, QColor, QPainter, QPen, QPixmap
from PySide6.QtPdf import QPdfDocument
from PySide6.QtWidgets import (QCheckBox, QComboBox, QDialog, QDialogButtonBox,
    QGraphicsScene, QGraphicsView, QHBoxLayout, QInputDialog, QLabel, QListWidget,
    QMessageBox, QPushButton, QSpinBox, QSplitter, QVBoxLayout, QWidget)

from ..services.office import Office
from ..pdf.redaction import erase_pixels, validate_regions
from ..pdf.rendering import prepare_display_pdf, render_options


class RegionCanvas(QGraphicsView):
    regionAdded = Signal(tuple)

    def __init__(self, parent=None):
        super().__init__(parent)
        self.setScene(QGraphicsScene(self))
        self.setRenderHint(QPainter.RenderHint.SmoothPixmapTransform)
        self.setBackgroundBrush(QColor("#cdd5df"))
        self.setMinimumSize(360, 300)
        self.setCursor(Qt.CursorShape.CrossCursor)
        self.image = None
        self.start = None
        self.rubber = None
        self.preview = False
        self.fit_mode = True

    def set_page(self, image, rectangles, preview=False):
        self.start, self.rubber = None, None
        self.scene().clear()
        self.image, self.preview = image, preview
        displayed = erase_pixels(image, rectangles) if preview else image
        self.scene().addPixmap(QPixmap.fromImage(displayed))
        self.scene().setSceneRect(QRectF(0, 0, image.width(), image.height()))
        if not preview:
            pen = QPen(QColor("#d34236"), 2)
            pen.setCosmetic(True)
            for x, y, w, h in rectangles:
                rect = QRectF(x*image.width(), y*image.height(), w*image.width(), h*image.height())
                self.scene().addRect(rect, pen, QBrush(QColor(224, 70, 50, 45)))
        self.setCursor(Qt.CursorShape.ArrowCursor if preview else Qt.CursorShape.CrossCursor)
        if self.fit_mode:
            self.fit_page()

    def fit_page(self):
        self.fit_mode = True
        if self.image is not None:
            self.fitInView(self.sceneRect(), Qt.AspectRatioMode.KeepAspectRatio)

    def zoom(self, factor):
        self.fit_mode = False
        current = self.transform().m11()
        if 0.08 <= current*factor <= 8:
            self.scale(factor, factor)

    def resizeEvent(self, event):
        super().resizeEvent(event)
        if self.fit_mode:
            self.fit_page()

    def clipped_point(self, position):
        point = self.mapToScene(position)
        return QPointF(max(0, min(point.x(), self.image.width())),
                       max(0, min(point.y(), self.image.height())))

    def mousePressEvent(self, event):
        if event.button() == Qt.MouseButton.LeftButton and self.image is not None and not self.preview:
            position = event.position().toPoint()
            if not self.sceneRect().contains(self.mapToScene(position)):
                return
            self.start = self.clipped_point(position)
            pen = QPen(QColor("#d34236"), 2, Qt.PenStyle.DashLine)
            pen.setCosmetic(True)
            self.rubber = self.scene().addRect(QRectF(self.start, self.start), pen, QBrush(QColor(224,70,50,45)))
            event.accept()
            return
        super().mousePressEvent(event)

    def mouseMoveEvent(self, event):
        if self.start is not None:
            rect = QRectF(self.start, self.clipped_point(event.position().toPoint())).normalized()
            self.rubber.setRect(rect)
            event.accept()
            return
        super().mouseMoveEvent(event)

    def mouseReleaseEvent(self, event):
        if event.button() == Qt.MouseButton.LeftButton and self.start is not None:
            rect = QRectF(self.start, self.clipped_point(event.position().toPoint())).normalized()
            self.scene().removeItem(self.rubber)
            self.start, self.rubber = None, None
            if rect.width() >= 2 and rect.height() >= 2:
                self.regionAdded.emit((rect.x()/self.image.width(), rect.y()/self.image.height(),
                                       rect.width()/self.image.width(), rect.height()/self.image.height()))
            event.accept()
            return
        super().mouseReleaseEvent(event)


class RedactionDialog(QDialog):
    def __init__(self, path, page=1, parent=None, source_bytes=None):
        super().__init__(parent)
        self.setWindowTitle("Xóa vùng QR / hình chữ ký")
        self.resize(1160, 830)
        self.setMinimumSize(900, 650)
        self.regions = {}
        self.history = []
        self.document = QPdfDocument(self)
        self.buffer = QBuffer(self)
        source = source_bytes if source_bytes is not None else Path(path).read_bytes()
        self.source_hash = hashlib.sha256(source).hexdigest()
        self.buffer.setData(prepare_display_pdf(source))
        self.buffer.open(QIODevice.OpenModeFlag.ReadOnly)
        self.document.load(self.buffer)
        if self.document.error() != QPdfDocument.Error.None_ or not self.document.pageCount():
            raise ValueError("Không mở được tài liệu để khoanh vùng.")
        self.current_image = None
        self.loaded_page = None
        layout = QVBoxLayout(self)
        title = QLabel("Xóa QR / hình chữ ký trên bản scan")
        title.setObjectName("heading")
        layout.addWidget(title)
        instructions = QLabel("1. Khoanh vùng   →   2. Xem kết quả   →   3. Áp dụng bản nháp. Chỉ tạo tệp khi bấm Lưu ở trang chính.")
        instructions.setWordWrap(True)
        layout.addWidget(instructions)
        toolbar = QHBoxLayout()
        self.page = QSpinBox()
        self.page.setRange(1, self.document.pageCount())
        self.page.setValue(max(1, min(page, self.document.pageCount())))
        toolbar.addWidget(QLabel("Trang"))
        toolbar.addWidget(self.page)
        toolbar.addWidget(QLabel(f"/ {self.document.pageCount()}"))
        self.page.valueChanged.connect(self.show_page)
        self.add_button(toolbar, "‹", lambda: self.page.setValue(self.page.value()-1))
        self.add_button(toolbar, "›", lambda: self.page.setValue(self.page.value()+1))
        self.add_button(toolbar, "Vừa trang", lambda: self.canvas.fit_page())
        self.add_button(toolbar, "−", lambda: self.canvas.zoom(0.8))
        self.add_button(toolbar, "+", lambda: self.canvas.zoom(1.25))
        toolbar.addStretch()
        self.preview_toggle = QCheckBox("Xem kết quả sau xóa")
        self.preview_toggle.toggled.connect(self.show_page)
        toolbar.addWidget(self.preview_toggle)
        layout.addLayout(toolbar)
        split = QSplitter()
        self.canvas = RegionCanvas()
        self.canvas.regionAdded.connect(self.add_region)
        split.addWidget(self.canvas)
        side = QWidget()
        side.setMinimumWidth(240)
        side.setMaximumWidth(330)
        controls = QVBoxLayout(side)
        controls.addWidget(QLabel("VÙNG ĐÃ CHỌN TRÊN TRANG"))
        self.region_list = QListWidget()
        controls.addWidget(self.region_list, 1)
        self.undo_button = self.add_button(controls, "Hoàn tác", self.undo)
        self.remove_button = self.add_button(controls, "Bỏ vùng đã chọn", self.remove_region)
        self.clear_button = self.add_button(controls, "Bỏ tất cả vùng trang này", self.clear_page)
        self.apply_button = self.add_button(controls, "Áp dụng vị trí cho trang khác…", self.apply_pages)
        self.summary = QLabel()
        self.summary.setWordWrap(True)
        controls.addWidget(self.summary)
        controls.addWidget(QLabel("Chất lượng bản mới"))
        self.quality = QComboBox()
        for dpi in (300, 200, 150):
            self.quality.addItem(f"{dpi} dpi", dpi)
        controls.addWidget(self.quality)
        split.addWidget(side)
        split.setSizes([820, 280])
        layout.addWidget(split, 1)
        note = QLabel("Vùng khoanh được xóa thành nền trắng. Bản mới là PDF ảnh, không còn lớp chữ/OCR hoặc chữ ký số điện tử; bản gốc vẫn giữ nguyên. Mọi nội dung nằm trong vùng khoanh đều bị xóa.")
        note.setWordWrap(True)
        note.setObjectName("muted")
        layout.addWidget(note)
        buttons = QDialogButtonBox()
        self.save_button = buttons.addButton("Áp dụng vào bản nháp", QDialogButtonBox.ButtonRole.AcceptRole)
        self.save_button.setObjectName("primary")
        buttons.addButton("Hủy", QDialogButtonBox.ButtonRole.RejectRole)
        buttons.accepted.connect(self.save_selection)
        buttons.rejected.connect(self.reject)
        layout.addWidget(buttons)
        self.show_page()

    def add_button(self, layout, label, callback):
        button = QPushButton(label)
        button.clicked.connect(lambda checked=False: self.safe(callback))
        layout.addWidget(button)
        return button

    def safe(self, callback):
        try:
            callback()
        except Exception as exc:
            QMessageBox.warning(self, "Không hoàn tất", str(exc))

    def show_page(self, *args):
        index = self.page.value()-1
        if index != self.loaded_page:
            size = self.document.pagePointSize(index)
            scale = min(2, math.sqrt(30_000_000/(size.width()*size.height())))
            self.current_image = self.document.render(index, QSize(max(1, round(size.width()*scale)), max(1, round(size.height()*scale))), render_options())
            if self.current_image.isNull():
                raise ValueError(f"Không đọc được trang {index+1}.")
            self.loaded_page = index
        values = self.regions.get(index+1, [])
        self.canvas.set_page(self.current_image, values, self.preview_toggle.isChecked())
        self.region_list.clear()
        for n, (x, y, w, h) in enumerate(values, 1):
            self.region_list.addItem(f"Vùng {n}  •  {w*100:.1f}% × {h*100:.1f}% trang")
        total = sum(map(len, self.regions.values()))
        self.summary.setText(f"{total} vùng xóa trên {sum(bool(v) for v in self.regions.values())} trang")
        self.save_button.setEnabled(total > 0)
        self.undo_button.setEnabled(bool(self.history))
        for button in (self.remove_button, self.clear_button, self.apply_button):
            button.setEnabled(bool(values))

    def remember(self):
        self.history.append(deepcopy(self.regions))

    def add_region(self, rectangle):
        self.remember()
        self.regions.setdefault(self.page.value(), []).append(rectangle)
        self.show_page()

    def undo(self):
        if self.history:
            self.regions = self.history.pop()
            self.show_page()

    def remove_region(self):
        row = self.region_list.currentRow()
        if row >= 0:
            self.remember()
            self.regions[self.page.value()].pop(row)
            self.show_page()

    def clear_page(self):
        if self.regions.get(self.page.value()):
            self.remember()
            self.regions.pop(self.page.value())
            self.show_page()

    def apply_pages(self):
        value, ok = QInputDialog.getText(self, "Áp dụng vùng xóa", "Nhập trang đích, ví dụ 2-5. Vị trí theo tỷ lệ trang; vùng đã chọn ở trang đích vẫn được giữ.")
        if not ok:
            return
        pages = Office.parse_pages(value, self.document.pageCount())
        current = self.regions.get(self.page.value(), [])
        if not current:
            return
        self.remember()
        for page in pages:
            if page != self.page.value():
                target = self.regions.setdefault(page, [])
                target.extend(r for r in current if r not in target)
        self.show_page()

    def save_selection(self):
        try:
            self.regions = validate_regions(self.regions, self.document.pageCount())
            self.accept()
        except ValueError as exc:
            QMessageBox.warning(self, "Chọn vùng cần xóa", str(exc))

    def done(self, result):
        self.document.close()
        self.buffer.close()
        self.buffer.setData(b"")
        super().done(result)
