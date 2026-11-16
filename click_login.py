"""Run the CENM workflow and upload scan files through Chrome WebDriver."""

import os
import subprocess
from pathlib import Path


def mo_thu_muc_scan(duong_dan: str = r"Y:\File scan cũ\NĂM 2023") -> None:
    """Open the scan folder in Windows File Explorer."""
    thu_muc = Path(duong_dan)
    if not thu_muc.is_dir():
        raise FileNotFoundError(f"Không tìm thấy thư mục hoặc ổ đĩa chưa kết nối: {thu_muc}")
    os.startfile(str(thu_muc))


def mo_ho_so_cong_chung() -> None:
    script = Path(__file__).with_suffix(".ps1")
    subprocess.run(
        ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script)],
        check=True,
    )


if __name__ == "__main__":
    mo_ho_so_cong_chung()
