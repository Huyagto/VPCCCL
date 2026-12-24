"""Display-only PDF copies with signature/widget appearance streams flattened.

The source PDF is never rewritten; this does not validate digital signatures.
Qt's page renderer does not draw form widgets, even with Annotations enabled.
"""
from __future__ import annotations

from io import BytesIO
import math

from pypdf import PdfReader, PdfWriter
from pypdf.generic import (ArrayObject, DecodedStreamObject, DictionaryObject,
                           NameObject)
from PySide6.QtPdf import QPdfDocumentRenderOptions


def render_options():
    options = QPdfDocumentRenderOptions()
    options.setRenderFlags(QPdfDocumentRenderOptions.RenderFlag.Annotations)
    return options


def _appearance(annotation):
    appearance = annotation.get("/AP")
    if not appearance:
        return None
    normal = appearance.get_object().get("/N")
    if normal is None:
        return None
    normal = normal.get_object()
    if not hasattr(normal, "get_data"):
        state = annotation.get("/AS")
        if state is None or state not in normal:
            return None
        normal = normal[state].get_object()
    return normal if hasattr(normal, "get_data") else None


def _transform(annotation, appearance):
    x0, y0, x1, y1 = map(float, annotation["/Rect"])
    bx0, by0, bx1, by1 = map(float, appearance["/BBox"])
    a, b, c, d, e, f = map(float, appearance.get("/Matrix", (1, 0, 0, 1, 0, 0)))
    points = [(a*x+c*y+e, b*x+d*y+f) for x, y in ((bx0, by0), (bx1, by0), (bx0, by1), (bx1, by1))]
    left, right = min(p[0] for p in points), max(p[0] for p in points)
    bottom, top = min(p[1] for p in points), max(p[1] for p in points)
    if right <= left or top <= bottom or x1 <= x0 or y1 <= y0:
        raise ValueError("Lớp hiển thị chữ ký/QR có kích thước không hợp lệ.")
    sx, sy = (x1-x0)/(right-left), (y1-y0)/(top-bottom)
    values = (sx, 0, 0, sy, x0-left*sx, y0-bottom*sy)
    if not all(math.isfinite(v) for v in values):
        raise ValueError("Không xác định được vị trí lớp chữ ký/QR.")
    return " ".join(format(v, ".10g") for v in values)


def _is_signature(annotation):
    seen = set()
    current = annotation
    while current is not None and id(current) not in seen:
        seen.add(id(current))
        if current.get("/FT") == "/Sig":
            return True
        parent = current.get("/Parent")
        current = parent.get_object() if parent else None
    return False


def prepare_display_pdf(source: bytes, show_signatures=True) -> bytes:
    reader = PdfReader(BytesIO(source))
    if reader.is_encrypted:
        raise ValueError("Chưa hỗ trợ PDF có mật khẩu. Hãy mở khóa tệp bằng mật khẩu hợp lệ trước khi nhập.")
    # Avoid rewriting ordinary PDFs when no visible appearance needs flattening.
    if not any(page.get("/Annots") for page in reader.pages):
        return source
    writer = PdfWriter()
    writer.clone_document_from_reader(reader)
    changed = False
    try:
        for page in writer.pages:
            annotations = page.get("/Annots")
            if not annotations:
                continue
            kept, commands = ArrayObject(), []
            for ref in annotations:
                annotation = ref.get_object()
                if not show_signatures and _is_signature(annotation):
                    changed = True
                    continue
                # Invisible, Hidden and NoView are intentionally absent on screen.
                flags = int(annotation.get("/F", 0))
                if flags & (1 | 2 | 32):
                    kept.append(ref)
                    continue
                appearance = _appearance(annotation)
                if appearance is None:
                    # Keep standard annotations for Qt's Annotations renderer.
                    # A signature widget with no appearance has nothing to draw.
                    kept.append(ref)
                    continue
                if "/Rect" not in annotation or "/BBox" not in appearance:
                    raise ValueError("Không thể hiển thị đầy đủ lớp chữ ký/QR trong tài liệu này.")
                resources = page.get("/Resources")
                resources = DictionaryObject(resources.get_object()) if resources else DictionaryObject()
                page[NameObject("/Resources")] = resources
                objects = resources.get("/XObject")
                objects = DictionaryObject(objects.get_object()) if objects else DictionaryObject()
                resources[NameObject("/XObject")] = objects
                index = len(objects)
                name = NameObject(f"/VPCCAppearance{index}")
                while name in objects:
                    index += 1
                    name = NameObject(f"/VPCCAppearance{index}")
                objects[name] = appearance.indirect_reference or writer._add_object(appearance)
                commands.append(f"q\n{_transform(annotation, appearance)} cm\n{name} Do\nQ\n".encode("ascii"))
            if commands:
                # Isolate old content so a stale CTM/clip cannot move the widgets.
                contents = page.get_contents()
                previous = contents.get_data() if contents else b""
                stream = DecodedStreamObject()
                stream.set_data(b"q\n" + previous + b"\nQ\n" + b"".join(commands))
                page[NameObject("/Contents")] = writer._add_object(stream)
                changed = True
            page[NameObject("/Annots")] = kept
        if not changed:
            return source
        result = BytesIO()
        writer.write(result)
        return result.getvalue()
    finally:
        writer.close()
