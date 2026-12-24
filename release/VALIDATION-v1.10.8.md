# Audit 1.10.8 — giữ lỗi YTS và chặn gửi lại với nguồn rỗng

## Bằng chứng

Hồ sơ `20250326747354`, FileId `E92584833EFD45DB8299F4FDFC721C0E`, tên `0014-002299-2025-VB`. Lượt 1.10.6 mất mã YTS Error 1 trong CSV và thử lặp. Lượt 1.10.7 đang chạy ngày 22/12 đã giữ PLUGIN_ERROR và chờ thủ công, nhưng chưa có phần chặn nguồn rỗng trong binary đó.

Tra cứu chỉ đọc ngày 22/12: xác minh tài khoản bằng đăng nhập thật, lọc đúng ngày 26/03/2025 ở chế độ Tất cả được CENM cho phép, chọn đúng hồ sơ và khớp FileId từ mô hình GridX. Không upload/xóa/ký để chẩn đoán. Bản tải từ nút Xem File có 0 byte; trạng thái Chrome tải hoàn tất. Đọc đúng dịch vụ nguồn mà CENM dùng trước khi ký cũng trả inputLength=0, không có businessError. Bằng chứng tại `tests/results/cenm-file-diagnostics-20261222/` gồm attachment-identities, chrome-download-state, payload-evidence và signing-source-evidence JSON. Không kết luận PDF cache `YTS Log/plugin.pdf` là tệp lỗi vì nó không khớp được ID này.

Lần tìm bản gốc trên phần ổ Z đọc được chưa có ứng viên và gặp một lỗi đọc mạng; không coi đây là bằng chứng bản gốc không tồn tại ở nơi khác. Chưa sửa hay thay thế tài liệu trên CENM.

## Thay đổi và kiểm tra

- Giữ mã/chi tiết YTS trong log, trạng thái tệp và CSV; lỗi rõ ràng không còn bị đổi thành SIGN_UNCONFIRMED rồi tự gửi lại.
- Với journal chưa xác nhận, giữ thời gian chờ, kiểm tra TC hai lần và hạn chế PIN cũ; bổ sung đọc nguồn trước khi gửi lại. Nguồn rỗng trả SOURCE_FILE_EMPTY mà không bấm Token. Nguồn chưa xác minh gây phục hồi kết nối; không ký. Nguồn được khôi phục chỉ được đi tiếp qua quy trình thông thường.
- Giữ schema journal phiên bản 1 và dữ liệu cũ. TC được máy chủ xác nhận vẫn có ưu tiên cao nhất và không gửi lại.
- Lỗi nguồn được truyền qua tệp/hồ sơ/kỳ đến thông báo chờ thủ công; không đánh dấu kỳ hoàn tất giả.

Đạt: audit_empty_source_gate, audit_plugin_failure, audit_signing_journal, audit_completion_retry, audit_permission_retry, audit_service_recovery, audit_retry_controls, audit_single_browser_fallback, cenm_release_resources; 37 kiểm thử Python office. Binary Audit 1.10.8 có 24 tài nguyên nguồn khớp; Scan 1.1.50 giữ nguyên, 16 tài nguyên khớp. SHA256 khớp tệp phát hành. Compiler có cảnh báo CS0649 sẵn có của LaneView.PauseFile.

## Trạng thái mục tiêu

22:29 ngày 22/12: binary 1.10.8 PID 23556, worker 14616, giữ phạm vi 2025–2026, Resume và lựa chọn Brave đang lưu. Log `run-20261222-222854-bab53c.jsonl` ghi AUDIT_SOURCE_EMPTY_BLOCKED cho đúng hồ sơ/tệp, báo SOURCE_FILE_EMPTY và chuyển sang chờ thủ công ngay vòng đầu. Không có AUDIT_SIGN_PHASES cho tệp này trong lượt mới: không gửi lại chữ ký khi nguồn vẫn rỗng. CSV giữ nguyên thông báo CENM_SOURCE_EMPTY; giữ 844 tệp ký mới, 3 tệp đã ký và 1 tệp chưa hoàn tất trong kỳ. Các mô-đun worker khớp mã nguồn; bằng chứng `tests/results/cenm-file-diagnostics-20261222/live-guard-1.10.8.json`.

Đã xóa EXE/checksum/hướng dẫn Audit 1.10.6 và 1.10.7 trong dist sau khi xác minh 1.10.8 hoạt động; Scan 1.1.50 và dữ liệu giữ nguyên.

Mục tiêu khắc phục hoàn toàn chưa đạt: còn phải có dữ liệu PDF đúng trên CENM cho tệp đang trả rỗng. Đã yêu cầu đường dẫn bản gốc để tiếp tục đối chiếu. Không suy việc chặn lệnh ký hoặc kiểm thử đạt thành việc đã khôi phục tài liệu; không sửa hồ sơ thành hoàn tất giả.
