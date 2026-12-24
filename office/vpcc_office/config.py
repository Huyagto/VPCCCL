"""Application paths and local roles, independent of the working directory."""
import os
import sys
from pathlib import Path

RESOURCE_ROOT = Path(getattr(sys, "_MEIPASS", Path(__file__).resolve().parents[2]))
PROJECT_ROOT = Path(sys.executable).resolve().parent if getattr(sys, "frozen", False) else Path(__file__).resolve().parents[2]
ROLES = ("Quản trị", "Nhân viên", "Chỉ xem")


def data_directory():
    # Keep the existing demo location so accounts and PDFs survive this restructure.
    return Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "VPCCOffice-Python-Demo"
