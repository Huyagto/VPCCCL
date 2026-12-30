# Audit 1.10.13 — ký trong ngày

Thêm checkbox Ký trong ngày và DateTimePicker dd/MM/yyyy. Khi chọn, khóa điều khiển phạm vi năm/phân kỳ, chạy một worker với đúng năm/tháng và ExactDate ISO. Hộp xác nhận hiển thị ngày. Ghi nhớ chế độ/ngày, giữ tương thích cấu hình cũ. Không kết hợp ngày với hàng đợi năm hay yêu cầu ký từ lịch sử; thao tác lịch sử vẫn có phạm vi xác nhận riêng.

Worker đặt DateFrom=DateTo đúng ngày, đọc hết các trang và kiểm tra ngày từng hồ sơ trước bước ký hoặc dùng cache. Tiến độ ở progress/<account>/sign/day/yyyy-MM-dd, scope có hậu tố |day:yyyy-MM-dd. Không nhập tiến độ lịch sử tháng/năm. Báo cáo/snapshot sai ngày bị từ chối; hồ sơ ngoài ngày hoặc không xác định ngày bị chặn, không bỏ qua để đánh dấu hoàn tất giả.

Kiểm thử đạt: audit_exact_day (ngày nhuận, phân trang, tiếp tục đúng ngày, đổi ngày không dùng lại báo cáo, chặn hồ sơ sai ngày trước signer, ngày/năm không hợp lệ); audit_exact_day_ui (control WinForms thật, định dạng, ghi nhớ ngày, khóa khi chạy, đường dẫn tiến độ riêng). Các kiểm thử completion/retry, quyền Token, lỗi plugin/TSA, journal chống ký trùng, UI retry, chế độ một trình duyệt và tài nguyên nhúng đều đạt. 37 kiểm thử Python Office đạt.

Không dùng hồ sơ thật để thử ký. Nguồn và SHA256 của bản dựng đã được kiểm tra bằng cenm_release_resources; Scan không thay đổi.

Kiểm tra lại ngày 30/12/2026: các kiểm thử ngày cụ thể, UI, tiếp tục kỳ, quyền Token, plugin/TSA và journal đều đạt. Mở bản 1.10.13 ở trạng thái chờ người dùng chọn ngày, không bắt đầu ký. SHA256 EXE: 19D141069243B45775DB6FDFBC1E18A056CD70FC655461C100371EAFC691DE9A.
