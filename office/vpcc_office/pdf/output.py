"""PDF overlays and printer rendering shared by the UI and integration tests."""
from __future__ import annotations

from io import BytesIO
import os
from pathlib import Path

from PySide6.QtCore import QBuffer, QIODevice, QMarginsF, QRectF, QSize, QSizeF, Qt
from PySide6.QtGui import QColor, QFont, QFontDatabase, QFontMetricsF, QImage, QPageLayout, QPageSize, QPainter, QPdfWriter
from PySide6.QtPrintSupport import QPrinter
from .rendering import render_options


def make_overlay(width, height, *, text="", image=None, x=20, y=20,
                 font_size=12, image_width=40):
    """Position in millimetres from the top left, on an unrotated page."""
    mm = 72 / 25.4
    x, y = float(x) * mm, float(y) * mm
    if not 0 <= x < width or not 0 <= y < height:
        raise ValueError("Vị trí nằm ngoài trang PDF.")
    if not 6 <= font_size <= 96:
        raise ValueError("Cỡ chữ phải từ 6 đến 96 pt.")
    picture = None
    if image:
        picture = QImage(str(image))
        if picture.isNull():
            raise ValueError("Không mở được ảnh. Chọn PNG hoặc JPG hợp lệ.")
        w = float(image_width) * mm
        h = w * picture.height() / picture.width()
        if w <= 0 or x+w > width or y+h > height:
            raise ValueError("Ảnh vượt ra ngoài trang. Giảm kích thước hoặc đổi vị trí.")
    elif not text.strip():
        raise ValueError("Nhập nội dung cần thêm vào PDF.")
    if picture is None and "Arial" not in QFontDatabase.families():
        font_path = Path(os.environ.get("WINDIR", "C:/Windows")) / "Fonts" / "arial.ttf"
        if QFontDatabase.addApplicationFont(str(font_path)) < 0:
            raise RuntimeError("Không tìm thấy phông Arial để chèn chữ tiếng Việt.")
    buffer = QBuffer()
    buffer.open(QIODevice.OpenModeFlag.ReadWrite)
    writer = QPdfWriter(buffer)
    writer.setResolution(72)
    writer.setPageSize(QPageSize(QSizeF(width, height), QPageSize.Unit.Point))
    writer.setPageMargins(QMarginsF(0, 0, 0, 0), QPageLayout.Unit.Point)
    painter = QPainter(writer)
    if not painter.isActive():
        raise RuntimeError("Không thể tạo lớp chỉnh sửa PDF.")
    try:
        if picture is not None:
            painter.drawImage(QRectF(x, y, w, h), picture)
        else:
            font = QFont("Arial")
            font.setPointSizeF(float(font_size))
            painter.setFont(font)
            painter.setPen(QColor("#172c45"))
            rect = QRectF(x, y, width-x-8, height-y-8)
            flags = Qt.AlignmentFlag.AlignLeft | Qt.AlignmentFlag.AlignTop | Qt.TextFlag.TextWordWrap
            bounds = QFontMetricsF(font, writer).boundingRect(rect, int(flags), text)
            if bounds.height() > rect.height() or bounds.width() > rect.width()+1:
                raise ValueError("Nội dung vượt ra ngoài trang. Giảm cỡ chữ hoặc đổi vị trí.")
            painter.drawText(rect, int(flags), text)
    finally:
        painter.end()
    del writer
    result = BytesIO(bytes(buffer.data()))
    buffer.close()
    return result


def print_page_indices(printer, count):
    start, end = 1, count
    if printer.printRange() == QPrinter.PrintRange.PageRange:
        start, end = max(1, printer.fromPage()), min(count, printer.toPage())
    if start > end or start > count:
        raise ValueError("Khoảng trang in không hợp lệ.")
    pages = list(range(start-1, end))
    if printer.pageOrder() == QPrinter.PageOrder.LastPageFirst:
        pages.reverse()
    if not printer.supportsMultipleCopies():
        copies = printer.copyCount()
        pages = pages * copies if printer.collateCopies() else [p for p in pages for _ in range(copies)]
    return pages


def paint_pdf(document, printer, progress=None):
    """Fit pages to the printable area; render one page at a time, capped at 300 dpi."""
    count = document.pageCount()
    if not count:
        raise ValueError("Chưa có tài liệu để in.")
    pages = print_page_indices(printer, count)
    painter = QPainter()
    if not painter.begin(printer):
        raise RuntimeError("Không thể bắt đầu in. Kiểm tra máy in hoặc đường dẫn lưu.")
    completed = 0
    try:
        for number, index in enumerate(pages):
            if progress and not progress(number, len(pages)):
                printer.abort()
                return False
            if number and not printer.newPage():
                raise RuntimeError("Máy in không nhận trang tiếp theo.")
            rect = printer.pageRect(QPrinter.Unit.DevicePixel)
            size = document.pagePointSize(index)
            scale = min(rect.width()/size.width(), rect.height()/size.height())
            target = QRectF((rect.width()-size.width()*scale)/2,
                            (rect.height()-size.height()*scale)/2,
                            size.width()*scale, size.height()*scale)
            # QPainter coordinates start at the printable area's top left.
            render_scale = min(scale, 300/72)
            image = document.render(index, QSize(max(1, round(size.width()*render_scale)),
                                                 max(1, round(size.height()*render_scale))), render_options())
            if image.isNull():
                raise RuntimeError(f"Không đọc được trang {index+1} để in.")
            painter.drawImage(target, image)
            completed += 1
        if progress:
            progress(completed, len(pages))
    finally:
        painter.end()
    return True


