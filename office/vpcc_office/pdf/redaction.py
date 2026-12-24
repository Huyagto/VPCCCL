"""Rebuild a PDF from sanitized pixels, never reuse its content or attachments."""
from __future__ import annotations

import math
from pathlib import Path

from PySide6.QtCore import QBuffer, QIODevice, QMarginsF, QRect, QRectF, QSize
from PySide6.QtGui import QColor, QImage, QPageLayout, QPageSize, QPainter, QPdfWriter
from PySide6.QtPdf import QPdfDocument
from .rendering import prepare_display_pdf, render_options


class RedactionCanceled(Exception):
    pass


def validate_regions(regions, count):
    checked = {}
    for page, rectangles in regions.items():
        if type(page) is not int or not 1 <= page <= count:
            raise ValueError("Trang cần xóa không hợp lệ.")
        values = []
        for rectangle in rectangles:
            if len(rectangle) != 4:
                raise ValueError("Vùng xóa cần đủ vị trí và kích thước.")
            x, y, w, h = map(float, rectangle)
            if not all(math.isfinite(v) for v in (x, y, w, h)) or x < 0 or y < 0 or w <= 0 or h <= 0 or x+w > 1.000000001 or y+h > 1.000000001:
                raise ValueError("Vùng xóa nằm ngoài trang hoặc không có kích thước.")
            values.append((x, y, min(w, 1-x), min(h, 1-y)))
        if values:
            checked[page] = values
    if not checked:
        raise ValueError("Hãy khoanh ít nhất một vùng QR hoặc hình chữ ký cần xóa.")
    return checked


def erase_pixels(image, rectangles):
    """White pixels replace the original pixels, including the antialiased edge."""
    result = QImage(image.size(), QImage.Format.Format_RGB32)
    result.fill(QColor("white"))
    painter = QPainter(result)
    try:
        painter.drawImage(0, 0, image)
        width, height = image.width(), image.height()
        for x, y, w, h in rectangles:
            left, top = max(0, math.floor(x*width)), max(0, math.floor(y*height))
            right, bottom = min(width, math.ceil((x+w)*width)), min(height, math.ceil((y+h)*height))
            painter.fillRect(QRect(left, top, right-left, bottom-top), QColor("white"))
    finally:
        painter.end()
    return result


def rebuild_redacted_pdf(source, destination, regions, dpi=300, progress=None):
    if dpi not in (150, 200, 300):
        raise ValueError("Chọn chất lượng 150, 200 hoặc 300 dpi.")
    buffer = QBuffer()
    source = source if isinstance(source, bytes) else Path(source).read_bytes()
    buffer.setData(prepare_display_pdf(source))
    buffer.open(QIODevice.OpenModeFlag.ReadOnly)
    document = QPdfDocument()
    writer = None
    output = None
    painter = QPainter()
    try:
        document.load(buffer)
        if document.error() != QPdfDocument.Error.None_ or not document.pageCount():
            raise ValueError("Không đọc được PDF để xóa vùng.")
        regions = validate_regions(regions, document.pageCount())
        if destination is None:
            output = QBuffer()
            output.open(QIODevice.OpenModeFlag.ReadWrite)
            writer = QPdfWriter(output)
        else:
            writer = QPdfWriter(str(destination))
        writer.setResolution(dpi)
        writer.setTitle("Tài liệu đã xóa vùng")
        writer.setCreator("VPCC Office")
        count = document.pageCount()
        for index in range(count):
            if progress and not progress(index, count):
                raise RedactionCanceled("Đã hủy xóa vùng; chưa tạo bản PDF mới.")
            size = document.pagePointSize(index)
            pixels = QSize(max(1, round(size.width()*dpi/72)), max(1, round(size.height()*dpi/72)))
            if pixels.width()*pixels.height() > 60_000_000:
                raise ValueError("Trang quá lớn. Chọn mức dpi thấp hơn để giảm bộ nhớ.")
            image = document.render(index, pixels, render_options())
            if image.isNull():
                raise RuntimeError(f"Không đọc được trang {index+1}.")
            image = erase_pixels(image, regions.get(index+1, ()))
            writer.setPageSize(QPageSize(size, QPageSize.Unit.Point))
            writer.setPageMargins(QMarginsF(0, 0, 0, 0), QPageLayout.Unit.Point)
            if index == 0:
                if not painter.begin(writer):
                    raise RuntimeError("Không thể tạo bản PDF mới.")
            elif not writer.newPage():
                raise RuntimeError("Không thể tạo trang PDF tiếp theo.")
            painter.drawImage(QRectF(0, 0, size.width()*dpi/72, size.height()*dpi/72), image)
        if progress and not progress(count, count):
            raise RedactionCanceled("Đã hủy xóa vùng; chưa tạo bản PDF mới.")
    finally:
        if painter.isActive():
            painter.end()
        # Finalize and close the output before the caller publishes/removes the file.
        del writer
        document.close()
        del document
        buffer.close()
    if output is not None:
        result = bytes(output.data())
        output.close()
        return result
