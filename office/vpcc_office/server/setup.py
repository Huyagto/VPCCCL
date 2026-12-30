"""Prepare a private local server store and a public LAN connection file."""
from contextlib import closing
from datetime import datetime, timedelta, timezone
import hashlib
import ipaddress
import json
import os
from pathlib import Path
import shutil
import socket
import sqlite3
import subprocess
import uuid


def local_directory(path):
    path = Path(path).resolve()
    if os.name == "nt":
        import ctypes
        if ctypes.windll.kernel32.GetDriveTypeW(path.anchor) == 4:
            raise ValueError("Máy giữ database phải dùng đường dẫn ổ đĩa cục bộ, không mở SQLite qua UNC/ổ mạng.")
    return path


def protect_directory(path):
    """Private DB/TLS files are not exposed through the parent application share."""
    path = Path(path).resolve()
    if os.name == "nt":
        import csv
        row = list(csv.reader(subprocess.check_output(["whoami", "/user", "/fo", "csv", "/nh"], text=True).splitlines()))[0]
        grants = ["*" + row[1] + ":(OI)(CI)F", "*S-1-5-18:(OI)(CI)F", "*S-1-5-32-544:(OI)(CI)F"]
        subprocess.run(["icacls", str(path), "/inheritance:r", "/grant:r", *grants], check=True, capture_output=True)
    else:
        path.chmod(0o700)


def certificate(folder, hosts):
    from cryptography import x509
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID
    folder.mkdir(parents=True, exist_ok=True)
    ca_key = ec.generate_private_key(ec.SECP256R1())
    key = ec.generate_private_key(ec.SECP256R1())
    now = datetime.now(timezone.utc)
    issuer = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "VPCC Office LAN CA")])
    ca = (x509.CertificateBuilder().subject_name(issuer).issuer_name(issuer).public_key(ca_key.public_key())
          .serial_number(x509.random_serial_number()).not_valid_before(now-timedelta(minutes=5)).not_valid_after(now+timedelta(days=3650))
          .add_extension(x509.BasicConstraints(ca=True, path_length=0), critical=True)
          .add_extension(x509.SubjectKeyIdentifier.from_public_key(ca_key.public_key()), critical=False)
          .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(ca_key.public_key()), critical=False)
          .add_extension(x509.KeyUsage(False, False, False, False, False, True, True, False, False), critical=True)
          .sign(ca_key, hashes.SHA256()))
    names = []
    for host in set(hosts) | {"localhost", "127.0.0.1"}:
        try: names.append(x509.IPAddress(ipaddress.ip_address(host)))
        except ValueError: names.append(x509.DNSName(host))
    cert = (x509.CertificateBuilder().subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, hosts[0])]))
            .issuer_name(issuer).public_key(key.public_key()).serial_number(x509.random_serial_number())
            .not_valid_before(now-timedelta(minutes=5)).not_valid_after(now+timedelta(days=397))
            .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
            .add_extension(x509.SubjectKeyIdentifier.from_public_key(key.public_key()), critical=False)
            .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(ca_key.public_key()), critical=False)
            .add_extension(x509.KeyUsage(True, False, False, False, False, False, False, False, False), critical=True)
            .add_extension(x509.SubjectAlternativeName(names), critical=False)
            .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), critical=False)
            .sign(ca_key, hashes.SHA256()))
    (folder / "server.key").write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    (folder / "server.pem").write_bytes(cert.public_bytes(serialization.Encoding.PEM))
    # The CA key is not retained: clients trust this office-specific CA, not the Windows root store.
    public = ca.public_bytes(serialization.Encoding.PEM).decode("ascii")
    (folder / "ca.pem").write_text(public, encoding="ascii")
    for path in folder.iterdir():
        if path.is_file(): path.chmod(0o600)
    return public


def prepare(folder, source, *, host=None, port=8765, legacy_root=None, share_path=None):
    folder, source = local_directory(folder), Path(source).resolve()
    target = folder / "VPCCOffice-data"
    config_path = folder / "office-connection.json"
    common = folder / "VPCCOffice-cenm"
    if target.exists() or config_path.exists() or common.exists():
        raise ValueError("Kho chung đã tồn tại. Không ghi đè dữ liệu hoặc chứng thư hiện có.")
    if not (source / "office.sqlite3").is_file():
        raise ValueError("Không có database Office để sao chép. Tạo quản trị trên máy trước.")
    from PySide6.QtCore import QLockFile
    locks = [QLockFile(str(source / name)) for name in ("office.lock", "server.lock")]
    for lock in locks:
        lock.setStaleLockTime(0)
        if not lock.tryLock(0):
            for acquired in locks: acquired.unlock()
            raise ValueError("Office hoặc dịch vụ đang mở kho cũ. Đóng trước khi chuẩn bị kho chung.")
    staging = folder / (".office-prepare-" + uuid.uuid4().hex)
    staging.mkdir(parents=True)
    protect_directory(staging)
    try:
        with closing(sqlite3.connect(source / "office.sqlite3")) as db, closing(sqlite3.connect(staging / "office.sqlite3")) as copy:
            db.backup(copy)
            if copy.execute("PRAGMA quick_check").fetchone()[0] != "ok": raise ValueError("Bản sao database chưa hợp lệ.")
        checks = {}
        for name in ("documents", "trash", "backups"):
            origin = source / name
            if not origin.exists(): continue
            for path in origin.rglob("*"):
                if path.is_symlink() or path.is_junction(): raise ValueError("Kho cũ chứa liên kết tệp; cần kiểm tra trước khi sao chép.")
            shutil.copytree(origin, staging / name)
            for path in origin.rglob("*.pdf"):
                relative = path.relative_to(source)
                expected = hashlib.sha256(path.read_bytes()).hexdigest()
                if hashlib.sha256((staging / relative).read_bytes()).hexdigest() != expected: raise ValueError("PDF sao chép không khớp.")
                checks[relative.as_posix()] = expected
        legacy = Path(legacy_root).resolve() if legacy_root else (folder.parent if folder.name.casefold() == "dist" else folder)
        common_stage = folder / (".office-prepare-cenm-" + uuid.uuid4().hex)
        common_stage.mkdir()
        operational = {"CENMAudit": ("BaoCao", "progress", "signing-journal", "imports", "DocTruoc"),
                       "CENMScan-backup": ("history", "scan-progress", "queue-state")}
        if any((legacy / name).is_dir() for name in operational):
            from ..integrations.cenm import active_legacy_tools
            if active_legacy_tools(): raise ValueError("Đóng các phiên CENM trước khi sao chép lịch sử và nhật ký.")
        for tool, names in operational.items():
            for name in names:
                origin = legacy / tool / name
                if not origin.is_dir(): continue
                for path in origin.rglob("*"):
                    if path.is_symlink() or path.is_junction(): raise ValueError("Lịch sử CENM chứa liên kết tệp; cần kiểm tra trước.")
                destination = common_stage / tool / name
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copytree(origin, destination)
                for path in origin.rglob("*"):
                    if path.is_file() and hashlib.sha256(path.read_bytes()).digest() != hashlib.sha256((destination / path.relative_to(origin)).read_bytes()).digest():
                        raise ValueError("Bản sao lịch sử CENM không khớp. Chưa kích hoạt kho chung.")
        host = host or socket.gethostname()
        addresses = [r[4][0] for r in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET)]
        ca = certificate(staging / "tls", [host] + addresses)
        (staging / "migration.json").write_text(json.dumps({"source": str(source), "pdf_sha256": checks, "copied_utc": datetime.now(timezone.utc).isoformat()}, indent=2), encoding="utf-8")
        staging.rename(target)
        common_stage.rename(common)
        temporary = config_path.with_suffix(".tmp")
        temporary.write_text(json.dumps({"url": f"https://{host}:{port}", "ca_pem": ca, "host_name": socket.gethostname(),
            "cenm_share": str(Path(share_path) / "VPCCOffice-cenm") if share_path else None}, indent=2), encoding="utf-8")
        os.replace(temporary, config_path)
        return target, config_path
    finally:
        for lock in locks: lock.unlock()
