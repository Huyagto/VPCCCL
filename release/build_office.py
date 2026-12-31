"""Build and verify Office without including local user data."""
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "office"))
from vpcc_office.version import VERSION


def main():
    work = ROOT / "release/.build-temp/office" / VERSION
    work.mkdir(parents=True, exist_ok=True)
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    name = f"VPCCOffice-v{VERSION}"
    from PySide6.QtWidgets import QApplication
    from PySide6.QtGui import QPixmap, QPainter
    from PySide6.QtSvg import QSvgRenderer
    from PySide6.QtCore import Qt
    app = QApplication([])
    icon = work / "office.ico"
    pixmap = QPixmap(256, 256)
    pixmap.fill(Qt.GlobalColor.transparent)
    painter = QPainter(pixmap)
    QSvgRenderer(str(ROOT / "office/vpcc_office/assets/app.svg")).render(painter)
    painter.end()
    if not pixmap.save(str(icon), "ICO"):
        raise RuntimeError("Cannot create Windows icon")
    version_file = work / "version.txt"
    numbers = tuple(map(int, VERSION.split("."))) + (0,)
    version_file.write_text(f"""VSVersionInfo(ffi=FixedFileInfo(filevers={numbers},prodvers={numbers},mask=0x3f,flags=0x0,OS=0x40004,fileType=0x1,subtype=0x0,date=(0,0)),kids=[StringFileInfo([StringTable('040904B0',[StringStruct('CompanyName','VPCC'),StringStruct('FileDescription','VPCC Office - Document Workspace'),StringStruct('FileVersion','{VERSION}'),StringStruct('InternalName','VPCCOffice'),StringStruct('OriginalFilename','{name}.exe'),StringStruct('ProductName','VPCC Office'),StringStruct('ProductVersion','{VERSION}')])]),VarFileInfo([VarStruct('Translation',[1033,1200])])])""", encoding="utf-8")
    drivers = [p for folder in (ROOT / "CENMAudit/drivers", ROOT / ".cenm-driver") for p in folder.rglob("chromedriver.exe")]
    if not drivers:
        raise RuntimeError("Place ChromeDriver under .cenm-driver/<version>/chromedriver-win64/ before building")
    driver = max(drivers, key=lambda p: tuple(map(int, re.findall(r"\d+", p.parent.parent.name))))
    driver_version = driver.parent.parent.name
    from cenm_modules import build_modules
    modules = build_modules(work / "cenm", driver)
    import os
    check_env = {**os.environ, "VPCC_TEST_MODULE_PATH": str((modules / "OfficeCenm.dll").resolve())}
    for check in ("cenm_release_resources.ps1", "audit_exact_day_ui.ps1", "office_identity_ui.ps1"):
        subprocess.run(["powershell.exe", "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-File", str(ROOT / "tests" / check)],
                       cwd=ROOT, env=check_env, check=True, timeout=90)
    arguments = [sys.executable, "-m", "PyInstaller", "--noconfirm", "--clean", "--onefile", "--windowed",
                 "--name", name, "--paths", str(ROOT / "office"), "--distpath", str(dist),
                 "--workpath", str(work / "build"), "--specpath", str(work), "--noupx",
                 "--icon", str(icon), "--version-file", str(version_file),
                 "--hidden-import", "PySide6.QtSvg", "--hidden-import", "vpcc_office.release_check",
                 "--collect-submodules", "uvicorn",
                 "--copy-metadata", "pypdf", "--copy-metadata", "PySide6", "--copy-metadata", "shiboken6",
                 "--add-data", f"{ROOT / 'office/vpcc_office/assets'}:vpcc_office/assets",
                 "--add-data", f"{modules}:cenm",
                 "--add-binary", f"{driver}:.cenm-driver/{driver_version}/chromedriver-win64"]
    for notice in driver.parent.glob("*.chromedriver"):
        arguments.extend(["--add-data", f"{notice}:.cenm-driver/{driver_version}/chromedriver-win64"])
    arguments.append(str(ROOT / "office/main.py"))
    subprocess.run(arguments, cwd=ROOT, check=True)
    exe = dist / f"{name}.exe"
    report = work / "executable-check.json"
    report.unlink(missing_ok=True)
    completed = subprocess.run([str(exe), "--self-test", "--report", str(report)], cwd=work, timeout=150)
    if completed.returncode or not report.is_file() or not json.loads(report.read_text(encoding="utf-8"))["success"]:
        raise RuntimeError("Built executable failed its isolated smoke check")
    native_report = work / "native-module-check.json"
    native_report.unlink(missing_ok=True)
    native = subprocess.run([str(exe), "--self-test", "--native-modules", "--report", str(native_report)], cwd=work, timeout=150)
    if native.returncode or not native_report.is_file() or not json.loads(native_report.read_text(encoding="utf-8"))["success"]:
        raise RuntimeError("Built executable failed its embedded Scan/signing check")
    shared_report = work / "shared-store-check.json"
    shared_report.unlink(missing_ok=True)
    shared = subprocess.run([str(exe), "--self-test", "--shared-store", "--report", str(shared_report)], cwd=work, timeout=150)
    if shared.returncode or not shared_report.is_file() or not json.loads(shared_report.read_text(encoding="utf-8"))["success"]:
        raise RuntimeError("Built executable failed its LAN database check")
    sha = hashlib.sha256(exe.read_bytes()).hexdigest().upper()
    checksum = dist / f"{name}.exe.SHA256.txt"
    checksum.write_text(f"{sha}  {exe.name}\n", encoding="ascii")
    manifest = dist / f"{name}.manifest.json"
    source_hash = hashlib.sha256()
    for path in sorted((ROOT / "office/vpcc_office").rglob("*")):
        if path.is_file() and path.suffix in {".py", ".svg", ".ps1"}:
            source_hash.update(path.relative_to(ROOT).as_posix().encode())
            source_hash.update(path.read_bytes())
    manifest.write_text(json.dumps({"product": "VPCC Office", "version": VERSION,
        "built_utc": datetime.now(timezone.utc).isoformat(), "sha256": sha,
        "source_sha256": source_hash.hexdigest(), "driver_version": driver_version,
        "cenm_module_sha256": hashlib.sha256((modules / "OfficeCenm.dll").read_bytes()).hexdigest().upper(),
        "executable_smoke_check": json.loads(report.read_text(encoding="utf-8")),
        "native_module_check": json.loads(native_report.read_text(encoding="utf-8")),
        "shared_store_check": json.loads(shared_report.read_text(encoding="utf-8"))}, ensure_ascii=False, indent=2), encoding="utf-8")
    package = dist / f"VPCCOffice-{VERSION}-win64.zip"
    with zipfile.ZipFile(package, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for path in (exe, checksum, manifest):
            archive.write(path, path.name)
        archive.write(ROOT / "office/USER-GUIDE.txt", "HUONG-DAN.txt")
        archive.write(ROOT / "office/LAN-SETUP.md", "LAN-SETUP.md")
    print(json.dumps({"exe": str(exe), "zip": str(package), "sha256": sha, "bytes": exe.stat().st_size}))


if __name__ == "__main__":
    main()
