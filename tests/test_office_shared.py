from contextlib import closing
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import socket
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "office"))
from pypdf import PdfWriter
from vpcc_office.services.office import Office
from vpcc_office.services.shared import SharedOffice
from vpcc_office.server.api import OfficeAPI
from vpcc_office.server.setup import certificate, prepare


class SharedTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import uvicorn
        cls.temp = tempfile.TemporaryDirectory(prefix="vpcc-lan-test-")
        cls.root = Path(cls.temp.name).resolve()
        cls.store = cls.root / "server"
        with closing(Office(cls.store)) as office:
            office.add_user("admin", "fixture-password", "Quản trị")
            office.login("admin", "fixture-password")
            office.add_user("viewer", "fixture-password", "Chỉ xem")
            office.add_user("other", "fixture-password", "Nhân viên")
        ca = certificate(cls.root / "tls", ["127.0.0.1"])
        cls.api = OfficeAPI(cls.store)
        cls.socket = socket.socket(); cls.socket.bind(("127.0.0.1", 0))
        cls.port = cls.socket.getsockname()[1]
        config = uvicorn.Config(cls.api, host="127.0.0.1", port=cls.port, ssl_keyfile=str(cls.root / "tls/server.key"), ssl_certfile=str(cls.root / "tls/server.pem"),
                                log_level="critical", access_log=False, lifespan="off", loop="asyncio", http="h11")
        cls.server = uvicorn.Server(config)
        cls.thread = threading.Thread(target=lambda: cls.server.run(sockets=[cls.socket]), daemon=True)
        cls.thread.start()
        deadline = time.monotonic()+10
        while not cls.server.started:
            if time.monotonic() > deadline: raise RuntimeError("TLS server did not start")
            time.sleep(.02)
        cls.settings = {"url": f"https://127.0.0.1:{cls.port}", "ca_pem": ca}
        cls.pdf = cls.root / "sample.pdf"
        writer = PdfWriter(); writer.add_blank_page(width=300, height=400); writer.write(cls.pdf); writer.close()

    @classmethod
    def tearDownClass(cls):
        cls.server.should_exit = True; cls.thread.join(10)
        cls.socket.close(); cls.temp.cleanup()

    def client(self, name="admin"):
        client = SharedOffice(self.root / ("client-" + str(time.time_ns())), self.settings)
        self.assertTrue(client.login(name, "fixture-password"))
        self.addCleanup(client.close)
        return client

    def test_two_clients_share_pdf_versions_preferences_and_trash(self):
        a, b = self.client(), self.client()
        original = a.import_pdf(self.pdf)
        identity = a.document_info(original)["id"]
        remote = next(p for p in b.files() if b.document_info(p)["id"] == identity)
        self.assertEqual(b.document(remote).read_bytes(), self.pdf.read_bytes())
        draft = b.new_draft(remote); draft.apply("rotate", [1])
        count = len(a.files())
        self.assertEqual(count, len(b.files()))
        saved = b.save_draft(draft)
        self.assertEqual(a.document_info(next(p for p in a.files() if a.document_info(p)["id"] == b.document_info(saved)["id"]))["version"], 2)
        self.assertEqual(a.document(original).read_bytes(), self.pdf.read_bytes())
        b.set_preference("fixture", {"shared": True})
        self.assertEqual(a.preference("fixture"), {"shared": True})
        trashed = b.remove(saved)
        self.assertNotIn(b.document_info(saved)["id"], [a.document_info(p)["id"] for p in a.files()])
        b.restore(trashed)
        self.assertIn("draft_saved", [e["action"] for e in b.document_history(saved)])

    def test_lost_save_reply_is_replayed_across_client_restart(self):
        client = self.client()
        original = client.import_pdf(self.pdf)
        draft = client.new_draft(original); draft.apply("rotate", [1])
        before = len(client.files())
        actual = client.request
        dropped = []
        def drop_reply(route, body):
            result = actual(route, body)
            if body.get("operation") == "save" and not dropped:
                dropped.append(True); raise ConnectionError("fixture: lost acknowledgement")
            return result
        with patch.object(client, "request", side_effect=drop_reply):
            first = client.save_draft(draft)
        self.assertEqual(len(client.files()), before+1)
        second = client.save_draft(draft)
        self.assertEqual(first, second)
        self.assertEqual(len(client.files()), before+1)
        restarted = SharedOffice(client.root, self.settings)
        self.addCleanup(restarted.close)
        self.assertTrue(restarted.login("admin", "fixture-password"))
        restarted.files()
        self.assertEqual(restarted.save_draft(draft), first)
        self.assertEqual(len(restarted.files()), before+1)

    def test_concurrent_saves_preserve_both_versions(self):
        a, b = self.client(), self.client()
        original = a.import_pdf(self.pdf)
        identity = a.document_info(original)["id"]
        other = next(p for p in b.files() if b.document_info(p)["id"] == identity)
        da, db = a.new_draft(original), b.new_draft(other)
        da.apply("rotate", [1]); db.apply("note", [1], "fixture")
        with ThreadPoolExecutor(2) as pool:
            futures = [pool.submit(a.save_draft, da), pool.submit(b.save_draft, db)]
            results = [f.result(timeout=15) for f in futures]
        self.assertEqual({a.document_info(results[0])["version"], b.document_info(results[1])["version"]}, {2, 3})

    def test_permissions_revocation_and_no_password_hashes_in_api(self):
        admin, viewer = self.client(), self.client("viewer")
        path = admin.import_pdf(self.pdf)
        with self.assertRaises(PermissionError): viewer.import_pdf(self.pdf)
        with self.assertRaises(PermissionError): viewer.call("upload", name="x.pdf", content="")
        self.assertNotIn("hash", admin.call("me")); self.assertNotIn("salt", admin.call("me"))
        row = next(u for u in admin.users() if u["name"] == "viewer")
        admin.toggle_user(row["id"])
        try:
            with self.assertRaises(PermissionError): viewer.files()
        finally:
            admin.toggle_user(row["id"])

    def test_lost_network_keeps_draft_and_never_writes_local_database(self):
        client = self.client()
        draft = client.new_draft(client.import_pdf(self.pdf)); draft.apply("rotate", [1])
        with patch.object(client, "request", side_effect=ConnectionError("fixture: server unavailable")):
            with self.assertRaises(ConnectionError): client.save_draft(draft)
        self.assertTrue(draft.dirty)
        self.assertFalse((client.root / "office.sqlite3").exists())

    def test_global_cenm_lease_survives_api_restart(self):
        a, b = self.client(), self.client("other")
        a.acquire_cenm()
        try:
            restarted = OfficeAPI(self.store)
            with self.assertRaises(ValueError):
                restarted.dispatch("/v1/call", {"operation":"lease_acquire", "args":{"machine":"fixture"}, "request_id":"aa73b92f-cef4-4ce5-a455-117f8bc1f401"}, b.token)
        finally:
            a.release_cenm()
        b.acquire_cenm(); b.release_cenm()

    def test_migration_copies_database_users_and_pdfs_without_deleting_source(self):
        source = self.root / "migration-source"
        with closing(Office(source)) as office:
            office.add_user("migration", "fixture-password", "Quản trị"); office.login("migration", "fixture-password")
            path = office.import_pdf(self.pdf)
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
        folder = self.root / "migration-app"
        folder.mkdir(exist_ok=True)
        legacy = self.root / "legacy-fixture"
        journal = legacy / "CENMAudit/signing-journal/record.json"
        journal.parent.mkdir(parents=True); journal.write_text('{"fixture":"uncertain"}')
        credential = legacy / "CENMAudit/credentials.xml"
        credential.write_text("fixture: must not copy credentials")
        # Disposable file-copy fixture only: no browser or actual CENM session is opened.
        with patch('vpcc_office.integrations.cenm.active_legacy_tools',return_value=[]):
            target, config = prepare(folder, source, host="127.0.0.1", legacy_root=legacy)
        with closing(Office(target)) as office:
            self.assertTrue(office.login("migration", "fixture-password"))
            self.assertEqual(hashlib.sha256(office.files()[0].read_bytes()).hexdigest(), digest)
        self.assertTrue(path.exists())
        self.assertEqual((folder / "VPCCOffice-cenm/CENMAudit/signing-journal/record.json").read_bytes(), journal.read_bytes())
        self.assertFalse((folder / "VPCCOffice-cenm/CENMAudit/credentials.xml").exists())
        self.assertTrue(journal.exists())
        self.assertTrue(json.loads(config.read_text())["ca_pem"].startswith("-----BEGIN CERTIFICATE"))
        with self.assertRaises(ValueError): prepare(folder, source)

    def test_unknown_tls_certificate_is_rejected(self):
        ca = certificate(self.root / "wrong-ca", ["127.0.0.1"])
        client = SharedOffice(self.root / "wrong-tls-client", {**self.settings, "ca_pem": ca})
        with self.assertRaises(ConnectionError): client.login("admin", "fixture-password")

    def test_usage_history_records_user_machine_and_server_observed_address(self):
        client = self.client()
        client.set_preference('audit-fixture', True)
        rows = client.usage_history()
        row = next(r for r in rows if r['action'] == 'set_preference')
        self.assertEqual(row['actor_name'], 'admin')
        self.assertTrue(row['machine'])
        self.assertEqual(row['peer'], '127.0.0.1')

    def test_cenm_pdf_is_isolated_by_account_on_server(self):
        a, b = self.client(), self.client("other")
        import base64
        entry = a.call("cenm_pdf", dossier_id="fixture-dossier", attachment={"id":"fixture-pdf", "name":"private.pdf"}, content=base64.b64encode(self.pdf.read_bytes()).decode())
        self.assertNotIn(entry["id"], [b.document_info(p)["id"] for p in b.files()])
        with self.assertRaises(PermissionError): b.call("download", id=entry["id"])

    def test_qt_uses_shared_documents_and_only_save_publishes(self):
        from PySide6.QtWidgets import QApplication
        from vpcc_office.ui.window import Window
        app = QApplication.instance() or QApplication([])
        client = self.client()
        source = client.import_pdf(self.pdf)
        window = Window(client)
        try:
            window.refresh(source)
            count = len(client.files())
            window.apply_edit("rotate", [1])
            self.assertTrue(window.draft.dirty)
            self.assertEqual(len(client.files()), count)
            window.undo_button.click(); self.assertFalse(window.draft.dirty)
            window.redo_button.click(); self.assertTrue(window.draft.dirty)
            window.save_draft_button.click()
            self.assertEqual(len(client.files()), count+1)
            self.assertFalse(window.draft.dirty)
        finally:
            window.close(); app.processEvents()


if __name__ == "__main__": unittest.main()
