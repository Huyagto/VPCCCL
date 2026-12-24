# CENMAudit 1.10.9

Theo yêu cầu luồng ký số: không có tệp hoặc nguồn PDF rỗng thì bỏ qua và tiếp tục, không yêu cầu tìm lại bản scan để hoàn tất lượt ký.

`SOURCE_FILE_EMPTY` vẫn ghi riêng trong AttachmentChecks, với `Source=EMPTY_SIGNING_SOURCE`, không tính là đã ký và không tăng FailedFiles. Kết quả này không phát ERROR, không đưa hồ sơ vào pending và không chuyển kỳ sang chờ thử lại. Hồ sơ nhiều tệp vẫn kiểm tra đầy đủ tên tệp; lỗi thật ở tệp khác không bị trạng thái bỏ qua che mất. Không chấp nhận kết quả lỗi cũ chỉ bằng cách đổi quy tắc resume: phải đọc lại và ghi kết quả mới. Giữ journal và các kiểm tra TC/PIN/quyền ký.

Đã kiểm tra:

- `tests/audit_plugin_failure.ps1`: bỏ qua nguồn rỗng, kỳ hoàn tất, không ghi nhận là đã ký; gọi verifier C# thật trong EXE; báo cáo lỗi cũ không được chấp nhận; hồ sơ có cả tệp rỗng và lỗi YTS thật vẫn thất bại.
- `tests/audit_empty_source_gate.ps1`, `tests/audit_signing_journal.ps1`: không gửi lại chữ ký cho nguồn rỗng, giữ journal và PIN guard.
- `tests/audit_completion_retry.ps1`, `tests/audit_permission_retry.ps1`, `tests/audit_service_recovery.ps1`, `tests/audit_retry_controls.ps1`, `tests/audit_single_browser_fallback.ps1`: đạt.
- 37 kiểm thử `test_office_*.py`: đạt.
- `tests/cenm_release_resources.ps1`: phiên bản, SHA256 và tài nguyên nguồn nhúng khớp bản dựng cuối.

Đã dừng bản 1.10.8 qua nút Dừng, đợi worker đóng trình duyệt và nhả khóa phiên, rồi mở bản 1.10.9. Chạy tiếp đúng thiết lập đã lưu 2025–2026, Resume=true, một trình duyệt Brave; không xóa tiến độ hay signing-journal. Kết quả chạy thật được kiểm tra riêng, không suy ra toàn bộ phạm vi đã hoàn tất từ kiểm thử giả lập.

Chạy thật 23/12/2026 01:13:38: hồ sơ `20250326747354`, tệp `0014-002299-2025-VB` được ghi `SOURCE_FILE_EMPTY`, `Source=EMPTY_SIGNING_SOURCE`, Error trống. Log `run-20261223-011305-67d589.jsonl` ghi `AUDIT_FILE_COUNTS`: Signed=844, AlreadySigned=3, Failed=0 và tiếp tục chuyển trang, không chờ khôi phục PDF. Bản dựng cuối còn kiểm tra trường hợp trộn tệp đã ký và nguồn rỗng không phát sinh REVIEW; đã đối chiếu lại tài nguyên nhúng và khởi động tiếp cùng phạm vi.

01:15:00, bản dựng cuối đang chạy với log `run-20261223-011423-aa2c0a.jsonl`; snapshot tháng 03/2025 xác nhận `State=completed`, `PendingDossiers=0`, `FailedFiles=0`, `Page=42`, `Total=42`. Worker tiếp tục phạm vi đã lưu; không khẳng định tất cả năm 2025–2026 đã ký xong.
