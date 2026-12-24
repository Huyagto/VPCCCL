"""Pure PDF transformations: return bytes without publishing a document."""
from io import BytesIO
from pypdf import PdfReader, PdfWriter, Transformation
from pypdf.annotations import Text

def edit_pdf(source, operation, pages=(), text="", second=None, options=None):
    if operation not in {"delete", "extract", "rotate", "merge", "note", "text", "image", "reorder"}:
        raise ValueError("Thao tác không hợp lệ.")
    reader = PdfReader(BytesIO(source))
    if reader.is_encrypted:
        raise ValueError("PDF có mật khẩu chưa được hỗ trợ.")
    page_order = list(pages)
    pages = set(page_order)
    options = options or {}
    if operation == "reorder" and (len(page_order) != len(reader.pages) or pages != set(range(1, len(reader.pages)+1))):
        raise ValueError("Thứ tự mới phải chứa mỗi trang đúng một lần.")
    if operation != "merge" and (not pages or any(p < 1 or p > len(reader.pages) for p in pages)):
        raise ValueError("Số trang không hợp lệ.")
    writer = PdfWriter()
    sequence = page_order if operation == "reorder" else range(1, len(reader.pages)+1)
    for index in sequence:
        page = reader.pages[index-1]
        if operation == "delete" and index in pages:
            continue
        if operation == "extract" and index not in pages:
            continue
        added = writer.add_page(page)
        if operation == "rotate" and index in pages:
            added.rotate(90)
        if operation == "note" and index in pages:
            writer.add_annotation(len(writer.pages)-1, Text(rect=(30,30,55,55), text=text))
        if operation in {"text", "image"} and index in pages:
            from .output import make_overlay
            added.transfer_rotation_to_content()
            overlay = make_overlay(float(added.cropbox.width), float(added.cropbox.height),
                                   text=text, **options)
            layer = PdfReader(overlay)
            added.merge_transformed_page(layer.pages[0], Transformation().translate(
                float(added.cropbox.left), float(added.cropbox.bottom)))
    if operation == "merge":
        extra = PdfReader(second)
        if extra.is_encrypted or not len(extra.pages):
            raise ValueError("PDF ghép không hợp lệ hoặc có mật khẩu.")
        for page in extra.pages:
            writer.add_page(page)
    if not len(writer.pages):
        raise ValueError("Không thể xóa hết các trang của tài liệu.")
    output = BytesIO()
    try:
        writer.write(output)
        return output.getvalue()
    finally:
        writer.close()
