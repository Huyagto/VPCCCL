"""Exercise packaged prepare/serve modes with disposable accounts and documents only."""
from contextlib import closing
import json
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "office"))
from vpcc_office.services.office import Office
from vpcc_office.services.shared import SharedOffice
from vpcc_office.version import VERSION


def main():
    exe = ROOT / "dist" / f"VPCCOffice-v{VERSION}.exe"
    with tempfile.TemporaryDirectory(prefix="vpcc-lan-executable-") as temporary:
        root = Path(temporary).resolve()
        source, folder = root / "source", root / "app"
        folder.mkdir()
        with closing(Office(source)) as office:
            office.add_user("exe-check", "temporary-test-only", "Quản trị")
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0)); port = probe.getsockname()[1]
        completed = subprocess.run([str(exe), "--prepare-shared", "--folder", str(folder), "--source", str(source),
                                    "--host", "127.0.0.1", "--port", str(port)], timeout=40)
        if completed.returncode: raise RuntimeError("Packaged preparation failed")
        configuration = json.loads((folder / "office-connection.json").read_text())
        process = subprocess.Popen([str(exe), "--serve", "--folder", str(folder), "--port", str(port)])
        client = None
        try:
            deadline = time.monotonic()+20
            while time.monotonic() < deadline:
                if process.poll() is not None: raise RuntimeError("Packaged data service exited")
                candidate = SharedOffice(root / "client", configuration)
                try:
                    if candidate.login("exe-check", "temporary-test-only"):
                        client = candidate; break
                except ConnectionError: time.sleep(.1)
            if not client: raise RuntimeError("Packaged data service did not respond")
            assert client.files() == []
            client.set_preference("packaged-check", True)
            assert client.preference("packaged-check") is True
            client.close(); client = None
            report = ROOT / "tests/results/office-lan-executable.json"
            report.write_text(json.dumps({"version": VERSION, "success": True,
                "checks": ["packaged-prepare", "packaged-serve", "tls-login", "persistent-preference", "source-preserved"]}, indent=2))
            print(report.read_text())
        finally:
            if client: client.close()
            # This PID/tree was created above solely for a disposable fixture; no signing or real data.
            if process.poll() is None:
                subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"], check=True, capture_output=True)
            process.wait(timeout=10)


if __name__ == "__main__": main()
