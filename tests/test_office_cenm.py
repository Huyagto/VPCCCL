from contextlib import closing
from datetime import date
from io import BytesIO
from pathlib import Path
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"office"))
from pypdf import PdfWriter
from vpcc_office.config import ROLES
from vpcc_office.integrations import cenm_dom as dom
from vpcc_office.integrations.cenm import CenmSession, CenmError, ELEMENT_KEY, ORIGIN, matches_dossier
from vpcc_office.services.office import Office


class FakeDriver:
    def __init__(self, root):
        self.downloads = Path(root)
        self.url = ORIGIN+"/App_form/pcchs/pcchs_hs.aspx"
        self.page = 1
        self.day = "17/12/2026"
        self.selected = None
        self.closed = False
        self.commands = []
        self.empty = False
        self.files = [{"id":"f1","name":"document.pdf","type":"VB"}]

    def command(self, method, path, data=None):
        self.commands.append((method,path))
        if path == "/url":
            if method == "POST": self.url = data["url"]
            return self.url
        if path == "/window/handles": return ["owned"]
        if path in ("/window", "/frame"): return None
        raise AssertionError(path)

    def execute(self, script, *args):
        if script == dom.LOGIN: return {ELEMENT_KEY:"login"}
        if "barG_pcchs_hs_st" in script: return {ELEMENT_KEY:"menu"} if "login.aspx" not in self.url else None
        if script in (dom.TRACK_REQUESTS, dom.IDLE): return True
        if script == dom.SET_DATE:
            self.day = args[0]
            return True
        if script == dom.READ_DATE: return [self.day]*2
        if "NPa_cc" in script: return None
        if script == dom.LIST:
            rows = [] if self.empty else [{"id":str(self.page),"number":"HS"+str(self.page),"scc":"000"+str(self.page),
                "date":self.day,"name":"Nguyễn Văn A" if self.page==1 else "Trần Thị B","search_text":""}]
            return {"page":self.page,"total":0 if self.empty else 2,"rows":rows}
        if script == dom.PAGE:
            self.page = args[0]
            return True
        if script == dom.SELECT_DOSSIER: return {ELEMENT_KEY:"row:"+args[0]}
        if script == dom.ATTACHMENTS: return self.files if self.selected == args[0] else None
        if script == dom.SELECT_ATTACHMENT:
            if args[0] != self.selected or args[1] not in self.files: raise CenmError("Sai tệp")
            return True
        if script == dom.VIEW_BUTTON: return {ELEMENT_KEY:"view"}
        raise AssertionError(script[:50])

    def click(self, element):
        value = element[ELEMENT_KEY]
        if value == "login": self.url = ORIGIN+"/menuM.aspx"
        elif value == "menu": self.url = ORIGIN+"/App_form/pcchs/pcchs_hs.aspx"
        elif value.startswith("row:"): self.selected=value.split(":",1)[1]
        elif value == "view":
            writer=PdfWriter(); writer.add_blank_page(width=300,height=400)
            writer.write(self.downloads/"download.pdf"); writer.close()

    def close(self): self.closed=True


class CenmTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.driver = FakeDriver(self.root)
        self.session = CenmSession(self.root,self.root,driver=self.driver)

    def tearDown(self): self.temp.cleanup()

    def test_login_all_pages_filters_and_exact_download(self):
        self.session.login("employee", "server-password")
        rows = self.session.lookup_date("2026-12-17")
        self.assertEqual([r["id"] for r in rows], ["1","2"])
        self.assertTrue(matches_dossier(rows[0],"nguyen van"))
        self.assertTrue(matches_dossier(rows[0],"1"))
        self.assertFalse(matches_dossier(rows[1],"nguyen"))
        files = self.session.attachments("1")
        content = self.session.download("1", files[0])
        self.assertTrue(content.startswith(b"%PDF-"))
        self.assertFalse(list(self.root.glob("download.pdf")))
        with self.assertRaises(CenmError): self.session.attachments("unknown")
        with self.assertRaises(CenmError): self.session.download("2",files[0])
        self.assertTrue(all(path in {"/url","/window/handles","/window","/frame"} for _,path in self.driver.commands))

    def test_empty_date_and_origin_expiration(self):
        self.session.username="employee"; self.session.authenticated=True
        self.driver.empty=True
        self.assertEqual(self.session.lookup_date("2026-12-17"), [])
        self.driver.url="https://example.org/"
        with self.assertRaises(CenmError): self.session._origin()
        self.driver.url=ORIGIN+"/login.aspx"
        with self.assertRaises(CenmError): self.session._origin()
        self.assertFalse(self.session.authenticated)

    def test_cache_matches_cenm_account_and_deduplicates_download(self):
        with closing(Office(self.root/"data")) as office:
            self.session.username="employee"; self.session.authenticated=True
            office.accept_cenm_login(self.session, "same-password")
            self.assertTrue(office.login("employee", "same-password"))
            rows=self.session.lookup_date("2026-12-17")
            office.cache_cenm_day("2026-12-17",rows)
            filtered, stamp=office.cached_cenm_day("2026-12-17","nguyen")
            self.assertEqual(len(filtered),1); self.assertIsNotNone(stamp)
            files=self.session.attachments("1")
            content=self.session.download("1",files[0])
            first=office.receive_cenm_pdf("1",files[0],content)
            second=office.receive_cenm_pdf("1",files[0],content)
            self.assertEqual(first,second)
            self.assertEqual(len(office.files()),1)
            office.add_user("other","123456",ROLES[1])
            office.login("other","123456")
            self.assertEqual(office.files(),[])
            with self.assertRaises(PermissionError): office.document(first)
            self.assertEqual(office.cached_cenm_day("2026-12-17")[0],[])
            self.assertEqual(office.cached_cenm_attachments("1"),[])
            with self.assertRaises(PermissionError): office.cache_cenm_day("2026-12-17",rows)
            with self.assertRaises(PermissionError): office.receive_cenm_pdf("1",files[0],content)
            with office.db:
                office.db.execute("UPDATE users SET disabled=1 WHERE name='employee'")
            with self.assertRaises(PermissionError): office.accept_cenm_login(self.session,"same-password")

    def test_unverified_login_cannot_create_local_user(self):
        with closing(Office(self.root/"data")) as office:
            with self.assertRaises(ValueError): office.accept_cenm_login(self.session,"anything")
            self.assertFalse(office.has_users())

    def test_download_releases_a_pdf_briefly_locked_by_chrome(self):
        self.session.username = "employee"
        self.session.authenticated = True
        self.session.lookup_date("2026-12-17")
        files = self.session.attachments("1")
        original_unlink = Path.unlink
        attempts = []

        def briefly_locked(path, *args, **kwargs):
            attempts.append(path.name)
            if len(attempts) == 1:
                raise PermissionError("fixture: Chrome still owns the file")
            return original_unlink(path, *args, **kwargs)

        with patch.object(Path, "unlink", briefly_locked):
            content = self.session.download("1", files[0])
        self.assertTrue(content.startswith(b"%PDF-"))
        self.assertEqual(attempts, ["download.pdf", "download.pdf"])
        self.assertFalse(list(self.driver.downloads.glob("*.pdf")))


if __name__ == "__main__": unittest.main()
