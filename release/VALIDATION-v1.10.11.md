# CENMAudit 1.10.11

Ca thực tế dẫn tới sửa đổi: sau một lượt ký thành công, CENM báo Chưa đăng nhập, phục hồi phiên, rồi báo sai serial/vai trò cho hồ sơ `20250514171986`. Đăng nhập lại bằng cùng tài khoản và Token đã ký thành công đúng hồ sơ đó. Một lỗi khác: không đọc được serial Token; cần phân biệt lỗi thiết bị với lỗi quyền/nguồn PDF.

Tự phục hồi quyền chỉ đủ điều kiện khi cùng worker vừa có chữ ký TC được CENM xác nhận trong 10 phút trước lần phục hồi kết nối, và lần phục hồi đó nằm trong 120 giây gần nhất. Đọc sự kiện READ_RETRY của đúng log worker hoặc lần phục hồi ngoài vòng đọc; không suy quyền từ CSV, bộ đệm hay mật khẩu lưu. Mỗi lần phục hồi chỉ dùng một lượt tự đăng nhập lại; phải có thêm tệp ký thành công trước khi cấp lượt phục hồi tự động tiếp theo. Lần từ chối tiếp theo vẫn chờ thủ công. Không thay tài khoản, chứng thư hoặc quyền server; journal kiểm tra lại trạng thái TC trước khi ký tiếp.

Không đọc được serial Token được ghi TOKEN_NOT_READY, chấp nhận thông báo lỗi đã biết, giữ journal chưa xác nhận và dừng phần đó để kiểm tra thiết bị. Không coi là PDF thiếu hoặc cho phép tự phục hồi lỗi quyền.

Kiểm thử đạt: audit_permission_retry (một lần tự phục hồi, từ chối tiếp theo thủ công, thiếu/cũ bằng chứng không tự phục hồi, nhận sự kiện từ log, lỗi mạng, hủy, Token không sẵn sàng); audit_plugin_failure (không đọc serial, đóng alert, giữ journal, không ký lại/không bỏ qua); audit_signing_journal; audit_empty_source_gate; audit_source_payload_dom; audit_completion_retry; audit_service_recovery; audit_retry_controls; audit_single_browser_fallback. 37 kiểm thử test_office_*.py đạt. cenm_release_resources xác nhận phiên bản, SHA256, 24 tài nguyên Audit và 16 tài nguyên Scan; không thay Scan.

Kiểm thử dùng giả lập hoặc trình duyệt data URL; không giả vờ lỗi quyền trên hệ thống thật. Không bảo đảm các lỗi phía CENM, thiết bị hoặc YTS sẽ không bao giờ tái diễn.

Đã thay bản 1.10.10 qua Dừng, đợi worker đóng phiên và nhả khóa, rồi mở 1.10.11 với cùng cấu hình 2025–2026, Resume=true, Brave, một phiên. Chạy thật trong `run-20261223-104947-e6fd8c.jsonl`: 10:50:19 hồ sơ `20250515284521` được CENM xác nhận SIGNED, tổng tháng đang xử lý Signed=388, Failed=0. Việc tự phục hồi lỗi quyền mới được xác minh bằng kiểm thử giả lập; chưa cố ý tạo lỗi quyền trên máy chủ thật. SHA256 EXE: E383B66F4E681991D7CDCF62872BA27BDEAF9DA4FF31D5AFCCF6DA138AD1A9DB.
