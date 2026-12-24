# Mã nguồn CENM cũ

`cenm/` chứa toàn bộ worker PowerShell, các lớp hỗ trợ C# và `VERSION` trước đây nằm ở thư mục gốc. Giữ các tệp phụ thuộc cạnh nhau để dot-source, Add-Type và đóng gói tài nguyên tiếp tục hoạt động.

Chạy nguồn Scan từ thư mục gốc:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\legacy\cenm\click_login.ps1
```

Nguồn Audit: `legacy/cenm/CENMAudit.ps1`; các script nhập lịch sử cũng nằm trong `cenm/`. Không tự chạy nhập lịch sử hay ký khi chỉ kiểm tra cấu trúc.

Các bản EXE đã có trong `dist/` tiếp tục dùng được. `release/build.ps1` và `release/build-audit.ps1` đã trỏ về vị trí nguồn mới; lần sắp xếp này không build EXE.

Dữ liệu vẫn ở `CENMScan-backup/`, `CENMAudit/` tại thư mục gốc, driver vẫn ở `.cenm-driver/`. Khi chạy nguồn trong `legacy/cenm`, bộ phân giải đường dẫn quay về thư mục gốc để không tạo kho lịch sử mới trong `legacy/`. Khi tệp được giải nén từ EXE vào vị trí khác, bộ phân giải giữ hành vi trước đây và các biến môi trường tiếp tục được ưu tiên.

Danh sách đường dẫn cũ/mới: [SOURCE-LAYOUT-MIGRATION.json](../docs/SOURCE-LAYOUT-MIGRATION.json).
