"""Native embedded UI check. Disposable data; never clicks Start/upload/sign."""
import ctypes
import json
import os
from pathlib import Path
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "office"))
os.environ.pop("QT_QPA_PLATFORM", None)
from PySide6.QtWidgets import QApplication
from vpcc_office.services.office import Office
from vpcc_office.ui.window import Window
from vpcc_office.ui.theme import STYLE


def run():
    app = QApplication([])
    app.setStyleSheet(STYLE)
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    user32.GetParent.argtypes = [ctypes.c_void_p]
    user32.GetParent.restype = ctypes.c_void_p
    result_dir = ROOT / "tests/results/office-integrated-modules"
    result_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="vpcc-module-review-") as temp:
        data = Path(temp)
        os.environ["CENM_DATA_DIR"] = str(data / "scan")
        os.environ["CENM_AUDIT_DATA_DIR"] = str(data / "audit")
        os.environ["CENM_HISTORY_DIR"] = str(data / "scan/history")
        office = Office(data / "office")
        office.add_user("native-review", "temporary-only", "Quản trị")
        office.login("native-review", "temporary-only")
        from vpcc_office.services.cenm_identity import CenmIdentity
        # Offline UI fixture: never logs in, uploads or signs on CENM.
        office.cenm_identity = CenmIdentity('native-review','temporary-only')
        window = Window(office)
        window.show()
        manager = office.cenm_modules
        results = []

        def wait_for(predicate, timeout=25):
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                app.processEvents()
                if predicate():
                    return
                if manager.process is not None and not manager.active:
                    raw = manager.status_path.read_text(encoding="utf-8-sig") if manager.status_path.exists() else "no status"
                    raise RuntimeError(f"Native host exited: {manager.process.returncode}: {raw}")
                time.sleep(.025)
            raise RuntimeError(f"Timed out: {manager.mode} {manager.state()}; error={manager.last_error}")

        try:
            for mode in ("audit", "scan"):
                window.open_cenm_module(mode)
                wait_for(lambda: manager.state().get("ready"))
                state = manager.state()
                assert not state["busy"], state
                parent = int(window.cenm_panels[mode].surface.winId())
                assert user32.GetParent(state["hwnd"]) == parent, state
                window.resize(1000, 650)
                window.raise_()
                window.activateWindow()
                for _ in range(15):
                    app.processEvents()
                    time.sleep(.05)
                window.screen().grabWindow(int(window.winId())).save(str(result_dir / (mode + "-minimum.png")))
                window.resize(1360, 1000)
                for _ in range(15):
                    app.processEvents()
                    time.sleep(.05)
                window.screen().grabWindow(int(window.winId())).save(str(result_dir / (mode + ".png")))
                from vpcc_office.integrations.cenm import active_legacy_tools
                assert "VPCC Office / CENM" in active_legacy_tools()
                window.close_cenm_module()
                wait_for(lambda: not manager.active)
                results.append({"mode": mode, "embedded": True, "idle": True, "graceful_close": True})
            window.close()
            app.processEvents()
            assert not window.isVisible()
            (result_dir / "result.json").write_text(json.dumps(results, indent=2))
            print(json.dumps(results))
        finally:
            if manager.active and not manager.state()["busy"]:
                manager.request_close()
                wait_for(lambda: not manager.active)
            window.close()
            office.close()


if __name__ == "__main__":
    run()
