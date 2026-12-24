# Audit 1.10.2 — Ngừng áp dụng chia sẻ phiên nhiều trình duyệt

## Lỗi đã xác minh

Phiên Edge năm 2022 bắt đầu báo trang CENM chưa tải xong sau 60 giây lúc 00:02:32 ngày 13/12/2026. Phiên Brave năm 2023 báo timeout lúc 00:03:47, sau đó khôi phục không lấy được tài khoản từ phiên nguồn (`Active source account was not ready for session capture`). Hai phiên thử lại ba lần rồi chờ xử lý thủ công lúc 00:06:25–00:06:28. Chrome chính vẫn chạy nhiều giờ và hoàn tất năm 2024. Các phép đo ngắn trước đó không chứng minh được độ ổn định chạy dài hạn.

Theo yêu cầu “khắc phục hết lỗi hoặc không áp dụng cách này”, bản 1.10.2 chọn ngừng áp dụng cách chia sẻ phiên: một Chrome đăng nhập và xử lý lần lượt các tháng. Không khẳng định mọi lỗi đường truyền của CENM sẽ biến mất.

## Thay đổi đang áp dụng

- Không hiển thị/bật cấu hình nhiều trình duyệt; cài đặt cũ MultiBrowser=true được bỏ qua khi tải. Lệnh tiếp tục không bật lại chế độ cũ.
- Đường gọi hàng ký nhiều trình duyệt bị chặn; worker không tạo AheadReaders hoặc ConfiguredReaders và loại bỏ biến môi trường chia sẻ phiên/đọc trước. Chỉ một Chrome Headless chạy, không mở cửa sổ.
- Giữ khoảng năm, chia tháng, lịch sử, báo cáo, dấu hoàn tất và journal chống gửi lại. Lượt đã chuyển sang 2022–2024: hàng còn chờ chỉ gồm các tháng 2022–2023; 12 tháng 2024 hoàn tất không đưa vào hàng ký lại.
- Dừng bản cũ ở ranh giới hồ sơ, chờ worker thoát và đóng cửa sổ cũ trước khi mở bản mới. Audit 1.10.1 đã đưa vào CENMAudit/archive/Audit-before-1.10.2-20261213. Trong dist chỉ còn Audit 1.10.2 và Scan 1.1.48.

## Bằng chứng thực tế

Audit 1.10.2 PID 1088, worker 6840, duy nhất Chrome 16584 trong cây tiến trình. Lượt đo 10:36:50–10:39:53 ngày 13/12: **16 tệp ký mới / 183 giây**, **5,25 tệp/phút**, **0 sự kiện thử lại/chưa hoàn tất**. RAM riêng trung bình 556,7 MB, đỉnh 597 MB. Đây là khoảng đo tại máy này, không phải cam kết tốc độ lâu dài.

Kiểm tra cuối 10:40:28: **23 tệp ký mới kể từ khởi động**, PIN đã tự gửi, 0 sự kiện thử lại/lỗi/chưa hoàn tất; đúng một trình duyệt Chrome Headless. Scan PID 21688 vẫn phản hồi bình thường, không thay đổi lượt Scan.

Chứng cứ: tests/results/single-browser-recovery-active.json; tests/results/browser-bench-recovery-single-2022-2024-*/summary.json, memory.json, events.json; CENMAudit/logs/run-20261213-103554-131373.jsonl. Bộ đếm ký mới lấy từ AUDIT_SIGN_PHASES/SIGNED, không lấy tổng lịch sử được nhập.

## Kiểm tra hồi quy

- audit_single_browser_fallback: kiểm tra trực tiếp EXE phát hành chặn đường ký đồng thời, worker không tạo reader; cài đặt cũ bật MultiBrowser không tái bật chế độ đó, năm 2022–2024 và resume vẫn giữ.
- audit_single_token: giữ khóa đọc/ký mới đúng hồ sơ, từ chối sai ID, nhả khóa khi hủy/lỗi.
- audit_resume: dừng giữa phần, chạy lại tại trang đã lưu và chỉ mở hồ sơ còn lại.
- audit_split_year_resume: lấy kết quả đã ký/không tệp từ lịch sử nửa năm đúng tài khoản, đưa về tháng đúng ngày và không dùng sai số trang.
- audit_signing_journal: mất xác nhận không gửi lại mù, ACK không ký lại, journal lỗi chặn gửi; giữ bảo vệ nhập PIN.
- audit_browser_plan: các kiểm tra định dạng dữ liệu cũ vẫn qua, để đọc tương thích dữ liệu lưu trước; chức năng nhiều trình duyệt không còn được bật trong ứng dụng.
- SHA256 EXE khớp tệp phát hành; 24 tài nguyên PS/C# nhúng khớp mã nguồn kiểm tra.

Hướng dẫn hiện tại: dist/HUONG-DAN-CENM-1.10.2.txt. Báo cáo thử nhiều trình duyệt ngày 12/12 được đánh dấu đã thay thế, giữ để tra cứu nguyên nhân quyết định.