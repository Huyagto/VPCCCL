DEMO HIỆN TẠI ĐÃ CHUYỂN SANG PYTHON. Chạy trong Terminal VS Code: .\.venv\Scripts\python.exe office\main.py — xem office/PYTHON-DEMO.md. Hướng dẫn C#/PowerShell/EXE bên dưới là bản trước.

Chạy demo: nhấp đúp CHAY-DEMO.cmd ở D:\VPCCCL. Demo nạp mã nguồn vào bộ nhớ, không xuất EXE. Lần đầu tạo tài khoản quản trị với mật khẩu từ 6 ký tự. Dữ liệu demo lưu riêng tại %LOCALAPPDATA%\VPCCOffice-Demo. Các nút Scan/Ký số mở công cụ CENM thật, không mô phỏng thao tác tải hoặc ký.

# VPCC Office — bản nền tảng Windows

Quy trình phát triển: làm và duyệt demo chức năng trước. Chỉ build hoặc xuất EXE khi người dùng yêu cầu rõ ràng. EXE hiện có là bản cũ, chưa chứa thay đổi mật khẩu tối thiểu 6 ký tự.

Mở `dist/VPCCOffice.exe`, giữ `PdfSharp.dll` cùng thư mục. Cần Windows x64 và .NET Framework 4.x. Lần đầu tạo quản trị, sau đó đăng nhập. Mật khẩu ít nhất 6 ký tự. Quản trị mở **Tài khoản** để thêm hoặc khóa người dùng.

- Quản trị: PDF, Scan, ký số, tạo và khóa tài khoản.
- Nhân viên: PDF, Scan và ký số.
- Chỉ xem: danh sách và mở PDF.

Kho PDF, thùng rác và tài khoản nằm ở `%LOCALAPPDATA%/VPCCOffice`. Mật khẩu lưu bằng PBKDF2 với salt, 150.000 vòng. Kho tài khoản mã hóa bằng Windows DPAPI. Đây là tài khoản nội bộ ứng dụng trong cùng hồ sơ Windows, chưa phải hệ thống văn phòng nhiều máy. Người có quyền truy cập trực tiếp hệ thống tệp vẫn có thể truy cập PDF hoặc chạy EXE CENM riêng; phân quyền ứng dụng không thay thế ACL Windows hoặc máy chủ xác thực.

Nhập PDF sao chép tài liệu vào kho. Sửa PDF tạo bản mới: xóa trang, xoay 90 độ, trích trang, ghép PDF và thêm ghi chú annotation. Nhập số trang từ 1, phân cách bằng dấu phẩy. Thùng rác giữ tệp để khôi phục. Xem bằng trình đọc PDF mặc định Windows; chưa có trình xem nhúng. Tệp lớn có thể làm giao diện chờ.

Chưa hỗ trợ sửa chữ/ảnh có sẵn, OCR, Word/Excel, tài khoản máy chủ, chia sẻ nhiều máy hoặc bộ cài tự cập nhật. Bản được sửa không mang giá trị chữ ký số của tài liệu gốc; chỉ ký sau khi hoàn tất chỉnh sửa. Bản gốc luôn giữ lại.

Hai nút CENM mở Scan/Audit có số phiên bản lớn nhất trong `dist`. Đăng nhập CENM và lịch sử cũ giữ riêng. Chưa kiểm thử upload/ký thật trong lần thay đổi này.

## Build

Chạy `powershell -NoProfile -ExecutionPolicy Bypass -File release/build-office.ps1` từ thư mục gốc. PDFsharp 1.50.5147 được tải từ `https://www.nuget.org/api/v2/package/PDFsharp/1.50.5147`, gói gốc tại `office/lib/pdfsharp.zip`, giải nén ở `office/lib/package`. Metadata và đường dẫn giấy phép ở `office/lib/package/PDFsharp.nuspec`. Đây là thư viện .NET Framework cũ; cần đánh giá nâng cấp trước khi triển khai rộng.

Kiểm tra tích hợp: biên dịch `tests/office_integration.cs` bằng csc .NET Framework, tham chiếu `dist/VPCCOffice.exe` và `dist/PdfSharp.dll`, đặt EXE kiểm tra trong `dist` rồi chạy. Kiểm tra dùng PDF tự tạo.

## Dọn dự án

Website demo, banner, Thumbs.db và thử nghiệm QR đã chuyển sang `D:/VPCCCL-archive-20261217`, có `manifest.json` ghi đường dẫn gốc. Không xóa lịch sử `CENMAudit`, `CENMScan-backup`, driver, mã nguồn hoặc bản Scan/Ký số đang dùng. Giữ nguyên các thay đổi có sẵn trước phiên làm việc.
