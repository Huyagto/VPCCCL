import hashlib
from contextlib import closing, contextmanager
import json
from pathlib import Path
import secrets
import sqlite3
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"office"))
from vpcc_office.config import ROLES
from vpcc_office.database.connection import SCHEMA_VERSION
from vpcc_office.services.office import Office
from pypdf import PdfWriter


@contextmanager
def connection(path):
    with closing(sqlite3.connect(path)) as db:
        with db:
            yield db


class DatabaseTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.data = self.root/"data"
        self.data.mkdir()
        self.source = self.root/"source.pdf"
        self.pdf(self.source)
        self.stores = []

    def tearDown(self):
        for store in self.stores:
            store.close()
        self.temp.cleanup()

    @staticmethod
    def pdf(path):
        writer = PdfWriter()
        writer.add_blank_page(width=300, height=400)
        writer.add_blank_page(width=300, height=400)
        writer.write(path)
        writer.close()

    def open(self):
        store = Office(self.data)
        self.stores.append(store)
        return store

    def admin(self):
        store = self.open()
        store.add_user("admin", "123456", ROLES[0])
        self.assertTrue(store.login("admin", "123456"))
        return store

    def test_old_database_upgrade_preserves_login_pdfs_and_backup(self):
        salt = secrets.token_bytes(24)
        hashed = hashlib.pbkdf2_hmac("sha256", b"123456", salt, 260_000)
        with connection(self.data/"office.sqlite3") as old:
            old.execute("CREATE TABLE users(id INTEGER PRIMARY KEY,name TEXT COLLATE NOCASE UNIQUE,salt BLOB,hash BLOB,role TEXT,disabled INTEGER DEFAULT 0)")
            old.execute("INSERT INTO users(name,salt,hash,role) VALUES(?,?,?,?)", ("existing", salt, hashed, ROLES[0]))
        for folder in ("documents", "trash"):
            (self.data/folder).mkdir()
            self.pdf(self.data/folder/"existing.pdf")
        original = (self.data/"documents/existing.pdf").read_bytes()
        store = self.open()
        self.assertTrue(store.login("existing", "123456"))
        self.assertEqual(store.db.execute("PRAGMA user_version").fetchone()[0], SCHEMA_VERSION)
        self.assertEqual(store.db.execute("PRAGMA journal_mode").fetchone()[0], "wal")
        self.assertEqual(store.db.execute("PRAGMA foreign_keys").fetchone()[0], 1)
        self.assertEqual(store.db.execute("SELECT COUNT(*) FROM documents").fetchone()[0], 2)
        self.assertEqual((self.data/"documents/existing.pdf").read_bytes(), original)
        backups = list((self.data/"backups/migrations").glob("*.sqlite3"))
        self.assertEqual(len(backups), 1)
        with connection(backups[0]) as backup:
            self.assertEqual(backup.execute("SELECT hash FROM users").fetchone()[0], hashed)
            self.assertEqual(backup.execute("PRAGMA integrity_check").fetchone()[0], "ok")
        self.open()
        self.assertEqual(len(list((self.data/"backups/migrations").glob("*.sqlite3"))), 1)
        self.assertEqual(store.db.execute("SELECT COUNT(*) FROM documents").fetchone()[0], 2)

    def test_document_versions_history_trash_restore(self):
        store = self.admin()
        original = store.import_pdf(self.source)
        version2 = store.edit(original, "rotate", [1])
        version3 = store.edit(original, "extract", [1])
        root = store.document_info(original)
        second, third = store.document_info(version2), store.document_info(version3)
        self.assertEqual((root["version"], second["version"], third["version"]), (1,2,3))
        self.assertEqual(second["parent_id"], root["id"])
        self.assertEqual(third["parent_id"], root["id"])
        self.assertEqual(root["display_name"], self.source.name)
        self.assertEqual(root["sha256"], hashlib.sha256(original.read_bytes()).hexdigest())
        self.assertEqual(root["page_count"], 2)
        trashed = store.remove(version2)
        self.assertEqual(store.catalog.find(trashed)["state"], "trash")
        restored = store.restore(trashed)
        self.assertEqual(store.document_info(restored)["id"], second["id"])
        self.assertEqual(store.document_info(restored)["state"], "active")
        actions = [row["action"] for row in store.document_history(original)]
        for action in ("import", "edit_rotate", "edit_extract", "trash", "restore"):
            self.assertIn(action, actions)
        self.assertFalse(store.db.execute("PRAGMA foreign_key_check").fetchall())

    def test_database_failure_does_not_leave_untracked_output_or_move(self):
        store = self.admin()
        source = store.import_pdf(self.source)
        before = set(store.files())
        with patch.object(store.catalog, "register", side_effect=sqlite3.OperationalError("fixture disk full")):
            with self.assertRaises(sqlite3.OperationalError):
                store.edit(source, "rotate", [1])
            with self.assertRaises(sqlite3.OperationalError):
                store.import_pdf(self.source)
        self.assertEqual(set(store.files()), before)
        self.assertEqual(set(store.documents.glob("*.pdf")), before)
        self.assertFalse(list(store.documents.glob("*.tmp")))
        with patch.object(store.catalog, "move", side_effect=sqlite3.OperationalError("fixture locked")):
            with self.assertRaises(sqlite3.OperationalError):
                store.remove(source)
        self.assertTrue(source.exists())
        self.assertFalse(list(store.trash.glob("*.pdf")))
        self.assertEqual(store.document_info(source)["state"], "active")

    def test_preferences_and_external_file_reconciliation(self):
        store = self.admin()
        store.set_preference("hide_signatures", False)
        other = self.open()
        self.assertTrue(other.login("admin", "123456"))
        self.assertIs(other.preference("hide_signatures", True), False)
        external = store.documents/"external.pdf"
        external.write_bytes(self.source.read_bytes())
        store.reconcile_documents()
        self.assertIn(external, store.files())
        old_id = store.document_info(external)["id"]
        external.unlink()
        store.reconcile_documents()
        self.assertEqual(store.db.execute("SELECT state FROM documents WHERE id=?", (old_id,)).fetchone()[0], "missing")
        self.assertNotIn(external, store.files())
        self.assertNotIn("123456", json.dumps([dict(row) for row in store.db.execute("SELECT * FROM events")]))

    def test_cenm_launch_record_does_not_claim_upload_success(self):
        store = self.admin()
        dist = self.root/"dist"
        dist.mkdir()
        (dist/"CENMScan-v1.2.3.exe").write_bytes(b"fixture")
        with patch("vpcc_office.services.cenm.subprocess.Popen") as popen:
            popen.return_value.pid = 12345
            store.launch_cenm(self.root, "CENMScan-v")
        row = store.db.execute("SELECT * FROM tool_runs").fetchone()
        self.assertEqual(row["state"], "launched")
        self.assertEqual(row["process_id"], 12345)

    def test_newer_database_version_is_not_downgraded(self):
        with connection(self.data/"office.sqlite3") as db:
            db.execute("PRAGMA user_version=999")
        with self.assertRaises(RuntimeError):
            self.open()
        with connection(self.data/"office.sqlite3") as db:
            self.assertEqual(db.execute("PRAGMA user_version").fetchone()[0], 999)

    def test_schema_one_upgrade_adds_cenm_without_losing_catalog(self):
        from vpcc_office.database.connection import SCHEMA
        with connection(self.data/"office.sqlite3") as db:
            for statement in SCHEMA:
                db.execute(statement)
            db.execute("PRAGMA user_version=1")
            db.execute("INSERT INTO users(name,salt,hash,role) VALUES('existing',?,?,?)",(b'salt',b'oldhash',ROLES[0]))
        store=self.open()
        self.assertEqual(store.db.execute("PRAGMA user_version").fetchone()[0],SCHEMA_VERSION)
        self.assertEqual(store.db.execute("SELECT hash FROM users").fetchone()[0],b'oldhash')
        self.assertIn('cenm_owner_id',[row[1] for row in store.db.execute('PRAGMA table_info(documents)')])
        self.assertTrue(list((self.data/'backups/migrations').glob('schema-1-*.sqlite3')))


if __name__ == "__main__":
    unittest.main()
