"""Publish verified Office artifacts to this repository using Git Credential Manager."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
from urllib.error import HTTPError
from urllib.parse import quote, urlsplit
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "office"))
from vpcc_office.version import VERSION

REPOSITORY = "Huyagto/VPCCCL"


def main():
    remote = subprocess.check_output(["git", "remote", "get-url", "origin"], cwd=ROOT, text=True).strip()
    if remote.rstrip("/").removesuffix(".git") != "https://github.com/" + REPOSITORY:
        raise RuntimeError("Unexpected GitHub remote")
    credential = subprocess.run(["git", "credential", "fill"], cwd=ROOT,
        input="url=https://github.com/" + REPOSITORY + "\n\n", text=True, capture_output=True,
        env={**os.environ, "GIT_TERMINAL_PROMPT": "0", "GCM_INTERACTIVE": "never"}, check=True)
    values = dict(line.split("=", 1) for line in credential.stdout.splitlines() if "=" in line)
    token = values.get("password")
    if not token:
        raise RuntimeError("GitHub authentication is not available")

    def api(method, path, body=None, raw=None):
        url = path if path.startswith("https://") else "https://api.github.com/repos/" + REPOSITORY + path
        if urlsplit(url).hostname not in {"api.github.com", "uploads.github.com"}:
            raise RuntimeError("Unexpected GitHub API host")
        headers = {"Authorization": "Bearer " + token, "Accept": "application/vnd.github+json", "User-Agent": "VPCC-Office-Release"}
        data = raw if raw is not None else json.dumps(body).encode() if body is not None else None
        if data is not None:
            headers["Content-Type"] = "application/octet-stream" if raw is not None else "application/json"
        try:
            with urlopen(Request(url, method=method, data=data, headers=headers), timeout=180) as response:
                return json.load(response)
        except HTTPError as exc:
            raise RuntimeError(f"GitHub returned HTTP {exc.code} for {method} {urlsplit(url).path}") from None

    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    tag = "office-v" + VERSION
    tagged = subprocess.check_output(["git", "rev-parse", tag + "^{commit}"], cwd=ROOT, text=True).strip()
    if tagged != commit:
        raise RuntimeError("Release tag does not point to the verified commit")
    manifest_path = ROOT / "dist" / f"VPCCOffice-v{VERSION}.manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    exe = ROOT / "dist" / f"VPCCOffice-v{VERSION}.exe"
    if hashlib.sha256(exe.read_bytes()).hexdigest().upper() != manifest["sha256"]:
        raise RuntimeError("Executable hash changed after verification")
    if not manifest["executable_smoke_check"]["success"]:
        raise RuntimeError("Executable check did not pass")
    if not manifest.get("native_module_check", {}).get("success"):
        raise RuntimeError("Embedded Scan/signing check did not pass")
    if not manifest.get("shared_store_check", {}).get("success"):
        raise RuntimeError("LAN database check did not pass")
    assets = [ROOT / "dist" / f"VPCCOffice-{VERSION}-win64.zip", exe,
              ROOT / "dist" / f"VPCCOffice-v{VERSION}.exe.SHA256.txt", manifest_path,
              ROOT / "dist" / f"VPCCOffice-{VERSION}-win64.msi", ROOT / "dist" / f"VPCCOffice-{VERSION}-win64.msi.SHA256.txt"]
    body = ("## VPCC Office " + VERSION + "\n\n"
        "Bản Windows 64-bit chạy độc lập, không cần cài Python. Tải ZIP và mở EXE bên trong.\n\n"
        "- Quản lý PDF, phiên bản, lịch sử, tài khoản và phân quyền bằng SQLite.\n"
        "- Có EXE portable và MSI chọn thư mục cài đặt; chọn nơi lưu dữ liệu khi mở app lần đầu.\n"
        "- Giữ dữ liệu cạnh app, tại thư mục tự chọn hoặc kho chung LAN; đổi nơi lưu trong Trợ giúp.\n"
        "- Lịch sử kho chung ghi tài khoản, tên máy được gửi, IP do server quan sát và thời gian.\n"
        "- Sửa trên bản nháp; hoàn tác/làm lại, xem trang lớn, lưu thành phiên bản mới.\n"
        "- In/xem trước, xuất PDF, tra cứu CENM theo ngày và mở tệp đính kèm.\n"
        "- Scan/upload và ký số theo ngày hoặc khoảng ngày ngay trong các thẻ Office.\n"
        "- Một EXE Office; mô-đun nội bộ giữ lịch sử cũ và chặn tranh phiên CENM.\n"
        "- Chặn đóng khi đang xử lý; cần Dừng/Hủy an toàn hoặc đợi hoàn tất.\n\n"
        "- Kho chung qua HTTPS trong LAN: nhiều máy dùng chung tài khoản, PDF, phiên bản và lịch sử.\n"
        "- Máy giữ kho mở SQLite cục bộ; máy khách không mở trực tiếp database trên ổ mạng.\n"
        "- Cần chuẩn bị kho và cấu hình kết nối trước khi dùng chung; xem LAN-SETUP.md trong ZIP.\n\n"
        "Đã chạy kiểm thử hồi quy và tự kiểm tra EXE trên kho dữ liệu tạm, gồm mở/đóng các mô-đun nhúng. "
        "Không thực hiện ký/upload hồ sơ thật trong kiểm thử. Cần Windows PowerShell 5.1, .NET Framework 4.8, Chrome và USB Token/phần mềm ký phù hợp. "
        "Không kèm tài khoản, PIN, PDF hay lịch sử cá nhân.\n\n"
        "Giữ kho dữ liệu cũ tại `%LOCALAPPDATA%/VPCCOffice-Python-Demo`. Bản nháp chưa lưu không tự khôi phục sau sự cố. "
        "EXE chưa ký chứng thư mã nhà phát hành.\n\nSHA256 EXE: `" + manifest["sha256"] + "`\n")
    existing = [r for r in api("GET", "/releases?per_page=100") if r["tag_name"] == tag]
    if existing:
        release = existing[0]
        if not release["draft"]:
            raise RuntimeError("Release already published; refusing to replace its assets")
    else:
        release = api("POST", "/releases", {"tag_name": tag, "target_commitish": commit,
            "name": "VPCC Office " + VERSION, "body": body, "draft": True, "prerelease": False})
    uploaded = {a["name"]: a for a in api("GET", f"/releases/{release['id']}/assets")}
    for path in assets:
        if path.name in uploaded:
            if uploaded[path.name]["size"] != path.stat().st_size:
                raise RuntimeError("An existing release asset has a different size")
            continue
        target = release["upload_url"].split("{")[0] + "?name=" + quote(path.name)
        result = api("POST", target, raw=path.read_bytes())
        if result["size"] != path.stat().st_size:
            raise RuntimeError("Uploaded asset size mismatch")
        print("Uploaded: " + path.name, flush=True)
    final = api("PATCH", f"/releases/{release['id']}", {"draft": False, "body": body, "make_latest": "true"})
    readback = api("GET", f"/releases/{release['id']}")
    if readback["draft"] or {p.name for p in assets} - {a["name"] for a in readback["assets"]}:
        raise RuntimeError("Published release verification failed")
    print(json.dumps({"release": readback["html_url"], "tag": tag, "commit": commit,
        "assets": [{"name": a["name"], "size": a["size"], "url": a["browser_download_url"]} for a in readback["assets"]]}))


if __name__ == "__main__":
    main()
