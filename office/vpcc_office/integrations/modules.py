"""Lifetime and data boundaries for the native Scan/signing modules inside Office."""
import json
import os
from pathlib import Path
import subprocess
import time
import uuid

from ..config import RESOURCE_ROOT


class CenmModules:
    def __init__(self, data, project):
        self.data = Path(data)
        self.project = Path(project)
        self.process = None
        self.mode = None
        self.status_path = None
        self.command_path = None
        self.closing = False
        self.last_error = ""

    @property
    def active(self):
        return self.process is not None and self.process.poll() is None

    def state(self):
        if not self.active:
            if self.process is not None and self.process.returncode:
                self.last_error = "Mô-đun CENM đã dừng do lỗi. Hãy đóng phiên cũ rồi mở lại."
            if self.status_path and self.status_path.is_file():
                try:
                    self.last_error = json.loads(self.status_path.read_text(encoding="utf-8-sig")).get("error", self.last_error)
                except (OSError, ValueError):
                    pass
            return {"busy": False, "ready": False}
        try:
            state = json.loads(self.status_path.read_text(encoding="utf-8-sig"))
            if state.get("error"):
                self.last_error = state["error"]
            fresh = abs(time.time() * 1000 - state.get("utc", 0)) < 3000 and state.get("pid") == self.process.pid
            # Unresponsive UI or an outstanding modal dialog cannot be treated as idle.
            return {**state, "busy": bool(state.get("busy", True)) or not fresh,
                    "ready": fresh and state.get("pid") == self.process.pid and bool(state.get("hwnd"))}
        except (OSError, ValueError):
            return {"busy": True, "ready": False}

    def module_directory(self):
        candidates = (RESOURCE_ROOT / "cenm", self.project / "release/.build-temp/office-cenm")
        for path in candidates:
            if (path / "OfficeCenm.dll").is_file() and (path / "CenmHost.ps1").is_file():
                return path.resolve()
        raise FileNotFoundError("Chưa có mô-đun Scan/Ký số nội bộ. Hãy chạy bản VPCC Office đầy đủ.")

    def data_paths(self):
        if getattr(self, "shared_root", None):
            base = Path(self.shared_root).resolve()
            return base / "CENMScan-backup", base / "CENMAudit", base / "CENMScan-backup/history"
        project = self.project.parent if self.project.name.casefold() == "dist" else self.project
        # Keep existing roots in place. A fresh portable installation uses Office's data directory.
        base = getattr(self, "shared_root", None) or (project if any((project / name).is_dir() for name in ("CENMAudit", "CENMScan-backup")) else self.data / "cenm")
        scan = Path(os.environ.get("CENM_DATA_DIR") or base / "CENMScan-backup").resolve()
        audit = Path(os.environ.get("CENM_AUDIT_DATA_DIR") or base / "CENMAudit").resolve()
        history = Path(os.environ.get("CENM_HISTORY_DIR") or scan / "history").resolve()
        return scan, audit, history

    def launch(self, mode, parent_handle):
        if mode not in {"scan", "audit"} or not parent_handle:
            raise ValueError("Mô-đun CENM cần một thẻ Office hợp lệ.")
        if self.active:
            raise RuntimeError("Hãy đóng phiên CENM hiện tại trước khi mở phiên khác.")
        from .cenm import active_legacy_tools
        if active_legacy_tools():
            raise RuntimeError("Một phiên CENM đang mở. Hãy đóng phiên đó trước khi dùng mô-đun Office.")
        modules = self.module_directory()
        run = self.data / "runtime/cenm" / uuid.uuid4().hex
        run.mkdir(parents=True)
        self.status_path, self.command_path = run / "status.json", run / "command.txt"
        scan, audit, history = self.data_paths()
        for path in (scan, audit, history):
            path.mkdir(parents=True, exist_ok=True)
        # Never inherit a stale queue, account, token PIN or cancellation scope from another run.
        env = {key: value for key, value in os.environ.items() if not key.startswith(("CENM_", "VPCC_CENM_"))}
        env.update(CENM_DATA_DIR=str(scan), CENM_AUDIT_DATA_DIR=str(audit), CENM_HISTORY_DIR=str(history),
                   VPCC_CENM_MODULE=mode, VPCC_CENM_PARENT=str(parent_handle), VPCC_CENM_OWNER=str(os.getpid()),
                   VPCC_CENM_STATUS=str(self.status_path), VPCC_CENM_COMMAND=str(self.command_path))
        shell = Path(os.environ.get("WINDIR", "C:/Windows")) / "System32/WindowsPowerShell/v1.0/powershell.exe"
        self.last_error = ""
        self.process = subprocess.Popen([str(shell), "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-File", str(modules / "CenmHost.ps1")],
                                        cwd=modules, env=env, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                                        stderr=subprocess.DEVNULL, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        try:
            identity = getattr(self, 'identity', None)
            if identity:
                identity.write_to(self.process.stdin)
        finally:
            self.process.stdin.close()
        self.mode, self.closing = mode, False
        return self.process

    def request_close(self):
        if not self.active:
            return True
        if self.state()["busy"]:
            return False
        temporary = self.command_path.with_suffix(".tmp")
        temporary.write_text("close", encoding="ascii")
        os.replace(temporary, self.command_path)
        self.closing = True
        return False
