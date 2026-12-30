# Audit 1.10.14 — từ ngày đến ngày

Thay trực tiếp hai ô năm và bộ chọn phân kỳ ở dòng thiết lập bằng DateTimePicker Từ ngày/Đến ngày. Checkbox Ký theo khoảng ngày bật ngày kết thúc. Không tích thì chỉ ký ngày đầu; tích thì chọn đầy đủ hai mốc ngày/tháng/năm, bao gồm cả khoảng nhiều năm. Chế độ một ngày tiếp tục dùng ExactDate và kho tiến độ ngày đã có từ 1.10.13.

Khoảng ngày truyền qua worker bằng FromDate/ToDate ISO. Mỗi năm truy vấn một đoạn đã cắt đúng biên đầu/cuối; kiểm tra ngày từng hồ sơ trước bước ký/cache. Báo cáo và snapshot dùng scope |range:start:end và thư mục progress/<account>/sign/range/start--end; đổi biên không dùng nhầm tiến độ. Cấu hình năm cũ chuyển thành 01/01/năm đầu đến 31/12/năm cuối; cấu hình một ngày cũ giữ nguyên đúng ngày. Không thay quyền, PIN hoặc journal chống ký trùng.

Kiểm thử đạt: audit_date_range (qua năm, qua tháng/ngày nhuận, biên inclusive, phân trang, tiếp tục đúng khoảng, thay biên, sai ngày và khoảng không hợp lệ); audit_exact_day; UI DateTimePicker thật tại chiều rộng tối thiểu; ghi nhớ cấu hình, khóa khi chạy; chuyển cấu hình năm/ngày cũ. Các kiểm thử completion, quyền, plugin/TSA, journal, UI retry và tài nguyên nhúng đều đạt. Không dùng hồ sơ thật để thử ký.

37 kiểm thử Python Office đạt. SHA256 EXE: 44F84DA1CF81A86020D2C2898336DE33F66F0C0284785F6C8DD4FFECBF93F220. Bản 1.10.14 được mở ở trạng thái chờ người dùng chọn khoảng ngày; không tự khởi chạy ký.
