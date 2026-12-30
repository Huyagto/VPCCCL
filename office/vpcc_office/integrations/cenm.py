"""Owned Chrome/WebDriver session for CENM login, lookup and PDF download only."""
from __future__ import annotations

import csv
from datetime import date, datetime
import io
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import tempfile
import threading
import time
import unicodedata
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

from . import cenm_dom as dom
from ..config import RESOURCE_ROOT

ORIGIN = "https://hcm.cenm.vn"
ELEMENT_KEY = "element-6066-11e4-a52e-4f735466cecf"


class CenmError(Exception):
    pass


class CenmCanceled(CenmError):
    pass


def fold(value):
    value = str(value).lower().replace("đ", "d")
    return "".join(c for c in unicodedata.normalize("NFD", value) if not unicodedata.combining(c))


def matches_dossier(row, query):
    query = fold(query).strip()
    if not query:
        return True
    text = " ".join(str(row.get(key, "")) for key in ("scc", "name", "number", "search_text"))
    if query in fold(text):
        return True
    return query.isdigit() and query.lstrip("0") == str(row.get("scc", "")).lstrip("0")


def active_legacy_tools():
    if os.name != "nt":
        return []
    import ctypes
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.OpenMutexW.argtypes = [ctypes.c_ulong, ctypes.c_int, ctypes.c_wchar_p]
    kernel.OpenMutexW.restype = ctypes.c_void_p
    kernel.CloseHandle.argtypes = [ctypes.c_void_p]
    handle = kernel.OpenMutexW(0x00100000, False, "Local\\VPCCOffice.Cenm.Session")
    if handle:
        kernel.CloseHandle(handle)
        return ["VPCC Office / CENM"]
    if ctypes.get_last_error() not in (0, 2):
        raise CenmError("Không kiểm tra được phiên CENM trong Office.")
    result = subprocess.run(["tasklist", "/FO", "CSV", "/NH"], capture_output=True,
                            creationflags=subprocess.CREATE_NO_WINDOW, timeout=10)
    if result.returncode:
        raise CenmError("Không kiểm tra được công cụ CENM đang chạy. Thử lại sau.")
    rows = csv.reader(io.StringIO(result.stdout.decode("mbcs", errors="replace")))
    return [row[0] for row in rows if row and row[0].lower().startswith(("cenmaudit", "cenmscan", "cenmreader"))]


class WebDriver:
    def __init__(self, project, data):
        candidates = list({p for folder in (Path(project)/".cenm-driver", Path(project)/"CENMAudit/drivers", RESOURCE_ROOT/".cenm-driver")
                           for p in folder.rglob("chromedriver.exe")})
        if not candidates:
            raise CenmError("Chưa tìm thấy ChromeDriver trong .cenm-driver.")
        candidates.sort(key=lambda p: tuple(map(int, re.findall(r"\d+", p.parent.parent.name))), reverse=True)
        temporary = Path(data)/"temp"
        temporary.mkdir(parents=True, exist_ok=True)
        self.profile = tempfile.TemporaryDirectory(prefix="cenm-lookup-", dir=temporary,
                                                   ignore_cleanup_errors=True)
        self.downloads = Path(self.profile.name)/"downloads"
        self.downloads.mkdir()
        self.session_id = None
        self.process = None
        listener = socket.socket()
        listener.bind(("127.0.0.1", 0))
        self.endpoint = "http://127.0.0.1:"+str(listener.getsockname()[1])
        port = listener.getsockname()[1]
        listener.close()
        try:
            self.process = subprocess.Popen([str(candidates[0]), f"--port={port}", "--allowed-ips=127.0.0.1", "--log-level=OFF"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0)
            deadline = time.monotonic()+15
            while True:
                try:
                    self.raw("GET", "/status")
                    break
                except CenmError:
                    if time.monotonic() >= deadline:
                        raise CenmError("ChromeDriver chưa sẵn sàng.")
                    time.sleep(.15)
            result = self.raw("POST", "/session", {"capabilities": {"alwaysMatch": {
                "browserName": "chrome", "goog:chromeOptions": {
                    "args": ["--headless=new", "--no-first-run", "--disable-background-networking",
                             "--user-data-dir="+self.profile.name],
                    "prefs": {"download.default_directory": str(self.downloads), "download.prompt_for_download": False,
                              "plugins.always_open_pdf_externally": True, "credentials_enable_service": False,
                              "profile.password_manager_enabled": False}}}}})
            self.session_id = result["sessionId"]
            self.command("POST", "/timeouts", {"implicit": 0, "pageLoad": 30000, "script": 15000})
        except Exception:
            self.close()
            raise

    def raw(self, method, path, data=None):
        body = json.dumps(data).encode("utf-8") if data is not None else None
        request = Request(self.endpoint+path, data=body, method=method,
                          headers={"Content-Type": "application/json; charset=utf-8"})
        try:
            with urlopen(request, timeout=35) as response:
                result = json.load(response).get("value")
        except HTTPError as exc:
            # Do not propagate server payloads: JS argument errors could contain credentials.
            raise CenmError("Không thực hiện được thao tác đọc CENM; trang hoặc phiên đăng nhập đã thay đổi.") from None
        except (URLError, TimeoutError, OSError):
            raise CenmError("Không kết nối được phiên Chrome tra cứu CENM.") from None
        if isinstance(result, dict) and result.get("error"):
            raise CenmError("CENM chưa sẵn sàng hoặc đã hết phiên. Đăng nhập lại để tra cứu.")
        return result

    def command(self, method, path, data=None):
        return self.raw(method, "/session/"+self.session_id+path, data)

    def execute(self, script, *args):
        return self.command("POST", "/execute/sync", {"script": script, "args": list(args)})

    def click(self, element):
        if not isinstance(element, dict) or not element.get(ELEMENT_KEY):
            raise CenmError("Không xác định được nút đọc dữ liệu trên CENM.")
        self.command("POST", "/element/"+element[ELEMENT_KEY]+"/click", {})

    def close(self):
        if self.session_id:
            try:
                self.command("DELETE", "")
            except CenmError:
                pass
            self.session_id = None
        if self.process:
            try:
                self.process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.process.terminate()
                try:
                    self.process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    self.process.kill()
                    self.process.wait(timeout=3)
            self.process = None
        self.profile.cleanup()


class CenmSession:
    def __init__(self, project, data, driver=None, canceled=None):
        if driver is None:
            running = active_legacy_tools()
            if running:
                raise CenmError("Hãy dừng lượt đang chạy và đóng CENMAudit/CENMScan trước khi mở phiên tra cứu, để tránh ngắt phiên ký hoặc upload.")
        self.driver = driver or WebDriver(project, data)
        self.username = None
        self.authenticated = False
        self.canceled = canceled or threading.Event()
        self.lock = threading.Lock()
        self.last_rows = {}
        self.selected_dossier = None

    def _wait(self, callback, seconds=30):
        deadline = time.monotonic()+seconds
        while time.monotonic() < deadline:
            if self.canceled.is_set():
                raise CenmCanceled("Đã hủy tra cứu CENM.")
            result = callback()
            if result is not None and result is not False:
                return result
            time.sleep(.15)
        raise CenmError("CENM chưa trả dữ liệu sau thời gian chờ. Kiểm tra kết nối hoặc đăng nhập lại.")

    def _origin(self, expire=True):
        url = self.driver.command("GET", "/url")
        parsed = urlsplit(url)
        if parsed.scheme != "https" or parsed.hostname != "hcm.cenm.vn":
            raise CenmError("Trang tra cứu đã chuyển khỏi CENM. Đã dừng để bảo vệ phiên đăng nhập.")
        if parsed.path.lower().endswith("login.aspx"):
            if expire:
                self.authenticated = False
            raise CenmError("Phiên CENM đã hết hạn. Đăng nhập lại.")
        return parsed

    def login(self, username, password):
        if not username.strip() or not password:
            raise CenmError("Nhập tài khoản và mật khẩu CENM.")
        with self.lock:
            self.driver.command("POST", "/url", {"url": ORIGIN+"/login.aspx"})
            button = self._wait(lambda: self.driver.execute(dom.LOGIN, username.strip(), password))
            self.driver.click(button)
            def signed_in():
                url = self.driver.command("GET", "/url")
                parsed = urlsplit(url)
                if parsed.scheme != "https" or parsed.hostname != "hcm.cenm.vn":
                    raise CenmError("CENM chuyển sang địa chỉ không được hỗ trợ.")
                return self.driver.execute("return document.getElementById('barG_pcchs_hs_st');")
            self._wait(signed_in, seconds=20)
            self.username, self.authenticated = username.strip(), True
            return self.username

    def _dossier_window(self):
        handles = self.driver.command("GET", "/window/handles")
        menu = None
        for handle in handles:
            self.driver.command("POST", "/window", {"handle": handle})
            self.driver.command("POST", "/frame", {"id": None})
            try:
                parsed = self._origin(expire=False)
            except CenmError:
                continue
            if parsed.path.lower().endswith("/pcchs_hs.aspx"):
                self.driver.execute(dom.TRACK_REQUESTS)
                return
            if self.driver.execute("return document.getElementById('barG_pcchs_hs_st');"):
                menu = handle
        if menu is None:
            self.authenticated = False
            raise CenmError("Không tìm thấy cửa sổ CENM đã đăng nhập. Đăng nhập lại.")
        self.driver.command("POST", "/window", {"handle": menu})
        button = self.driver.execute("return document.getElementById('barG_pcchs_hs_st');")
        self.driver.click(button)
        def find():
            for handle in self.driver.command("GET", "/window/handles"):
                self.driver.command("POST", "/window", {"handle": handle})
                self.driver.command("POST", "/frame", {"id": None})
                try:
                    if self._origin(expire=False).path.lower().endswith("/pcchs_hs.aspx"):
                        return True
                except CenmError:
                    continue
            return False
        self._wait(find)
        self.driver.execute(dom.TRACK_REQUESTS)

    def _idle(self):
        self._wait(lambda: self.driver.execute(dom.IDLE))

    def _page(self, page):
        current = self.driver.execute(dom.LIST)
        if current and current["total"] == 0 and page == 1:
            return current
        if not current or page < 1 or page > current["total"]:
            raise CenmError("Trang hồ sơ CENM không hợp lệ.")
        while current["page"] != page:
            step = current["page"]+(1 if page > current["page"] else -1)
            previous = [r["id"] for r in current["rows"]]
            if not self.driver.execute(dom.PAGE, step):
                raise CenmError("Không tìm thấy điều khiển chuyển trang.")
            self._idle()
            current = self._wait(lambda: self.driver.execute(dom.LIST))
            if current["page"] != step or (previous and [r["id"] for r in current["rows"]] == previous):
                raise CenmError("Không xác nhận được dữ liệu trang kế tiếp; chưa công bố danh sách.")
        return current

    def lookup_date(self, selected_date, progress=None):
        day = date.fromisoformat(str(selected_date))
        with self.lock:
            if not self.authenticated:
                raise CenmError("Hãy đăng nhập bằng tài khoản CENM trước.")
            self._dossier_window()
            self.driver.execute(dom.SET_DATE, day.strftime("%d/%m/%Y"))
            self._idle()
            if self.driver.execute(dom.READ_DATE) != [day.strftime("%d/%m/%Y")]*2:
                raise CenmError("CENM chưa nhận đúng ngày tra cứu.")
            tab = self.driver.execute("return document.getElementById('ctl00_ContentPlaceHolder1_NPa_cc');")
            if tab:
                self.driver.click(tab)
                self._idle()
            state = self._wait(lambda: self.driver.execute(dom.LIST))
            if state["total"] > 5000:
                raise CenmError("Phạm vi có quá nhiều trang. Chọn đúng một ngày.")
            rows, seen = [], set()
            for page in range(1, max(1, state["total"])+1):
                state = self._page(page)
                if progress and progress(page, max(1, state["total"])) is False:
                    raise CenmCanceled("Đã hủy tra cứu.")
                for row in state["rows"]:
                    if row.get("date"):
                        try:
                            actual = datetime.strptime(row["date"].split()[0], "%d/%m/%Y").date()
                        except ValueError:
                            raise CenmError("Không đọc được ngày hồ sơ để đối chiếu.") from None
                        if actual != day:
                            raise CenmError("CENM trả hồ sơ ngoài ngày đã chọn; đã dừng danh sách để tránh nhầm.")
                    if row["id"] in seen:
                        continue
                    seen.add(row["id"])
                    rows.append(dict(row, date=day.isoformat(), page=page))
            self.last_rows = {r["id"]:r for r in rows}
            self.selected_dossier = None
            return rows

    def attachments(self, dossier_id):
        with self.lock:
            row = self.last_rows.get(str(dossier_id))
            if not row:
                raise CenmError("Hồ sơ không thuộc danh sách ngày vừa tra cứu.")
            self._origin()
            self._page(row["page"])
            self.driver.click(self.driver.execute(dom.SELECT_DOSSIER, row["id"]))
            self._idle()
            files = self._wait(lambda: self.driver.execute(dom.ATTACHMENTS, row["id"]))
            self.selected_dossier = row["id"]
            return files

    def download(self, dossier_id, attachment):
        with self.lock:
            if str(dossier_id) != self.selected_dossier:
                raise CenmError("Chọn lại hồ sơ trước khi mở PDF.")
            self._origin()
            self.driver.execute(dom.SELECT_ATTACHMENT, str(dossier_id), attachment)
            before = set(self.driver.downloads.iterdir())
            self.driver.click(self.driver.execute(dom.VIEW_BUTTON))
            def ready():
                candidates = [p for p in self.driver.downloads.iterdir() if p not in before and p.is_file() and not p.name.endswith((".crdownload", ".tmp"))]
                if len(candidates) > 1:
                    raise CenmError("CENM trả nhiều tệp; chưa chọn tự động để tránh mở nhầm.")
                return candidates[0] if candidates else None
            path = self._wait(ready, seconds=45)
            if path.stat().st_size > 100*1024**2:
                raise CenmError("PDF vượt 100 MB; chưa tải vào bộ nhớ.")
            result = path.read_bytes()
            # Chrome may keep its Windows file handle briefly after renaming the PDF.
            # Retry that exact temporary file; never sweep other downloads or originals.
            for _ in range(30):
                try:
                    path.unlink(missing_ok=True)
                    break
                except OSError:
                    if self.canceled.wait(.1):
                        raise CenmCanceled("Đã hủy tra cứu CENM.")
            if not result.lstrip().startswith(b"%PDF-"):
                raise CenmError("Tệp CENM trả về không phải PDF hợp lệ.")
            return result

    def close(self):
        self.canceled.set()
        self.authenticated = False
        self.driver.close()
