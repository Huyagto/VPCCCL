"""In-memory PDF edit history; only DocumentService.save_draft writes a file."""
from dataclasses import dataclass
import hashlib
from io import BytesIO
from pathlib import Path

from pypdf import PdfReader
from ..pdf.editing import edit_pdf
from ..pdf.redaction import rebuild_redacted_pdf


@dataclass(frozen=True)
class Snapshot:
    content: bytes
    action: str


class DraftSession:
    def __init__(self, path, memory_limit=384*1024**2):
        self.source = Path(path).resolve()
        content = self.source.read_bytes()
        self.original_hash = hashlib.sha256(content).hexdigest()
        self.snapshots = [Snapshot(content, "original")]
        self.position = 0
        self.memory_limit = memory_limit

    @property
    def content(self):
        return self.snapshots[self.position].content

    @property
    def dirty(self):
        return self.position != 0

    @property
    def can_undo(self):
        return self.position > 0

    @property
    def can_redo(self):
        return self.position < len(self.snapshots)-1

    @property
    def page_count(self):
        return len(PdfReader(BytesIO(self.content)).pages)

    @property
    def actions(self):
        return [state.action for state in self.snapshots[1:self.position+1]]

    def _push(self, content, action):
        kept = self.snapshots[:self.position+1]
        if sum(len(s.content) for s in kept)+len(content) > self.memory_limit:
            raise ValueError("Bản nháp vượt giới hạn bộ nhớ. Lưu bản hiện tại trước khi sửa tiếp.")
        self.snapshots = kept + [Snapshot(content, action)]
        self.position += 1

    def apply(self, operation, pages=(), text="", second=None, options=None):
        self._push(edit_pdf(self.content, operation, pages, text, second, options), operation)

    def redact(self, regions, dpi=300, progress=None):
        result = rebuild_redacted_pdf(self.content, None, regions, dpi, progress)
        self._push(result, "redact")

    def undo(self):
        if self.can_undo:
            self.position -= 1

    def redo(self):
        if self.can_redo:
            self.position += 1

    def discard(self):
        self.snapshots = self.snapshots[:1]
        self.position = 0
