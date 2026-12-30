"""User-selected storage locations. Paths are chosen at runtime, never baked into a build."""
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import uuid

from ..config import PROJECT_ROOT, data_directory


class StorageSettings:
    def __init__(self, app_folder=PROJECT_ROOT, profile=None):
        self.app_folder = Path(app_folder).resolve()
        self.profile = Path(profile or data_directory()).resolve()
        identity = hashlib.sha256(str(self.app_folder).casefold().encode()).hexdigest()[:20]
        self.settings_file = self.profile / "storage-locations" / (identity + ".json")
        self.portable_file = self.app_folder / "office-storage.json"

    def load(self):
        for path in (self.settings_file, self.portable_file):
            if path.is_file():
                return json.loads(path.read_text(encoding="utf-8-sig"))
        connection = self.app_folder / "office-connection.json"
        if connection.is_file():
            return {"mode": "shared", "connection": str(connection)}
        return None

    def resolve(self, settings):
        mode = settings.get("mode")
        if mode in {"shared", "host"}:
            connection = Path(settings["connection"]).resolve()
            options = json.loads(connection.read_text(encoding="utf-8-sig"))
            options["folder"] = str(connection.parent)
            return {"mode": mode, "root": self.profile, "connection": options, "connection_file": connection,
                    "host_folder": Path(settings["host_folder"]).resolve() if mode == "host" else None}
        if mode == "existing": root = self.profile
        elif mode == "portable": root = self.app_folder / "VPCCOffice-data"
        elif mode == "folder": root = Path(settings["path"]).resolve()
        else: raise ValueError("Chế độ lưu dữ liệu không hợp lệ.")
        validate_local(root)
        if settings.get("store_id"):
            marker = root / "office-store.json"
            if not marker.is_file() or not (root / "office.sqlite3").is_file() or json.loads(marker.read_text())["id"] != settings["store_id"]:
                raise ValueError("Không tìm thấy đúng kho dữ liệu đã chọn. Kết nối lại ổ đĩa hoặc chọn lại kho; app chưa tạo kho trống thay thế.")
        return {"mode": mode, "root": root, "connection": None, "host_folder": None}

    def save(self, settings):
        self.resolve(settings)
        self.settings_file.parent.mkdir(parents=True, exist_ok=True)
        if settings["mode"] == "portable":
            atomic_json(self.portable_file, settings)
        atomic_json(self.settings_file, settings)


def atomic_json(path, value):
    path = Path(path)
    descriptor, filename = tempfile.mkstemp(prefix=".office-setting-", suffix=".tmp", dir=path.parent)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            json.dump(value, stream, ensure_ascii=False, indent=2)
            stream.flush(); os.fsync(stream.fileno())
        os.replace(filename, path)
    finally:
        Path(filename).unlink(missing_ok=True)


def validate_local(root):
    from ..server.setup import local_directory
    root = local_directory(root)
    database = root / "office.sqlite3"
    if (root / "tls/server.key").exists():
        raise ValueError("Đây là kho máy chủ LAN. Chọn Kết nối kho chung, không mở database trực tiếp.")
    if database.is_file():
        if database.is_symlink(): raise ValueError("Database là liên kết tệp; hãy chọn thư mục gốc của kho.")
        with closing(sqlite3.connect(database.as_uri() + "?mode=ro", uri=True)) as connection:
            if connection.execute("SELECT 1 FROM sqlite_master WHERE name='lan_sessions'").fetchone():
                raise ValueError("Đây là kho do dịch vụ LAN quản lý. Chọn Kết nối kho chung thay vì mở database trực tiếp.")
    return root


def copy_local(source, destination, legacy_root=None):
    """Copy and verify; never move/delete the old store or merge over another dataset."""
    from PySide6.QtCore import QLockFile
    source, destination = validate_local(Path(source).resolve()), validate_local(Path(destination).resolve())
    if source == destination: return
    if not (source / "office.sqlite3").is_file(): raise ValueError("Không tìm thấy database nguồn.")
    if destination.exists() and any(destination.iterdir()): raise ValueError("Thư mục đích đã có dữ liệu. Chọn kho có sẵn hoặc một thư mục trống.")
    locks = [QLockFile(str(source / name)) for name in ("office.lock", "server.lock")]
    for lock in locks:
        lock.setStaleLockTime(0)
        if not lock.tryLock(0):
            for item in locks: item.unlock()
            raise ValueError("Kho nguồn đang được dùng. Đóng phiên Office trước khi sao chép.")
    destination.parent.mkdir(parents=True, exist_ok=True)
    stage = destination.parent / (".office-prepare-local-" + uuid.uuid4().hex)
    stage.mkdir()
    try:
        with closing(sqlite3.connect(source / "office.sqlite3")) as original, closing(sqlite3.connect(stage / "office.sqlite3")) as target:
            original.backup(target)
            if target.execute("PRAGMA quick_check").fetchone()[0] != "ok": raise ValueError("Bản sao SQLite không hợp lệ.")
        for name in ("documents", "trash", "backups", "cenm"):
            folder = source / name
            if not folder.is_dir(): continue
            for path in folder.rglob("*"):
                if path.is_symlink() or path.is_junction(): raise ValueError("Kho nguồn chứa liên kết ngoài; cần kiểm tra trước khi sao chép.")
            shutil.copytree(folder, stage / name)
            for path in folder.rglob("*"):
                if path.is_file() and hashlib.sha256(path.read_bytes()).digest() != hashlib.sha256((stage / name / path.relative_to(folder)).read_bytes()).digest():
                    raise ValueError("Tệp sao chép không khớp. Dữ liệu gốc vẫn được giữ.")
        if legacy_root and not (stage / "cenm").exists():
            legacy = Path(legacy_root).resolve()
            from ..integrations.cenm import active_legacy_tools
            names = {"CENMAudit": ("BaoCao", "progress", "signing-journal", "imports", "DocTruoc"),
                     "CENMScan-backup": ("history", "scan-progress", "queue-state")}
            if any((legacy / name).is_dir() for name in names) and active_legacy_tools():
                raise ValueError("Đóng các phiên CENM trước khi sao chép tiến độ và nhật ký.")
            for tool, directories in names.items():
                for name in directories:
                    folder = legacy / tool / name
                    if not folder.is_dir(): continue
                    for path in folder.rglob("*"):
                        if path.is_symlink() or path.is_junction(): raise ValueError("Lịch sử chứa liên kết ngoài.")
                    target = stage / "cenm" / tool / name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copytree(folder, target)
                    for path in folder.rglob("*"):
                        if path.is_file() and hashlib.sha256(path.read_bytes()).digest() != hashlib.sha256((target / path.relative_to(folder)).read_bytes()).digest():
                            raise ValueError("Bản sao lịch sử CENM không khớp.")
        if destination.exists(): destination.rmdir()  # only the explicitly selected, empty destination
        stage.rename(destination)
    finally:
        for lock in locks: lock.unlock()


def initialize_local(manager, settings, *, source=None, legacy_root=None):
    resolved = manager.resolve(settings)
    root = resolved["root"]
    if source and Path(source).resolve() != root and not (root / "office.sqlite3").exists():
        copy_local(source, root, legacy_root)
    from PySide6.QtCore import QLockFile
    root.mkdir(parents=True, exist_ok=True)
    lock = QLockFile(str(root / "office.lock")); lock.setStaleLockTime(0)
    if not lock.tryLock(0): raise ValueError("Kho đã có phiên Office đang mở. Đóng phiên đó trước khi thiết lập.")
    try:
        from .office import Office
        with closing(Office(root)):
            pass
        marker = root / "office-store.json"
        if marker.is_file(): identity = json.loads(marker.read_text())["id"]
        else:
            identity = str(uuid.uuid4()); atomic_json(marker, {"id": identity})
    finally:
        lock.unlock()
    settings = {**settings, "store_id": identity}
    manager.save(settings)
    return settings


def initialize_host(manager, folder, *, source=None, name="", password="", share_path=None):
    from ..server.setup import local_directory, prepare
    folder = local_directory(folder)
    connection = folder / "office-connection.json"
    if not connection.is_file():
        folder.mkdir(parents=True, exist_ok=True)
        legacy = manager.app_folder.parent if manager.app_folder.name.casefold() == "dist" else manager.app_folder
        if source:
            prepare(folder, source, legacy_root=legacy, share_path=share_path)
        else:
            from .office import Office
            manager.profile.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(prefix="office-bootstrap-", dir=manager.profile) as temporary:
                with closing(Office(Path(temporary))) as office:
                    office.add_user(name, password, "Quản trị")
                prepare(folder, temporary, legacy_root=legacy, share_path=share_path)
    settings = {"mode": "host", "host_folder": str(folder), "connection": str(connection)}
    resolved = manager.resolve(settings)
    ensure_host(resolved, manager.profile)
    manager.save(settings)
    return settings


def ensure_host(settings, cache):
    """Start the same Office EXE in data-service mode if its TLS service is not running."""
    from .shared import SharedOffice
    options = settings["connection"]
    def ready():
        client = SharedOffice(cache, options)
        try:
            client.request("/v1/call", {})
        except PermissionError:
            return True  # HTTPS was verified; the service correctly requires authentication.
        except ConnectionError:
            return False
        return False
    if ready(): return
    from urllib.parse import urlsplit
    port = urlsplit(options["url"]).port or 8765
    args = ["--serve", "--folder", str(settings["host_folder"]), "--port", str(port)]
    if getattr(sys, "frozen", False): command = [sys.executable, *args]
    else: command = [sys.executable, str(PROJECT_ROOT / "office/main.py"), *args]
    process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    import time
    deadline = time.monotonic()+30
    while time.monotonic() < deadline:
        if ready(): return
        if process.poll() is not None: raise ValueError("Dịch vụ kho chung chưa khởi chạy. Kiểm tra đường dẫn và cổng kết nối.")
        time.sleep(.15)
    raise ValueError("Chưa kết nối được dịch vụ kho chung. Không chuyển sang dữ liệu riêng.")
