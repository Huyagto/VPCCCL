# Mã nguồn VPCC Office

VPCC Office 1.3.1 là ứng dụng Windows quản lý tài liệu, chỉnh sửa PDF trên bản nháp, in, tra cứu CENM, scan/upload và ký số theo ngày/khoảng ngày trong cùng cửa sổ. Có chế độ nhiều máy qua dịch vụ dữ liệu LAN. Bản phát hành chạy độc lập với Python. Xem [hướng dẫn sử dụng](USER-GUIDE.txt) và [cấu hình LAN](LAN-SETUP.md).

Chạy mã nguồn từ thư mục gốc:

```powershell
.\.venv\Scripts\python.exe office\main.py
```

`main.py` chỉ khởi chạy package `vpcc_office`:

- `database/`: kết nối SQLite, nâng schema, catalog tài liệu và lịch sử.
- `services/`: các nghiệp vụ tài khoản, tài liệu, mở CENM và dọn log.
- `pdf/`: dựng lớp ký số, in, chèn nội dung và xóa vùng.
- `ui/`: cửa sổ chính, đăng nhập và các hộp thoại.
- `app.py`, `config.py`: vòng đời và cấu hình dùng chung.

Dữ liệu nằm ngoài mã nguồn tại `%LOCALAPPDATA%\VPCCOffice-Python-Demo`; tiếp tục dùng database/tài khoản/PDF cũ. Hướng dẫn đầy đủ ở [PYTHON-DEMO.md](PYTHON-DEMO.md) và [SQLite](../docs/SQLITE.md).

Bản C#/PowerShell trước đây nằm trong `legacy/dotnet/`, không dùng cho bản phát hành hiện tại.

Bộ xử lý CENM ở `legacy/cenm/` và các partial C# trong `release/` được biên dịch thành DLL nội bộ bởi `release/cenm_modules.py`. Giao diện WinForms được gắn vào các thẻ Qt; không cần Scan/Audit EXE. DLL không nhúng CSV lịch sử cá nhân. Host STA giữ mutex phiên, báo trạng thái và chỉ chấp nhận đóng khi rảnh. Việc đóng Office bình thường luôn chờ phiên xử lý kết thúc an toàn.

Để chạy mô-đun từ mã nguồn, build trước (thay đường dẫn driver bằng bản tương thích trên máy):

```powershell
.\.venv\Scripts\python.exe release/cenm_modules.py --output release/.build-temp/office-cenm --driver .cenm-driver/<version>/chromedriver-win64/chromedriver.exe
.\.venv\Scripts\python.exe tests/manual/review_office_modules.py
```

## Đóng gói Windows

```powershell
.\.venv\Scripts\python.exe -m pip install -r office\requirements-build.txt
powershell -NoProfile -ExecutionPolicy Bypass -File release\build-office.ps1
```

Cung cấp ChromeDriver tại `.cenm-driver/<version>/chromedriver-win64/chromedriver.exe` trước khi build, hoặc dùng driver hiện có của Audit. Gói không chứa tài khoản, PDF hoặc lịch sử CENM.

Build tạo EXE, ZIP, manifest và SHA256 trong `dist`. EXE được tự kiểm tra trên dữ liệu tạm trước khi tạo gói. Chứng thư ký mã nhà phát hành chưa được cấu hình.

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -p "test_office_*.py" -v
```
