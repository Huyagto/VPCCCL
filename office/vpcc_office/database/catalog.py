"""Document metadata, version relationships and compact operation history."""
import hashlib
import json
import socket
from pathlib import Path
from uuid import uuid4

from pypdf import PdfReader


class Catalog:
    def __init__(self, db, root, actor):
        self.db, self.root, self.actor = db, root, actor

    def relative(self, path):
        return Path(path).resolve().relative_to(self.root).as_posix()

    def find(self, path):
        return self.db.execute("SELECT * FROM documents WHERE relative_path=?", (self.relative(path),)).fetchone()

    @staticmethod
    def metadata(path):
        digest = hashlib.sha256()
        with Path(path).open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024*1024), b""):
                digest.update(chunk)
        info = Path(path).stat()
        try:
            reader = PdfReader(str(path))
            count = None if reader.is_encrypted else len(reader.pages)
        except Exception:
            count = None
        return digest.hexdigest(), info.st_size, info.st_mtime_ns, count

    def event(self, action, document_id=None, details=None):
        details = {**(details or {}), **getattr(self, "client_context", {"machine": socket.gethostname()})}
        self.db.execute("INSERT INTO events(actor_id,document_id,action,details_json) VALUES(?,?,?,?)",
                        (self.actor(), document_id, action, json.dumps(details or {}, ensure_ascii=False)))

    def register(self, path, *, parent=None, action="import", state="active", details=None, display_name=None, owner_id=None):
        relative = self.relative(path)
        metadata = self.metadata(path)
        with self.db:
            if not self.db.in_transaction:
                self.db.execute("BEGIN IMMEDIATE")
            existing = self.db.execute("SELECT * FROM documents WHERE relative_path=?", (relative,)).fetchone()
            if existing:
                self.db.execute("""UPDATE documents SET sha256=?,size_bytes=?,mtime_ns=?,page_count=?,state=?,
                    updated_at=CURRENT_TIMESTAMP WHERE id=?""", (*metadata, state, existing["id"]))
                return existing["id"]
            ancestor = self.find(parent) if parent else None
            if parent and ancestor is None:
                raise ValueError("Không tìm thấy phiên bản gốc trong database.")
            document_id = uuid4().hex
            family = ancestor["family_id"] if ancestor else document_id
            version = self.db.execute("SELECT COALESCE(MAX(version),0)+1 FROM documents WHERE family_id=?", (family,)).fetchone()[0]
            display_name = ancestor["display_name"] if ancestor else (display_name or Path(path).name)
            owner_id = ancestor["cenm_owner_id"] if ancestor else owner_id
            self.db.execute("""INSERT INTO documents(id,relative_path,display_name,family_id,parent_id,version,
                sha256,size_bytes,mtime_ns,page_count,state,cenm_owner_id) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)""",
                (document_id, relative, display_name, family, ancestor["id"] if ancestor else None,
                 version, *metadata, state, owner_id))
            self.event(action, document_id, details)
            return document_id

    def move(self, source, destination, state, action):
        with self.db:
            entry = self.find(source)
            if not entry:
                raise ValueError("Không tìm thấy tài liệu trong database.")
            self.db.execute("UPDATE documents SET relative_path=?,state=?,updated_at=CURRENT_TIMESTAMP WHERE id=?",
                            (self.relative(destination), state, entry["id"]))
            self.event(action, entry["id"])

    def reconcile(self):
        """One startup pass imports old PDFs and recovers file/DB drift after a crash."""
        seen = set()
        for folder, state in ((self.root/"documents", "active"), (self.root/"trash", "trash")):
            for path in folder.iterdir():
                if path.is_symlink() or not path.is_file() or path.suffix.lower() != ".pdf":
                    continue
                relative = self.relative(path)
                seen.add(relative.casefold())
                entry = self.find(path)
                info = path.stat()
                if not entry or entry["mtime_ns"] != info.st_mtime_ns or entry["size_bytes"] != info.st_size or entry["state"] != state:
                    self.register(path, action="discover_existing", state=state)
        with self.db:
            for entry in self.db.execute("SELECT id,relative_path,state FROM documents WHERE state!='missing'").fetchall():
                if entry["relative_path"].casefold() not in seen:
                    self.db.execute("UPDATE documents SET state='missing',updated_at=CURRENT_TIMESTAMP WHERE id=?", (entry["id"],))

    def active_files(self):
        rows = self.db.execute("""SELECT relative_path FROM documents WHERE state='active'
            AND (cenm_owner_id IS NULL OR cenm_owner_id=?) ORDER BY mtime_ns DESC,relative_path""", (self.actor(),)).fetchall()
        return [self.root/row["relative_path"] for row in rows
                if (self.root/row["relative_path"]).is_file() and not (self.root/row["relative_path"]).is_symlink()]
