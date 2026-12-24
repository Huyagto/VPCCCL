import hashlib
import os
from pathlib import Path
import re
import shutil
from uuid import uuid4
from pypdf import PdfReader
from ..config import ROLES

class DocumentService:
    def new_draft(self, path):
        from .drafts import DraftSession
        return DraftSession(self.document(path))

    def save_draft(self, draft):
        self.require(*ROLES[:2])
        source = self.document(draft.source)
        if not draft.dirty:
            raise ValueError("Chưa có thay đổi để lưu.")
        if hashlib.sha256(source.read_bytes()).hexdigest() != draft.original_hash:
            raise ValueError("Tệp gốc đã thay đổi bên ngoài. Bản nháp vẫn được giữ; chưa ghi file mới.")
        from io import BytesIO
        reader = PdfReader(BytesIO(draft.content))
        if reader.is_encrypted or not len(reader.pages):
            raise ValueError("Bản nháp PDF không hợp lệ.")
        target = self.destination(source.stem)
        temporary = target.with_suffix(".tmp")
        try:
            temporary.write_bytes(draft.content)
            os.replace(temporary, target)
            self._register_created(target, parent=source, action="draft_saved",
                                   details={"actions": draft.actions})
        finally:
            temporary.unlink(missing_ok=True)
        return target

    def files(self):
        self.require()
        return self.catalog.active_files()

    def document(self, path):
        self.require()
        path = Path(path)
        if path.is_symlink() or path.resolve().parent != self.documents or path.suffix.lower() != ".pdf" or not path.is_file():
            raise ValueError("Tệp không thuộc kho tài liệu.")
        entry = self.catalog.find(path)
        if entry and entry["cenm_owner_id"] is not None and entry["cenm_owner_id"] != self.current_id:
            raise PermissionError("PDF CENM này thuộc tài khoản khác.")
        if not entry:
            self.catalog.register(path, action="discover_existing")
        return path.resolve()

    @staticmethod
    def reader(path):
        reader = PdfReader(str(path))
        if reader.is_encrypted:
            raise ValueError("Chưa hỗ trợ PDF có mật khẩu. Hãy mở khóa tệp bằng mật khẩu hợp lệ trước khi nhập.")
        if not len(reader.pages):
            raise ValueError("PDF không có trang.")
        return reader

    def destination(self, stem):
        stem = re.sub(r"(?:_[0-9a-f]{10})+$", "", stem)[:130]
        return self.documents / f"{stem}_{uuid4().hex[:10]}.pdf"

    def import_pdf(self, path):
        self.require(*ROLES[:2])
        path = Path(path)
        if path.suffix.lower() != ".pdf":
            raise ValueError("Chỉ nhập tệp PDF.")
        self.reader(path)
        target = self.destination(path.stem)
        temporary = target.with_suffix(".tmp")
        try:
            shutil.copyfile(path, temporary)
            os.replace(temporary, target)
            self._register_created(target, action="import", display_name=path.name)
        finally:
            temporary.unlink(missing_ok=True)
        return target

    def _register_created(self, target, *, parent=None, action, details=None, display_name=None, owner_id=None):
        try:
            self.catalog.register(target, parent=parent, action=action, details=details,
                                  display_name=display_name, owner_id=owner_id)
        except Exception:
            # This generated file is not published if its database transaction fails.
            target.unlink(missing_ok=True)
            raise

    @staticmethod
    def parse_pages(text, count):
        return set(DocumentService.parse_page_order(text, count))

    @staticmethod
    def parse_page_order(text, count):
        try:
            pages = []
            for part in text.split(","):
                part = part.strip()
                if re.fullmatch(r"\d+\s*-\s*\d+", part):
                    first, last = map(int, part.split("-"))
                    if first > last or first < 1 or last > count:
                        raise ValueError()
                    pages.extend(range(first, last+1))
                else:
                    pages.append(int(part))
        except ValueError as exc:
            raise ValueError("Nhập số trang hoặc khoảng trang, ví dụ 1,3-5.") from exc
        if not pages or min(pages) < 1 or max(pages) > count:
            raise ValueError(f"Số trang phải nằm trong khoảng 1–{count}.")
        return pages

    def edit(self, path, operation, pages=(), text="", second=None, options=None):
        self.require(*ROLES[:2])
        path = self.document(path)
        from ..pdf.editing import edit_pdf
        result = edit_pdf(path.read_bytes(), operation, pages, text, second, options)
        target = self.destination(path.stem)
        temporary = target.with_suffix(".tmp")
        try:
            temporary.write_bytes(result)
            os.replace(temporary, target)
            self._register_created(target, parent=path, action="edit_"+operation,
                                   details={"pages": list(pages)})
        finally:
            temporary.unlink(missing_ok=True)
        return target

    def export_pdf(self, path, destination):
        self.require()
        path = self.document(path)
        destination = Path(destination)
        if destination.resolve() == path or destination.resolve().parent in {self.documents, self.trash}:
            raise ValueError("Chọn nơi lưu ngoài kho để giữ nguyên tài liệu gốc.")
        if destination.suffix.lower() != ".pdf":
            raise ValueError("Tên tệp phải có đuôi .pdf.")
        shutil.copyfile(path, destination)
        entry = self.catalog.find(path)
        with self.db:
            self.catalog.event("export", entry["id"], {"filename": destination.name})
        return destination

    def redact(self, path, regions, dpi=300, progress=None, expected_hash=None):
        self.require(*ROLES[:2])
        path = self.document(path)
        source = path.read_bytes()
        if expected_hash and hashlib.sha256(source).hexdigest() != expected_hash:
            raise ValueError("Tệp gốc đã thay đổi sau khi khoanh vùng. Mở lại để chọn đúng vùng cần xóa.")
        from ..pdf.redaction import rebuild_redacted_pdf, validate_regions
        regions = validate_regions(regions, len(self.reader(path).pages))
        # Rebuild every page so the new PDF contains no original OCR, hidden text,
        # embedded source images, form values, attachments, or digital signatures.
        target = self.destination(path.stem + "_da-xoa-vung")
        temporary = target.with_suffix(".tmp")
        try:
            rebuild_redacted_pdf(source, temporary, regions, dpi, progress)
            self.require(*ROLES[:2])
            os.replace(temporary, target)
            self._register_created(target, parent=path, action="redact",
                                   details={"pages": sorted(regions), "region_count": sum(map(len, regions.values())), "dpi": dpi})
        finally:
            temporary.unlink(missing_ok=True)
        return target

    def remove(self, path):
        self.require(*ROLES[:2])
        path = self.document(path)
        target = self.trash / f"{uuid4().hex[:8]}_{path.name}"
        path.rename(target)
        try:
            self.catalog.move(path, target, "trash", "trash")
        except Exception:
            target.rename(path)
            raise
        return target

    def restore(self, path):
        self.require(*ROLES[:2])
        path = Path(path)
        if path.is_symlink() or path.resolve().parent != self.trash or not path.is_file():
            raise ValueError("Chọn tệp trong thùng rác của ứng dụng.")
        entry = self.catalog.find(path)
        if entry and entry["cenm_owner_id"] is not None and entry["cenm_owner_id"] != self.current_id:
            raise PermissionError("PDF CENM này thuộc tài khoản khác.")
        self.reader(path)
        if not self.catalog.find(path):
            self.catalog.register(path, action="discover_existing", state="trash")
        target = self.destination(path.stem)
        path.rename(target)
        try:
            self.catalog.move(path, target, "active", "restore")
        except Exception:
            target.rename(path)
            raise
        return target
