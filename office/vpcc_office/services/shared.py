"""LAN Office facade. Local PDFs are caches; only the server publishes changes."""
import base64
import hashlib
import json
import os
from pathlib import Path
import shutil
import socket
import ssl
import uuid
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, HTTPSHandler, HTTPRedirectHandler

from ..config import ROLES
from .documents import DocumentService
from .drafts import DraftSession


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class SharedOffice:
    shared = True
    reader = staticmethod(DocumentService.reader)
    parse_pages = staticmethod(DocumentService.parse_pages)
    parse_page_order = staticmethod(DocumentService.parse_page_order)

    def __init__(self, root, configuration):
        self.root = Path(root).resolve()
        self.cenm_shared_root = Path(configuration["cenm_share"]) if configuration.get("cenm_share") else (Path(configuration["folder"]) / "VPCCOffice-cenm" if configuration.get("folder") else None)
        self.server_host = configuration.get("host_name", "")
        self.url = configuration["url"].rstrip("/")
        address = urlsplit(self.url)
        if address.scheme != "https" or not address.hostname or address.username or address.password or address.path or address.query or address.fragment:
            raise ValueError("Kho chung cần địa chỉ HTTPS không chứa mật khẩu.")
        context = ssl.create_default_context(cadata=configuration["ca_pem"])
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        self.opener = build_opener(NoRedirect(), HTTPSHandler(context=context))
        self.token, self._user, self.current_id = None, None, None
        self.cenm_session, self._lease, self._module_started = None, None, False
        self._entries, self._pending = {}, {}
        self.cache = self.root / "shared-cache" / hashlib.sha256(self.url.encode()).hexdigest()[:16]
        self.documents, self.trash = self.cache / "signed-out", self.cache / "signed-out-trash"

    def request(self, route, body):
        headers = {"Content-Type": "application/json"}
        if self.token: headers["Authorization"] = "Bearer " + self.token
        try:
            request = Request(self.url + route, json.dumps(body).encode(), headers)
            with self.opener.open(request, timeout=30) as response:
                return json.load(response)["result"]
        except HTTPError as exc:
            try:
                try: message = json.loads(exc.read(4096))["error"]
                except Exception: message = "Máy dữ liệu chung từ chối yêu cầu."
            finally: exc.close()
            if exc.code == 403: raise PermissionError(message) from None
            raise ValueError(message) from None
        except (URLError, TimeoutError, OSError):
            raise ConnectionError("Không kết nối được kho chung hoặc chứng thư không đúng. Chưa lưu lên máy dữ liệu; bản nháp vẫn được giữ.") from None

    def call(self, operation, **args):
        key = hashlib.sha256(json.dumps([operation, args], sort_keys=True).encode()).hexdigest()
        # Keep save identities across a lost reply, a failed cache download and restarts.
        saved = self.cache / str(self.current_id) / "requests" / (key + ".json")
        if operation == "save":
            saved.parent.mkdir(parents=True, exist_ok=True)
            if saved.exists(): identity = json.loads(saved.read_text())["id"]
            else:
                identity = str(uuid.uuid4())
                saved.write_text(json.dumps({"id": identity}))
        else:
            identity = self._pending.setdefault(key, str(uuid.uuid4()))
        body = {"operation": operation, "args": args, "request_id": identity}
        try:
            result = self.request("/v1/call", body)
        except ConnectionError:
            result = self.request("/v1/call", body)
        self._pending.pop(key, None)
        return result

    @property
    def current(self): return self._user

    def require(self, *roles):
        if not self._user or (roles and self._user["role"] not in roles): raise PermissionError("Tài khoản không có quyền thực hiện thao tác này.")
        return self._user

    def has_users(self): return True

    def login(self, name, password):
        from .cenm_identity import clear_identity
        clear_identity(self)
        if self.token: self.logout()
        try: result = self.request("/v1/login", {"name": name, "password": password, "machine": socket.gethostname()})
        except PermissionError: return False
        self.token, self._user = result["token"], result["user"]
        self.current_id = self._user["id"]
        self.documents, self.trash = self.cache / str(self.current_id) / "documents", self.cache / str(self.current_id) / "trash"
        self.documents.mkdir(parents=True, exist_ok=True); self.trash.mkdir(parents=True, exist_ok=True)
        return True

    def users(self): return self.call("users")
    def usage_history(self): return self.call("usage_history")
    def add_user(self, name, password, role): return self.call("add_user", name=name, password=password, role=role)
    def toggle_user(self, user_id): return self.call("toggle_user", user_id=user_id)
    def preference(self, key, default=None): return self.call("preference", key=key, default=default)
    def set_preference(self, key, value): return self.call("set_preference", key=key, value=value)

    def _path(self, entry):
        folder = self.trash if entry["state"] == "trash" else self.documents
        path = folder / (str(uuid.UUID(entry["id"])) + ".pdf")
        self._entries[path] = entry
        return path

    def _download(self, entry):
        path = self._path(entry)
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != entry["sha256"]:
            result = self.call("download", id=entry["id"])
            content = base64.b64decode(result["content"], validate=True)
            if hashlib.sha256(content).hexdigest() != result["document"]["sha256"]: raise ValueError("PDF tải về không khớp kho chung.")
            temporary = path.with_suffix(".tmp"); temporary.write_bytes(content); os.replace(temporary, path)
            self._entries[path] = result["document"]
        return path

    def files(self): return [self._path(e) for e in self.call("files")]
    def document_info(self, path):
        self.require()
        try: return self._entries[Path(path).resolve()]
        except KeyError: raise ValueError("PDF không thuộc phiên kho chung.") from None
    def document(self, path): return self._download(self.call("info", id=self.document_info(path)["id"]))
    def new_draft(self, path): return DraftSession(self.document(path))
    def save_draft(self, draft):
        self.require(*ROLES[:2])
        if not draft.dirty: raise ValueError("Chưa có thay đổi để lưu.")
        return self._download(self.call("save", id=self.document_info(draft.source)["id"], original_hash=draft.original_hash, content=base64.b64encode(draft.content).decode()))
    def import_pdf(self, path):
        self.require(*ROLES[:2]); path = Path(path); self.reader(path)
        if path.stat().st_size > 100*1024**2: raise ValueError("PDF vượt 100 MB.")
        return self._download(self.call("upload", name=path.name, content=base64.b64encode(path.read_bytes()).decode()))
    def reconcile_documents(self): self._user = self.call("me")
    def document_history(self, path): return self.call("history", id=self.document_info(path)["id"])
    def record_print(self, path, hidden_signatures): return self.call("event", id=self.document_info(path)["id"], action="print", hidden_signatures=hidden_signatures)
    def export_pdf(self, path, destination):
        path, destination = self.document(path), Path(destination).resolve()
        if destination.suffix.lower() != ".pdf" or destination.parent in {self.documents, self.trash}: raise ValueError("Chọn nơi lưu PDF ngoài bộ đệm.")
        shutil.copyfile(path, destination); self.call("event", id=self.document_info(path)["id"], action="export"); return destination
    def remove(self, path): return self._path(self.call("trash", id=self.document_info(path)["id"]))
    def trashed_files(self): return [self._path(e) for e in self.call("trash_files")]
    def restore(self, path): return self._download(self.call("restore", id=self.document_info(path)["id"]))

    def accept_cenm_login(self, session, password):
        self.require()
        if not session.authenticated or session.username.casefold() != self._user["name"].casefold(): raise PermissionError("Cần xác thực đúng tài khoản CENM.")
        self.cenm_session = session
        from .cenm_identity import remember_identity
        remember_identity(self, session, password)
    def cache_cenm_day(self, selected_date, rows): return self.call("cache_day", day=str(selected_date), rows=rows)
    def cached_cenm_day(self, selected_date, query=""):
        result = self.call("cached_day", day=str(selected_date), query=query); return result["rows"], result["stamp"]
    def receive_cenm_pdf(self, dossier_id, attachment, content): return self._download(self.call("cenm_pdf", dossier_id=dossier_id, attachment=attachment, content=base64.b64encode(content).decode()))
    def cached_cenm_attachments(self, dossier_id):
        entries = {e["id"]: e for e in self.call("files")}
        return [{"id": r["id"], "name": r["name"], "type": r["type"], "cached_path": self._download(entries[r["document_id"]])} for r in self.call("cached_attachments", dossier_id=dossier_id) if r["document_id"] in entries]
    def acquire_cenm(self):
        if not self._lease: self._lease = self.call("lease_acquire", machine=socket.gethostname())
    def release_cenm(self):
        if self._lease:
            self.call("lease_release", secret=self._lease); self._lease = None
    def launch_cenm(self, root, prefix, parent_handle=None):
        if prefix not in {"CENMScan-v", "CENMAudit-v"} or not parent_handle:
            raise ValueError("Mở mô-đun CENM trong thẻ Office hợp lệ.")
        if os.name == "nt" and self.server_host and self.server_host.casefold() != socket.gethostname().casefold():
            import ctypes
            if not self.cenm_shared_root or ctypes.windll.kernel32.GetDriveTypeW(str(self.cenm_shared_root.resolve().anchor)) != 4:
                raise ValueError("Cần thư mục CENM dùng chung qua UNC/ổ mạng; không tạo nhật ký ký riêng trên máy này.")
        self.require(*ROLES[:2]); self.acquire_cenm()
        try:
            if self.cenm_session: self.cenm_session.close(); self.cenm_session = None
            self.cenm_modules.identity = getattr(self, 'cenm_identity', None)
            process = self.cenm_modules.launch("scan" if prefix == "CENMScan-v" else "audit", parent_handle)
            self._module_started = True; return process
        except Exception:
            self.release_cenm(); raise
    def module_idle(self):
        if self._module_started and not self.cenm_modules.active:
            self._module_started = False; self.release_cenm()
    def logout(self):
        from .cenm_identity import clear_identity
        clear_identity(self)
        if self.cenm_session: self.cenm_session.close(); self.cenm_session = None
        self.release_cenm()
        if self.token:
            try: self.request("/v1/logout", {})
            finally:
                self.token, self._user, self.current_id = None, None, None
                self._entries.clear()
                self._pending.clear()
    def close(self): self.logout()
