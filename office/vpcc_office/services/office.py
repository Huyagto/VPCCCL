"""Application service facade: UI uses this boundary instead of writing SQL."""
import json
from pathlib import Path

from ..database.connection import open_database
from ..database.catalog import Catalog
from ..config import ROLES
from .accounts import AccountService
from .documents import DocumentService
from .cenm import CenmService


class Office(AccountService, DocumentService, CenmService):
    def __init__(self, root: Path, *, connection_factory=None, reconcile=True):
        self.root = Path(root).resolve()
        self.documents, self.trash = self.root/"documents", self.root/"trash"
        self.documents.mkdir(parents=True, exist_ok=True)
        self.trash.mkdir(exist_ok=True)
        self.current_id = None
        self.cenm_session = None
        self.db = open_database(self.root, **({"factory": connection_factory} if connection_factory else {}))
        self.catalog = Catalog(self.db, self.root, lambda: self.current_id)
        try:
            if reconcile:
                self.catalog.reconcile()
        except Exception:
            self.db.close()
            raise

    def preference(self, key, default=None):
        self.require()
        row = self.db.execute("SELECT value_json FROM preferences WHERE user_id=? AND key=?", (self.current_id, key)).fetchone()
        return json.loads(row[0]) if row else default

    def set_preference(self, key, value):
        self.require()
        with self.db:
            self.db.execute("""INSERT INTO preferences(user_id,key,value_json) VALUES(?,?,?)
                ON CONFLICT(user_id,key) DO UPDATE SET value_json=excluded.value_json""",
                (self.current_id, key, json.dumps(value, ensure_ascii=False)))

    def document_info(self, path):
        self.require()
        entry = self.catalog.find(path)
        if entry and entry["cenm_owner_id"] is not None and entry["cenm_owner_id"] != self.current_id:
            raise PermissionError("PDF CENM này thuộc tài khoản khác.")
        return entry

    def reconcile_documents(self):
        self.require()
        self.catalog.reconcile()

    def document_history(self, path):
        self.require()
        entry = self.document_info(path)
        if not entry:
            return []
        return self.db.execute("""SELECT e.*,u.name AS actor FROM events e
            LEFT JOIN users u ON u.id=e.actor_id JOIN documents d ON d.id=e.document_id
            WHERE d.family_id=? ORDER BY e.id DESC LIMIT 200""", (entry["family_id"],)).fetchall()

    def record_print(self, path, hidden_signatures):
        self.require()
        entry = self.document_info(path)
        with self.db:
            self.catalog.event("print_sent", entry["id"], {"hidden_signature_layers": bool(hidden_signatures)})

    def trashed_files(self):
        self.require()
        rows = self.db.execute("""SELECT relative_path FROM documents WHERE state='trash'
            AND (cenm_owner_id IS NULL OR cenm_owner_id=?) ORDER BY updated_at DESC""", (self.current_id,)).fetchall()
        return [self.root/row[0] for row in rows if (self.root/row[0]).is_file()]

    def close(self):
        from .cenm_identity import clear_identity
        clear_identity(self)
        if self.cenm_session:
            self.cenm_session.close()
            self.cenm_session = None
        self.db.close()

    def logout(self):
        from .cenm_identity import clear_identity
        clear_identity(self)
        if self.cenm_session:
            self.cenm_session.close()
            self.cenm_session = None
        self.current_id = None
