# Sắp xếp nguồn ngày 17/12/2026

- Chuyển 32 tệp PowerShell/C#/VERSION ở gốc sang `legacy/cenm/`.
- Chuyển mô tả sản phẩm CENM cũ sang `docs/PRODUCT-CENM-LEGACY.md`.
- Cập nhật các đường dẫn nguồn trong script build và kiểm thử. Không build hay xuất EXE.
- Giữ dữ liệu Scan/Audit, lịch sử, tiến độ, nhật ký chống ký trùng, driver và EXE hiện có nguyên vị trí.
- Có bản sao nguồn và các script bị sửa tại `D:/VPCCCL-archive-20261217/root-before-layout-20261217-141604`.

Kiểm tra hồi quy `tests/regression.ps1` báo `Repeated read failure did not stop after three recovery attempts`. Chạy lại bản nguồn và bản kiểm tra gốc trong thư mục đối chứng cũng báo cùng lỗi. Đây là lỗi có sẵn trước khi di chuyển, chưa sửa hành vi kết nối trong lần sắp xếp này. Các kiểm tra đường dẫn, lịch sử, tiếp tục lượt và chống ký trùng được chạy riêng.
