# Audit 1.10.4 và Scan 1.1.49 — phục hồi cửa sổ hồ sơ

Ngày 19/12/2026: phát hành hai EXE trong `dist`, thay Audit 1.10.3 và Scan 1.1.48. Đóng Audit cũ qua FormClosing, chờ worker kết thúc rồi đóng cửa sổ; không dừng cưỡng bức worker đang xử lý. Xóa hai EXE cũ cùng checksum và hướng dẫn phiên bản cũ. Giữ VPCCOffice.exe và toàn bộ kho dữ liệu, lịch sử, cấu hình, tiến độ, signing-journal.

`Switch-CenmDossierWindow` tìm cửa sổ hồ sơ trước, sau đó mở lại từ mục menu CENM nếu thiếu. Không bấm lặp sau một click thành công trên cùng cửa sổ menu trong một lượt chờ. Timeout vẫn giữ kỳ chưa hoàn tất, hủy vẫn ngắt lượt chờ.

Kiểm tra đạt:

- `tests/dossier_window_recovery.ps1`: menu còn lại, cửa sổ có sẵn, phần tử stale, popup không mở, trang đăng nhập/nguồn khác, thiếu menu và hủy.
- `tests/cenm_release_resources.ps1`: đúng phiên bản assembly, SHA256, 24 tài nguyên nguồn Audit và 16 tài nguyên nguồn Scan khớp nguồn hiện tại.
- `tests/audit_single_browser_fallback.ps1`: binary mới giữ quy tắc một phiên, cấu hình phạm vi và tiếp tục.
- `tests/scan_resume.ps1`: tiếp tục đúng hồ sơ chưa hoàn tất bằng giả lập, không upload thật.
- Trước đóng gói: 37 kiểm thử Python office cùng page_idle/search_days đều đạt.

Đã mở Audit mới để thay ứng dụng cũ; không tự bắt đầu ký. Chưa kiểm chứng phần sửa trên CENM thật. Compiler Audit có cảnh báo CS0649 sẵn có tại `LaneView.PauseFile`.
