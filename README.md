# VPCC Office

**Phiên bản 1.2.0** cho Windows 64-bit: xem, chỉnh sửa và in PDF; tài khoản và phân quyền; SQLite quản lý tài liệu, phiên bản và lịch sử thao tác. Scan/upload và ký số theo ngày hoặc khoảng ngày nằm ngay trong các thẻ Office. Có chế độ kho chung qua HTTPS trong LAN cho nhiều máy cùng sử dụng.

## Tải và sử dụng

Tải EXE hoặc gói ZIP trong mục **Releases** của kho này. Giải nén và mở `VPCCOffice-v1.2.0.exe`; không cần cài Python. [Hướng dẫn sử dụng](office/USER-GUIDE.txt) có trong gói ZIP và mở được bằng F1 trong ứng dụng. [Cấu hình kho chung nhiều máy](office/LAN-SETUP.md) cần thực hiện trên máy giữ thư mục chia sẻ; không đặt tệp SQLite cho các máy tự mở qua SMB.

Ứng dụng tiếp tục sử dụng kho dữ liệu cũ trên máy, không chứa tài khoản, PIN, PDF hoặc lịch sử CENM cá nhân trong bản phát hành. Gói Office không bao gồm các EXE Scan/Audit riêng.

Sửa PDF theo bản nháp: thay đổi hiện ngay trên trang chính, có **Hoàn tác/Làm lại**, **Xem trang lớn** và chỉ tạo phiên bản khi bấm **Lưu bản mới**. Chế độ **Tài khoản CENM trực tuyến** bổ sung tra hồ sơ theo ngày, SCC hoặc tên và mở PDF đính kèm; chế độ ngoại tuyến chỉ dùng dữ liệu đã lưu. Xem [hướng dẫn hiện tại](office/PYTHON-DEMO.md).

## Chạy trong VS Code

```powershell
.\.venv\Scripts\python.exe office\main.py
```

Hoặc mở `CHAY-OFFICE.cmd`. Tệp này ưu tiên EXE nếu đã có, sau đó mới chạy mã nguồn. Mật khẩu tối thiểu 6 ký tự.

## Build và kiểm tra

```powershell
.\.venv\Scripts\python.exe -m pip install -r office\requirements-build.txt
powershell -NoProfile -ExecutionPolicy Bypass -File release\build-office.ps1
.\.venv\Scripts\python.exe -m unittest discover -s tests -p "test_office_*.py" -v
```

Xem [hướng dẫn build](office/README.md) về ChromeDriver và kiểm tra EXE. Build tạo EXE, ZIP, SHA256 và manifest; tự kiểm tra PDF/SQLite/giao diện trên dữ liệu tạm trước khi xuất gói.

Cài lại môi trường khi cần:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r office\requirements.txt
```

## Cấu trúc

```text
office/
  main.py                   # Điểm khởi chạy ổn định cho VS Code
  requirements.txt
  vpcc_office/
    app.py                  # Vòng đời ứng dụng
    config.py               # Đường dẫn và vai trò
    database/               # SQLite, nâng schema, danh mục và sự kiện
    services/               # Tài khoản, tài liệu, CENM, bảo trì
    pdf/                    # Dựng trang, in, xóa vùng QR/chữ ký
    ui/                     # Cửa sổ, hộp thoại, giao diện
    integrations/           # Tra cứu CENM và vòng đời mô-đun Scan/Ký nội bộ
docs/                       # SQLite và hướng dẫn CENM cũ
tests/test_office_*.py       # Kiểm tra Python
.vscode/                    # Chạy/debug và loại trừ dữ liệu lớn
```

Office đóng gói giao diện và bộ xử lý Scan/Ký thành mô-đun nội bộ, không mở EXE Scan/Audit rời. Cần Windows PowerShell 5.1 và .NET Framework 4.8. Lịch sử và tiến độ cũ giữ nguyên tại CENMAudit và CENMScan-backup; máy mới dùng thư mục cenm trong kho Office. Chỉ một phiên CENM hoạt động mỗi lúc.

## Dữ liệu và sử dụng

Dữ liệu Python ở `%LOCALAPPDATA%\VPCCOffice-Python-Demo`: `office.sqlite3`, `documents/`, `trash/`, `backups/`. Giữ nguyên tài khoản và PDF demo cũ; database được sao lưu trước khi nâng schema. PDF lưu trong thư mục, SQLite giữ metadata. Lịch sử CENM cũ chưa được chuyển vào SQLite.

- [Hướng dẫn PDF, in, phân quyền và dọn dung lượng](office/PYTHON-DEMO.md)
- [Schema SQLite, nâng cấp và sao lưu](docs/SQLITE.md)

Mặc định ẩn lớp QR/chữ ký số riêng khi xem/in. Chỉnh sửa PDF giữ bản gốc và tạo bản mới. Mở ứng dụng không tự upload hoặc ký tài liệu.

## Kiểm tra

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -p "test_office_*.py" -v
```

Kết quả chạy thử nằm trong `tests/results/`, không phải dữ liệu ứng dụng.
