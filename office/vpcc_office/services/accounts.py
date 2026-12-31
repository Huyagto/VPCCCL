import hashlib
import hmac
import secrets
import sqlite3
from ..config import ROLES

class AccountService:
    @property
    def current(self):
        return self.db.execute("SELECT * FROM users WHERE id=? AND disabled=0", (self.current_id,)).fetchone()

    def require(self, *roles):
        user = self.current
        if not user or (roles and user["role"] not in roles):
            raise PermissionError("Tài khoản không có quyền thực hiện thao tác này.")
        return user

    def has_users(self):
        return bool(self.db.execute("SELECT 1 FROM users LIMIT 1").fetchone())

    @staticmethod
    def password_hash(password, salt):
        return hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, 260_000)

    def add_user(self, name, password, role):
        if self.has_users():
            self.require(ROLES[0])
        elif role != ROLES[0]:
            raise ValueError("Tài khoản đầu tiên phải là quản trị.")
        name = name.strip()
        if not 3 <= len(name) <= 60:
            raise ValueError("Tên tài khoản cần từ 3 đến 60 ký tự.")
        if len(password) < 6:
            raise ValueError("Mật khẩu cần ít nhất 6 ký tự.")
        if role not in ROLES:
            raise ValueError("Vai trò không hợp lệ.")
        salt = secrets.token_bytes(24)
        try:
            with self.db:
                cursor = self.db.execute("INSERT INTO users(name,salt,hash,role) VALUES(?,?,?,?)",
                                         (name, salt, self.password_hash(password, salt), role))
                self.catalog.event("user_created", details={"user_id": cursor.lastrowid, "role": role})
        except sqlite3.IntegrityError as exc:
            raise ValueError("Tên tài khoản đã tồn tại.") from exc

    def login(self, name, password):
        from .cenm_identity import clear_identity
        clear_identity(self)
        self.current_id = None
        row = self.db.execute("SELECT * FROM users WHERE name=? AND disabled=0", (name.strip(),)).fetchone()
        salt = row["salt"] if row else bytes(24)
        hashed = self.password_hash(password, salt)
        if row and hmac.compare_digest(row["hash"], hashed):
            self.current_id = row["id"]
            return True
        return False

    def users(self):
        self.require(ROLES[0])
        return self.db.execute("SELECT id,name,role,disabled FROM users ORDER BY id").fetchall()

    def toggle_user(self, user_id):
        self.require(ROLES[0])
        if user_id == self.current_id:
            raise ValueError("Không thể khóa tài khoản đang đăng nhập.")
        with self.db:
            self.db.execute("UPDATE users SET disabled=1-disabled WHERE id=?", (user_id,))
            self.catalog.event("user_access_toggled", details={"user_id": user_id})
