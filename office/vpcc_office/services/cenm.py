from pathlib import Path
import hashlib
import os
from io import BytesIO
import re
import secrets
from ..config import ROLES
from ..integrations.cenm import matches_dossier

class CenmService:
    def accept_cenm_login(self, session, password):
        if not session.authenticated or not session.username:
            raise ValueError("Chưa xác thực tài khoản với CENM.")
        username = session.username.strip()
        row = self.db.execute("SELECT * FROM users WHERE name=?", (username,)).fetchone()
        if row and row["disabled"]:
            raise PermissionError("Tài khoản này đã bị quản trị khóa trên máy.")
        salt = secrets.token_bytes(24)
        hashed = self.password_hash(password, salt)
        with self.db:
            if row:
                user_id = row["id"]
                self.db.execute("UPDATE users SET salt=?,hash=? WHERE id=?", (salt, hashed, user_id))
            else:
                role = ROLES[1] if self.has_users() else ROLES[0]
                cursor = self.db.execute("INSERT INTO users(name,salt,hash,role) VALUES(?,?,?,?)", (username,salt,hashed,role))
                user_id = cursor.lastrowid
            self.db.execute("""INSERT INTO cenm_accounts(user_id,username) VALUES(?,?)
                ON CONFLICT(user_id) DO UPDATE SET username=excluded.username,verified_at=CURRENT_TIMESTAMP""", (user_id, username))
        self.current_id = user_id
        if self.cenm_session and self.cenm_session is not session:
            self.cenm_session.close()
        self.cenm_session = session
        from .cenm_identity import remember_identity
        remember_identity(self, session, password)

    def cache_cenm_day(self, selected_date, rows):
        self.require()
        session = self.cenm_session
        if not session or not session.authenticated or session.username.casefold() != self.current["name"].casefold():
            raise PermissionError("Cần phiên CENM đã xác thực của đúng tài khoản.")
        from datetime import date
        day = date.fromisoformat(str(selected_date)).isoformat()
        for row in rows:
            if row["date"] != day:
                raise ValueError("Không lưu hồ sơ ngoài ngày đã chọn.")
        with self.db:
            self.db.execute("DELETE FROM cenm_dossiers WHERE user_id=? AND day=?", (self.current_id,day))
            self.db.executemany("""INSERT INTO cenm_dossiers(user_id,remote_id,day,scc,name,dossier_number,search_text,page)
                VALUES(?,?,?,?,?,?,?,?)""", [(self.current_id, r["id"], day, r.get("scc",""), r.get("name",""),
                    r.get("number",""), r.get("search_text",""), r["page"]) for r in rows])
            self.db.execute("""INSERT INTO cenm_lookup_days(user_id,day) VALUES(?,?)
                ON CONFLICT(user_id,day) DO UPDATE SET fetched_at=CURRENT_TIMESTAMP""", (self.current_id,day))

    def cached_cenm_day(self, selected_date, query=""):
        self.require()
        from datetime import date
        day = date.fromisoformat(str(selected_date)).isoformat()
        rows = self.db.execute("SELECT * FROM cenm_dossiers WHERE user_id=? AND day=? ORDER BY page,remote_id", (self.current_id,day)).fetchall()
        results = [{"id":r["remote_id"],"date":r["day"],"scc":r["scc"],"name":r["name"],
                    "number":r["dossier_number"],"page":r["page"],"search_text":r["search_text"]} for r in rows]
        stamp = self.db.execute("SELECT fetched_at FROM cenm_lookup_days WHERE user_id=? AND day=?", (self.current_id,day)).fetchone()
        return [r for r in results if matches_dossier(r, query)], stamp[0] if stamp else None

    def receive_cenm_pdf(self, dossier_id, attachment, content):
        self.require()
        if (not self.cenm_session or not self.cenm_session.authenticated or
                self.cenm_session.username.casefold() != self.current["name"].casefold()):
            raise PermissionError("Cần đăng nhập CENM để nhận PDF.")
        from pypdf import PdfReader
        reader = PdfReader(BytesIO(content))
        if reader.is_encrypted or not len(reader.pages):
            raise ValueError("PDF CENM trả về không đọc được.")
        digest = hashlib.sha256(content).hexdigest()
        cache = self.db.execute("""SELECT d.relative_path,d.state,c.sha256 FROM cenm_pdf_cache c
            JOIN documents d ON d.id=c.document_id WHERE c.user_id=? AND c.dossier_id=? AND c.attachment_id=?""",
            (self.current_id,str(dossier_id),str(attachment["id"]))).fetchone()
        if cache and cache["sha256"] == digest and cache["state"] == "active":
            path = self.root/cache["relative_path"]
            if path.is_file() and hashlib.sha256(path.read_bytes()).hexdigest() == digest:
                return path
        filename = re.sub(r'[<>:"/\\|?*\x00-\x1f]', '_', attachment["name"])[-150:]
        if not filename.lower().endswith(".pdf"):
            filename += ".pdf"
        # Opening a remote PDF caches its original once; edits remain memory-only drafts.
        target = self.destination("cenm_"+Path(filename).stem)
        temporary = target.with_suffix(".tmp")
        try:
            temporary.write_bytes(content)
            os.replace(temporary, target)
            self._register_created(target, action="cenm_download", display_name=filename, owner_id=self.current_id)
        finally:
            temporary.unlink(missing_ok=True)
        entry = self.catalog.find(target)
        with self.db:
            self.db.execute("""INSERT INTO cenm_pdf_cache(user_id,dossier_id,attachment_id,document_id,sha256,filename)
                VALUES(?,?,?,?,?,?) ON CONFLICT(user_id,dossier_id,attachment_id) DO UPDATE SET
                document_id=excluded.document_id,sha256=excluded.sha256,filename=excluded.filename""",
                (self.current_id,str(dossier_id),str(attachment["id"]),entry["id"],digest,filename))
        return target

    def cached_cenm_attachments(self, dossier_id):
        self.require()
        rows = self.db.execute("""SELECT c.attachment_id,c.filename,d.relative_path FROM cenm_pdf_cache c
            JOIN documents d ON d.id=c.document_id WHERE c.user_id=? AND c.dossier_id=? AND d.state='active'""",
            (self.current_id,str(dossier_id))).fetchall()
        return [{"id":row["attachment_id"],"name":row["filename"],"type":"PDF", "cached_path":self.root/row["relative_path"]}
                for row in rows if (self.root/row["relative_path"]).is_file()]

    def launch_cenm(self, root, prefix, parent_handle=None):
        self.require(*ROLES[:2])
        from ..integrations.modules import CenmModules
        modes = {"CENMScan-v": "scan", "CENMAudit-v": "audit"}
        if prefix not in modes or not parent_handle:
            raise ValueError("Hãy mở Scan/Ký số trong thẻ VPCC Office.")
        if not getattr(self, "cenm_modules", None):
            self.cenm_modules = CenmModules(self.root, root)
        self.cenm_modules.identity = getattr(self, "cenm_identity", None)
        if self.cenm_session:
            self.cenm_session.close()
            self.cenm_session = None
        with self.db:
            cursor = self.db.execute("INSERT INTO tool_runs(actor_id,tool,state) VALUES(?,?,'starting')",
                                     (self.current_id, prefix.removesuffix('-v')))
            run_id = cursor.lastrowid
        try:
            process = self.cenm_modules.launch(modes[prefix], parent_handle)
        except Exception:
            with self.db:
                self.db.execute("UPDATE tool_runs SET state='failed' WHERE id=?", (run_id,))
            raise
        with self.db:
            self.db.execute("UPDATE tool_runs SET state='launched',process_id=? WHERE id=?", (process.pid, run_id))
            self.catalog.event("cenm_launched", details={"run_id": run_id, "tool": modes[prefix], "host": "office"})
        return process
