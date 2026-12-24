# CENMAudit 1.10.10

Lỗi thật: tháng 05/2025, hồ sơ `20250512000845`, FileId `1B0FBB253C664907980DC8F7992C123E`. Thông báo CENM “Ký số thất bại (plugin trả về rỗng)” không khớp mẫu Error 1, tồn tại hết 90 giây rồi chặn các hồ sơ sau bằng `unexpected alert open`. Log YTS cùng thời điểm ghi đầu vào Base64 không hợp lệ.

Chẩn đoán chỉ đọc, sau khi dừng worker và đóng phiên cũ: bản Xem File là PDF hợp lệ 144646 byte, 3 trang; dịch vụ nguồn ký TC trả chuỗi lỗi `loi:Could not find file ..._qr_.pdf.:loi`, không phải dữ liệu PDF. Bằng chứng ở `tests/results/cenm-file-diagnostics-20250512000845/`; không gửi ký, không tải lên hoặc thay dữ liệu CENM.

Sửa:

- Nhận diện và chấp nhận thông báo plugin rỗng đã biết, giữ lỗi và journal, không đợi 90 giây hay tự ký lặp. Nếu lỗi xảy ra ở lần thử thứ hai, không làm mất trạng thái lỗi/nguồn rỗng.
- Nguồn ký được xác nhận không tìm thấy file/path được bỏ qua theo quy tắc không có PDF. Giữ trạng thái riêng và lý do NOT_FOUND, không tính thành đã ký hoặc lỗi cần chạy lại.
- Chỉ coi nguồn là PRESENT khi định dạng Base64 và dấu đầu PDF hợp lệ; lỗi quyền/dịch vụ và dữ liệu sai không bị coi là nguồn trống/thiếu.

Kiểm thử: `audit_plugin_failure.ps1` bao phủ cả hai thông báo, nguồn có/không có PDF, chấp nhận alert đúng một lần, không nhầm thông báo thành công, và lỗi ở lần thử thứ hai. `audit_source_payload_dom.ps1` chạy JavaScript nguồn thật trong Chrome trên data URL với nguồn rỗng, thiếu file/path, lỗi quyền/dịch vụ, Base64 sai, HTML và PDF. Các kiểm thử journal, completion/retry, permission/service recovery, UI retry, chế độ một trình duyệt và phiên bản/SHA256/tài nguyên nhúng đều đạt. Không sử dụng chữ ký thật để chạy kiểm thử.

37 kiểm thử `test_office_*.py` đạt. Đã thay bản đang chạy bằng 1.10.10, giữ phạm vi 2025–2026, Resume=true, Brave. Chạy tiếp thật trong `run-20261223-093334-71203b.jsonl`: 09:34:07 hồ sơ lỗi cũ được bỏ qua với lý do NOT_FOUND, Error trống, Failed=0; hai tệp sau ký thành công, tổng Signed tăng 258 lên 260. Hồ sơ `20250512001530` có nguồn ZERO_LENGTH được bỏ qua và chuyển sang trang 13, không giữ hộp thoại chặn hồ sơ tiếp theo. Tiến độ và journal giữ nguyên; không khẳng định toàn bộ phạm vi năm đã hoàn tất.
