import asyncio
import base64
from contextlib import closing
import hashlib
import json
from pathlib import Path
import secrets
import sqlite3
import threading
import time
import uuid

from ..config import ROLES
from ..services.office import Office


class ServerConnection(sqlite3.Connection):
    def __enter__(self):
        if not hasattr(self, "contexts"):
            self.contexts = []
        name = "s" + uuid.uuid4().hex if self.in_transaction else None
        if name:
            self.execute("SAVEPOINT " + name)
        self.contexts.append(name)
        return self

    def __exit__(self, kind, value, trace):
        name = self.contexts.pop()
        if name:
            if kind:
                self.execute("ROLLBACK TO " + name)
            self.execute("RELEASE " + name)
        elif kind:
            self.rollback()
        else:
            self.commit()


class OfficeAPI:
    def __init__(self, root):
        self.root, self.lock, self.failures = Path(root).resolve(), threading.RLock(), {}
        with closing(self.open()) as office, office.db:
            office.db.execute("CREATE TABLE IF NOT EXISTS lan_sessions (digest TEXT PRIMARY KEY,user_id INTEGER REFERENCES users(id),expires REAL NOT NULL)")
            office.db.execute("CREATE TABLE IF NOT EXISTS lan_requests (id TEXT PRIMARY KEY,actor INTEGER,hash TEXT,result TEXT)")
            office.db.execute("CREATE TABLE IF NOT EXISTS lan_lease (id INTEGER PRIMARY KEY CHECK(id=1),owner INTEGER,secret TEXT,machine TEXT,started REAL)")
            office.db.execute("CREATE TABLE IF NOT EXISTS lan_audit (id INTEGER PRIMARY KEY,actor INTEGER REFERENCES users(id),machine TEXT NOT NULL,peer TEXT NOT NULL,action TEXT NOT NULL,created_at TEXT DEFAULT CURRENT_TIMESTAMP)")
            columns = {row[1] for row in office.db.execute("PRAGMA table_info(lan_sessions)")}
            if "machine" not in columns: office.db.execute("ALTER TABLE lan_sessions ADD COLUMN machine TEXT NOT NULL DEFAULT ''")
            if "peer" not in columns: office.db.execute("ALTER TABLE lan_sessions ADD COLUMN peer TEXT NOT NULL DEFAULT ''")

    def open(self):
        return Office(self.root, connection_factory=ServerConnection, reconcile=False)

    @staticmethod
    def describe(office, path):
        return dict(office.document_info(path))

    def path(self, office, identity, trash=False):
        row = office.db.execute("SELECT * FROM documents WHERE id=? AND state=?", (identity, "trash" if trash else "active")).fetchone()
        if not row:
            raise ValueError("Tài liệu đã chuyển trạng thái. Hãy làm mới danh sách.")
        path = office.root / row["relative_path"]
        if path.is_symlink() or path.resolve().parent not in {office.trash, office.documents} or not path.is_file():
            raise ValueError("PDF không có trong kho chung.")
        office.document_info(path)
        return path

    @staticmethod
    def content(args):
        content = base64.b64decode(args["content"], validate=True)
        if len(content) > 100*1024**2:
            raise ValueError("PDF vượt 100 MB.")
        return content

    def operation(self, o, op, a):
        if op == "usage_history":
            o.require(ROLES[0])
            return [dict(row) for row in o.db.execute("SELECT a.*,u.name AS actor_name FROM lan_audit a LEFT JOIN users u ON u.id=a.actor ORDER BY a.id DESC LIMIT 500")]
        if op == "me":
            user = o.require()
            return {key: user[key] for key in ("id", "name", "role", "disabled")}
        if op == "users":
            return [dict(r) for r in o.users()]
        if op == "add_user":
            o.require(ROLES[0]); o.add_user(a["name"], a["password"], a["role"])
            return True
        if op == "toggle_user":
            o.toggle_user(a["user_id"]); return True
        if op == "preference":
            return o.preference(a["key"], a.get("default"))
        if op == "set_preference":
            o.set_preference(a["key"], a["value"]); return True
        if op in {"files", "trash_files"}:
            return [self.describe(o, p) for p in (o.files() if op == "files" else o.trashed_files())]
        if op in {"info", "download", "history", "event"}:
            path = self.path(o, a["id"])
            if op == "info": return self.describe(o, path)
            if op == "download": return {"document": self.describe(o, path), "content": base64.b64encode(path.read_bytes()).decode()}
            if op == "history": return [dict(r) for r in o.document_history(path)]
            if a["action"] == "print": o.record_print(path, bool(a.get("hidden_signatures")))
            elif a["action"] == "export": o.catalog.event("export", o.document_info(path)["id"])
            else: raise ValueError("Thao tác không hợp lệ.")
            return True
        if op == "upload":
            o.require(*ROLES[:2])
            name = str(a["name"]).replace("\\", "/").rsplit("/", 1)[-1]
            if not name.lower().endswith(".pdf"): raise ValueError("Chỉ nhập PDF.")
            folder = o.root / "incoming"; folder.mkdir(exist_ok=True)
            path = folder / (uuid.uuid4().hex + ".pdf")
            try:
                path.write_bytes(self.content(a)); target = o.import_pdf(path)
                o.db.execute("UPDATE documents SET display_name=? WHERE id=?", (name, o.document_info(target)["id"]))
                return self.describe(o, target)
            finally:
                path.unlink(missing_ok=True)
        if op == "save":
            o.require(*ROLES[:2])
            draft = o.new_draft(self.path(o, a["id"]))
            if draft.original_hash != a["original_hash"]: raise ValueError("Nguồn đã đổi. Bản nháp vẫn được giữ; chưa lưu bản mới.")
            from ..services.drafts import Snapshot
            draft.snapshots.append(Snapshot(self.content(a), "shared-edit")); draft.position = 1
            return self.describe(o, o.save_draft(draft))
        if op in {"trash", "restore"}:
            path = self.path(o, a["id"], trash=op == "restore")
            o.require(*ROLES[:2])
            o.db.execute("UPDATE documents SET state=?,updated_at=CURRENT_TIMESTAMP WHERE id=?", ("active" if op == "restore" else "trash", a["id"]))
            o.catalog.event(op, a["id"])
            return self.describe(o, path)
        if op in {"cache_day", "cenm_pdf"}:
            from types import SimpleNamespace
            o.cenm_session = SimpleNamespace(authenticated=True, username=o.require()["name"], close=lambda: None)
            if op == "cache_day": o.cache_cenm_day(a["day"], a["rows"]); return True
            return self.describe(o, o.receive_cenm_pdf(a["dossier_id"], a["attachment"], self.content(a)))
        if op == "cached_day":
            rows, stamp = o.cached_cenm_day(a["day"], a.get("query", "")); return {"rows": rows, "stamp": stamp}
        if op == "cached_attachments":
            return [{"id": r["id"], "name": r["name"], "type": r["type"], "document_id": o.document_info(r["cached_path"])["id"]} for r in o.cached_cenm_attachments(a["dossier_id"])]
        if op == "lease_acquire":
            o.require()
            if o.db.execute("SELECT 1 FROM lan_lease").fetchone(): raise ValueError("CENM đang dùng trên máy khác. Đóng phiên đó trước; khóa không tự hết hạn khi mất mạng.")
            secret = secrets.token_urlsafe(32)
            o.db.execute("INSERT INTO lan_lease VALUES(1,?,?,?,?)", (o.current_id, secret, str(a["machine"])[:100], time.time()))
            return secret
        if op == "lease_release":
            o.db.execute("DELETE FROM lan_lease WHERE owner=? AND secret=?", (o.current_id, a["secret"])); return True
        raise ValueError("Chức năng kho chung không hợp lệ.")

    def dispatch(self, route, body, token="", peer=""):
        with self.lock, closing(self.open()) as o:
            if route == "/v1/login":
                now, key = time.time(), (peer, str(body.get("name", "")).casefold())
                failed = [t for t in self.failures.get(key, []) if now-t < 300]
                if len(failed) >= 10: raise PermissionError("Đăng nhập sai nhiều lần. Chờ 5 phút.")
                if not o.login(str(body.get("name", "")), str(body.get("password", ""))):
                    self.failures[key] = failed + [now]; raise PermissionError("Sai tài khoản, mật khẩu hoặc tài khoản bị khóa.")
                self.failures.pop(key, None)
                token = secrets.token_urlsafe(32)
                with o.db:
                    o.db.execute("DELETE FROM lan_sessions WHERE expires<?", (now,))
                    machine = str(body.get("machine", ""))[:100].replace('\n', ' ').replace('\r', ' ')
                    o.db.execute("INSERT INTO lan_sessions(digest,user_id,expires,machine,peer) VALUES(?,?,?,?,?)", (hashlib.sha256(token.encode()).hexdigest(), o.current_id, now+8*3600, machine, peer))
                    o.db.execute("INSERT INTO lan_audit(actor,machine,peer,action) VALUES(?,?,?,'login')", (o.current_id,machine,peer))
                return {"token": token, "user": self.operation(o, "me", {})}
            digest = hashlib.sha256(token.encode()).hexdigest()
            session = o.db.execute("SELECT user_id,machine,peer FROM lan_sessions WHERE digest=? AND expires>?", (digest, time.time())).fetchone()
            if not session: raise PermissionError("Phiên kho chung hết hạn. Đăng nhập lại.")
            o.current_id = session[0]; o.require()
            o.catalog.client_context = {"machine": session["machine"], "peer": peer}
            if route == "/v1/logout":
                with o.db:
                    o.db.execute("DELETE FROM lan_sessions WHERE digest=?", (digest,))
                    o.db.execute("INSERT INTO lan_audit(actor,machine,peer,action) VALUES(?,?,?,'logout')", (o.current_id,session['machine'],peer))
                return True
            if route != "/v1/call": raise ValueError("Địa chỉ dịch vụ không hợp lệ.")
            op, args = body.get("operation"), body.get("args", {})
            if not isinstance(args, dict): raise ValueError("Yêu cầu không hợp lệ.")
            writes = {"add_user", "toggle_user", "set_preference", "upload", "save", "trash", "restore", "event", "cache_day", "cenm_pdf", "lease_acquire", "lease_release"}
            if op not in writes: return self.operation(o, op, args)
            identity = str(uuid.UUID(body["request_id"]))
            digest = hashlib.sha256(json.dumps([op, args], sort_keys=True).encode()).hexdigest()
            previous = o.db.execute("SELECT * FROM lan_requests WHERE id=?", (identity,)).fetchone()
            if previous:
                if previous["actor"] != o.current_id or previous["hash"] != digest: raise ValueError("Mã yêu cầu đã dùng cho nội dung khác.")
                return json.loads(previous["result"])
            o.db.execute("BEGIN IMMEDIATE")
            try:
                result = self.operation(o, op, args)
                o.db.execute("INSERT INTO lan_audit(actor,machine,peer,action) VALUES(?,?,?,?)", (o.current_id,session['machine'],peer,op))
                o.db.execute("INSERT INTO lan_requests VALUES(?,?,?,?)", (identity, o.current_id, digest, json.dumps(result)))
                o.db.commit(); return result
            except Exception:
                o.db.rollback(); raise

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http": return
        status = 200
        try:
            if scope["method"] != "POST": raise ValueError("Chỉ nhận POST.")
            body = bytearray()
            while True:
                message = await receive()
                if message["type"] == "http.disconnect": return
                body.extend(message.get("body", b""))
                if len(body) > 140*1024**2: raise ValueError("Yêu cầu quá lớn.")
                if not message.get("more_body"): break
            authorization = dict(scope.get("headers", [])).get(b"authorization", b"").decode("ascii", "ignore")
            token = authorization[7:] if authorization.startswith("Bearer ") else ""
            result = await asyncio.to_thread(self.dispatch, scope["path"], json.loads(body), token, str(scope.get("client", ("",))[0]))
            response = {"result": result}
        except PermissionError as exc: status, response = 403, {"error": str(exc)}
        except ValueError as exc: status, response = 400, {"error": str(exc)}
        except Exception: status, response = 500, {"error": "Máy dữ liệu chưa xử lý được yêu cầu. Chưa chuyển sang lưu cục bộ."}
        await send({"type": "http.response.start", "status": status, "headers": [(b"content-type", b"application/json; charset=utf-8"), (b"cache-control", b"no-store")]})
        await send({"type": "http.response.body", "body": json.dumps(response, ensure_ascii=False).encode()})
