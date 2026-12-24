# Audit 1.9.0 — chế độ ký dùng hằng ngày, 12/12/2026

Đã cài và khởi động `dist/CENMAudit-v1.9.0.exe` trên máy đang dùng. Một cửa sổ Audit quản lý ba worker ký Chrome, Brave, Edge. Chế độ nhiều trình duyệt và tiếp tục lượt đang dở được lưu trong preferences. Audit 1.8.2 đã đóng sau điểm dừng giữa hai hồ sơ; EXE cũ được chuyển vào `CENMAudit/archive/Audit-1.8.2-20261212`.

## Kiểm tra trước khi chạy thật

- `tests/audit_multibrowser.ps1`: phạm vi được giao, sửa lén phạm vi, tháng chồng lấp, tài khoản khác, danh tính tiến trình điều phối, danh sách trình duyệt cho phép, khóa đúng các tháng rời nhau, cú pháp worker — đạt.
- `tests/audit_signing_journal.ps1`: journal trước click, phản hồi thất lạc không gửi lại ngay, hai lần đọc UNSIGNED trước khi cho thử lại, đã báo thành công không gửi lại, TC hoàn tất journal, journal lỗi chặn phát lại, giữ dấu đã thử PIN — đạt; dùng fixture.
- `tests/audit_resume.ps1`: dừng giữa lượt, tiếp tục đúng trang và hồ sơ, giữ CSV/bộ đếm, đánh dấu hoàn tất — đạt; dùng fixture.
- `tests/audit_single_token.ps1`: đường chạy một trình duyệt vẫn giữ khóa đọc/ký độc quyền, chặn sai hồ sơ, giải phóng khóa khi lỗi/hủy — đạt; dùng fixture.
- Build bằng `release/build-audit.ps1`: thành công, EXE có SHA256 cạnh tệp. Không ghi đè EXE đang chạy.

## Chuyển lượt 2024 đang chạy

Phiếu triển khai: `CENMAudit/deployments/1.9.0-1ced1f3d68554f2b82eba701129b5008/deployment.json`.

Audit cũ PID 12392, worker 10272. Đã chờ khóa Token giữa hai hồ sơ rồi gọi đúng nút Dừng của cửa sổ cũ. Đợi worker thoát, bảng điều khiển bật lại nút Bắt đầu ký, sau đó mới đóng ứng dụng cũ và mở 1.9.0 với yêu cầu tiếp tục đã được người dùng cho phép. Không dừng Scan 1.1.48.

Log cũ `CENMAudit/logs/run-20261212-094330-97cef6.jsonl`: cuối cùng đã lưu hồ sơ 20240911471158, bộ đếm 228 tệp ký mới lúc 22:10:00; nhả khóa phiên tài khoản lúc 22:10:03. Log Chrome mới: tệp đầu tiên xác nhận SIGNED tại hồ sơ 20240911471826, bộ đếm tăng lên 229 lúc 22:10:37. Đó là tiếp tục giữa tháng 09, không mở lại từ đầu năm. Các tháng 01–08 giữ trạng thái hoàn tất và bộ đếm trên giao diện.

## Các tiến trình và phạm vi thực tế

Audit mới PID 20540; manifest `CENMAudit/MultiBrowser/run-b0fb88a3bd494cef9e06acff04809f2b/run.json`:

| Trình duyệt | Worker | Phần việc |
| --- | --- | --- |
| Chrome | 24528 | 09/2024, sau đó 12/2024 |
| Brave | 23404 | 10/2024 |
| Edge | 10188 | 11/2024 |

Chrome đăng nhập một lần, ghim hcm.cenm.vn vào địa chỉ DNS hợp lệ 160.25.208.28. Brave và Edge lấy cùng ngữ cảnh/cookie trong bộ nhớ, giữ host-only và UTF-8, cùng địa chỉ máy chủ; không tự đăng nhập mới. Chrome giữ phiên đến khi hai worker còn lại xong. Khôi phục phiên phụ lấy lại phiên Chrome đang sống. Không lưu cookie, mật khẩu hay PIN vào manifest.

Worker kiểm tra manifest thuộc tài khoản đúng, tiến trình điều phối còn sống và đúng thời điểm khởi động, phạm vi khớp với hàng đợi, và không có tháng giao cho hai trình duyệt. Khóa tháng chỉ lấy đúng những tháng được giao. Đường ký phụ dùng khóa theo tài khoản/hồ sơ/tệp; Chrome giữ khóa đọc/ký cũ để lấy snapshot ở ranh giới an toàn. Cả ba giữ nguyên kiểm tra hồ sơ/tệp, TC và journal chống phát lại.

## Bằng chứng đang ký thật

- Chrome: `run-20261212-221007-5a06bf.jsonl`.
- Brave: `run-20261212-221015-8b0078.jsonl`, sự kiện MULTI_BROWSER_SESSION_READY xác nhận đúng tài khoản lúc 22:10:25.
- Edge: `run-20261212-221015-c3fee5.jsonl`, sự kiện tương tự lúc 22:10:23; hồ sơ đầu 20241101003997 xác nhận SIGNED lúc 22:11:23.

Cả ba đã có nhiều hồ sơ liên tiếp xác nhận SIGNED bằng kiểm tra TC sau khi tải lại, CSV tiến độ được ghi riêng từng tháng và journal dùng chung tài khoản. Các con số chụp tại thời điểm kiểm tra nằm trong `tests/results/audit190-deployment-validation.json`; không coi số liệu fixture là chữ ký thật.

`tests/results/audit190-ui-labels.json` đọc các nhãn của chính cửa sổ đang chạy: tháng hoàn tất còn nguyên, tháng 09/10/11 có bộ đếm, trạng thái Brave/Edge hiện trong cùng giao diện, nút Dừng hoạt động, Bắt đầu ký bị khóa khi chạy. Danh sách lịch sử vẫn dùng phân trang hiện có. Không cần mở các cửa sổ trình duyệt để theo dõi.

Hướng dẫn hiện tại: `dist/HUONG-DAN-CENM-1.9.0.txt`. Kết quả này xác nhận thiết lập và vận hành thật; không quy đổi mẫu ngắn thành cam kết tốc độ hoặc độ ổn định hàng giờ.
