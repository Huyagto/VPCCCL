# Audit 1.10.6 / Scan 1.1.50 — lỗi dịch vụ và phiên chưa khôi phục

Ngày 21/12/2026: kiểm tra trực tiếp DOM của Chrome đang thuộc worker 11252, khi worker đang chờ thủ công. Trang `https://hcm.cenm.vn/login.aspx` hiển thị `Service Unavailable / HTTP Error 503`, không có input đăng nhập. Đây là trang lỗi đang lưu trong phiên cũ, không phải bằng chứng dịch vụ vẫn đang ngừng ở mọi thời điểm sau đó.

Log `run-20261220-095421-bfe8df.jsonl` cho thấy 14:23 ngày 20/12 mất kết nối sau 578 tệp ký; phục hồi thất bại vì thiếu form đăng nhập. Hai lỗi ứng dụng: không phân loại trang 503 thành lỗi dịch vụ; các vòng sau dùng lại trang chưa đăng nhập và tính PERIOD_ERROR thành lượt lỗi tệp, sau ba lần chuyển nhầm sang chờ Token. Khi người dùng thử lại ngày 21/12, trang cũ vẫn không được thay bằng phiên mới.

## Thay đổi

- Nhận diện HTTP 502/503/504 bằng JavaScript trên trang đăng nhập và trang trả về sau click. Không dựa riêng vào URL để coi đã đăng nhập: cần menu hồ sơ thực sự hiện diện.
- Thiếu form sau thời gian chờ và hết lượt phục hồi nội bộ giữ phân loại lỗi kết nối; không để mất nguyên nhân qua PERIOD_ERROR.
- `Restart-CenmAuditConnectionSession` tạo phiên mới và xác nhận cửa sổ hồ sơ sẵn sàng trước khi tiếp tục. Mất kết nối trong bước này tiếp tục backoff tự động, không chạy Audit trên phiên chưa đăng nhập, không đếm thành lỗi Token.
- Chờ có backoff tối đa 60 giây và hủy được. Giữ cơ chế chờ thủ công khi CENM thực sự từ chối quyền Token; giữ journal, xác minh TC và phạm vi đã lưu.

## Kiểm tra

Đạt: `audit_service_recovery`, `login_service_dom`, `audit_permission_retry`, `audit_completion_retry`, `read_recovery_gate`, `regression`, `fresh_login`, `audit_signing_journal`, `scan_resume`, `audit_retry_controls`, `audit_single_browser_fallback`, `cenm_release_resources`; 37 kiểm thử Python office đạt. DOM fixture chỉ dùng data URL, không tạo phiên đăng nhập CENM cạnh tranh. Mô phỏng sáu lần đăng nhập lại vẫn 503, lần thứ bảy phục hồi: toàn bộ chờ tự động, chỉ tiếp tục Audit sau xác nhận phiên mới. Kiểm tra cả lỗi 503 sau click đăng nhập. Binary Audit có 24 và Scan có 16 tài nguyên nguồn khớp, SHA256 khớp.

## Triển khai

Đóng Audit 1.10.5 qua FormClosing; chờ worker 11252 kết thúc và nhả khóa tài khoản rồi đóng ứng dụng. Mở Audit 1.10.6 PID 21708; giữ cấu hình FirstYear=2025, LastYear=2026, Sections=12, Resume=true, MultiBrowser=false, Chrome. Không xóa dữ liệu, signing-journal hoặc báo cáo.

Worker mới PID 11028, log `run-20261221-131155-ad999c.jsonl`. 13:12:29 ngày 21/12: chính hồ sơ từng bị ngắt `20250222508155`, FileId `A226056C6A664D95B4698926A039DCC8` được xác nhận SIGNED sau tải lại 2002 ms; bộ đếm tăng từ 578 lên 579, Failed=0. Bốn mô-đun đã sửa trong worker đang chạy khớp nguồn. Đã xóa EXE/checksum/hướng dẫn Audit 1.10.5 và Scan 1.1.49 sau xác minh bản mới hoạt động.

13:13:48: worker 11028 còn sống và log cập nhật; tháng 2/2025 ở trang 28/39, Signed=585, Failed=0, PendingDossiers=0. Có 7 tệp ký mới kể từ mốc 578 trước khi sửa, chưa có READ_RETRY/AUDIT_PASS_INCOMPLETE hoặc kết quả ký thất bại trong log mới. Giữ mục tiêu mở để kiểm chứng tiếp kỳ đang dở.

13:19:42: trang 30/39, Signed=616, Failed=0, PendingDossiers=0. Đối chiếu 38 khóa RowId/FileId ký thành công trong log mới: không trùng nhau và không giao với các khóa đã ký thành công trong log lượt trước; mọi tệp đều có bước tải lại xác minh. Chính khóa tệp từng bị ngắt đã được xác nhận. Bằng chứng lưu tại `tests/results/audit-1.10.6-live-validation-20261221.json`. Đây là kiểm chứng tiếp tục đúng tiến độ, chưa phải bằng chứng kỳ hiện tại đã hoàn tất.

Chưa coi mục tiêu hoàn tất chỉ dựa vào kiểm thử giả lập, việc đóng gói hoặc một tệp ký thành công: đang kiểm chứng lượt ký thật đang dở. Ứng dụng không thể sửa dịch vụ HTTP 503 phía máy chủ; phần sửa là nhận diện đúng, tự phục hồi khi dịch vụ trở lại và không bỏ sót hồ sơ.
