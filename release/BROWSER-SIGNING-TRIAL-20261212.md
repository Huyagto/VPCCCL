# Thử ký thật trên nhiều trình duyệt, cùng tài khoản — 12/12/2026

Thử nghiệm riêng, giữ nguyên Audit 1.8.2 đang ký năm 2024 và Scan 1.1.48 đang chạy. Không thay EXE đang sử dụng, không đăng xuất Chrome chính. Các trình duyệt thử dùng hồ sơ tương lai khác tháng so với Chrome đang ký tháng 06.

## Kết quả đã xác nhận

| Trình duyệt phụ | Hồ sơ | Tệp | Kết quả |
| --- | --- | --- | --- |
| Brave / Chromium 159.0.8154.59 | 01/07/2024, 20240701526697, CC 005335 | 0014-005335-2024-VB.pdf | Một lần gửi ký, dấu TC còn sau tải lại độc lập |
| Edge 155.0.4283.62 | 01/08/2024, 20240801917914, CC 006121 | 0014-006121-2024-VB | Một lần gửi ký, dấu TC còn sau tải lại độc lập |
| Brave, trong lượt ba trình duyệt | 02/07/2024, 20240702620897, CC 005381 | 0014-005381-2024-VB | Một lần gửi ký, dấu TC còn sau tải lại độc lập |
| Edge, trong lượt ba trình duyệt | 02/08/2024, 20240802025501, CC 006139 | 0014-006139-2024-VB | Một lần gửi ký, dấu TC còn sau tải lại độc lập |

Brave bấm ký lúc 14:15:44 trong khi Chrome đang ký hồ sơ 20240605751484. Chrome xác nhận SIGNED cho chính hồ sơ đó lúc 14:16:00. Trong toàn lượt Brave 42,2 giây, Chrome hoàn tất hai hồ sơ và không có READ_RETRY.

Edge bấm ký lúc 14:20:23 trong khi Chrome đang ký hồ sơ 20240605762736. Chrome xác nhận SIGNED cho chính hồ sơ đó lúc 14:20:32. Trong toàn lượt Edge 42,4 giây, Chrome hoàn tất ba hồ sơ và không có READ_RETRY.

Đây là bằng chứng hai cặp Chrome + Brave và Chrome + Edge ký được cùng tài khoản. Không dùng các lần chỉ đăng nhập hoặc chỉ đọc làm bằng chứng ký. Mẫu nhỏ chưa chứng minh tốc độ hoặc độ ổn định khi chạy lâu.

## Lỗi phát hiện trong quá trình thử

- Một số lần đăng nhập mới hoặc sao chép phiên tới trình duyệt phụ nhận HTTP 401, nội dung `Chua dang nhap`, hoặc hộp thoại “Lỗi đường truyền”. Các lượt đó không gửi chữ ký.
- DNS của hcm.cenm.vn trả hai IPv4 160.25.208.28 và 160.25.208.30. Trình duyệt thử được ghim tới địa chỉ DNS hợp lệ mà tiến trình mạng của Chrome chính đang kết nối. Sau thay đổi này Edge ký thành công. Kết quả phù hợp với khả năng phiên phụ bị chuyển sang máy chủ không giữ phiên; chưa kiểm tra cấu hình phía CENM để xác nhận cơ chế.
- Đọc JSON từ ChromeDriver phải giải mã UTF-8 rõ ràng, tránh làm hỏng HTML/ngữ cảnh phiên. Cookie nguồn dạng host-only được giữ host-only ở đích. Ngữ cảnh và giá trị cookie được đối chiếu trong bộ nhớ, chỉ ghi kết quả đúng/sai.
- Sao chép giao diện đúng lúc Chrome hiện thông báo ký thành công có thể thất bại. Bản thử mới lấy snapshot ở ranh giới giữa hai hồ sơ bằng khóa Token hiện có, rồi nhả khóa trước khi mở phiên phụ để ký thử đồng thời.

## Phạm vi và bảo toàn dữ liệu

Script `tests/manual/Invoke-CenmBrowserSigningTrial.ps1` yêu cầu `-LiveSign`, giới hạn năm 2024, đối chiếu tài khoản lưu với lượt Chrome chính, kiểm tra RowID/FileID/tên tệp/số công chứng và trạng thái UNSIGNED trước khi ký. Tệp có TC được bỏ qua. Mỗi tệp thử chỉ gửi một yêu cầu; trạng thái chưa chắc chắn phải qua journal và tải lại để kiểm tra trước khi được thử tiếp.

Đường thử cố ý gọi một lần ký trực tiếp, vượt qua khóa tuần tự của ứng dụng trong phạm vi thử nghiệm. Cấu hình khóa của Audit đang chạy được giữ nguyên. Điều này kiểm tra khả năng thực tế của CENM/Token, không tự động bật chế độ ký nhiều trình duyệt trong sản phẩm.

Nhật ký chống ký lặp dùng cùng thư mục tài khoản `CENMAudit/signing-journal`; báo cáo xác nhận nằm trong `CENMAudit/BaoCao/CENMAudit-BrowserTrial-*.csv`. Bằng chứng riêng từng lượt ở `tests/results/browser-sign-*/`: result.json, log, các snapshot target/receipts có phiên bản `.s*.json`. Đọc snapshot bằng Read-CenmStatusSnapshot, không suy ra chưa có snapshot chỉ vì đường cơ sở không tồn tại.

Thông tin đăng nhập/PIN được giải mã từ DPAPI trong bộ nhớ; không đưa vào tham số tiến trình, báo cáo hay Git. Profile thử riêng được giữ tại máy; không dùng profile cá nhân.

## Lượt ba trình duyệt

Hai trình duyệt phụ đợi nhau chuẩn bị xong tệp riêng rồi mới cùng chờ Chrome bắt đầu ký. Brave gửi lệnh lúc 14:23:21.812, Edge lúc 14:23:21.856, cách nhau khoảng 44 ms; cả hai đều quan sát Chrome đang ký hồ sơ 20240606845810. Các RowID/FileID của ba trình duyệt khác nhau.

Brave xác nhận SIGNED lúc 14:23:33.959, Edge lúc 14:23:34.761. Chrome xác nhận SIGNED cho đúng hồ sơ đang chồng lấp lúc 14:23:35.054. Hai tệp phụ đều giữ dấu TC sau tải lại độc lập; mỗi tệp có đúng một lần gửi ký trong receipt. Chrome hoàn tất ba hồ sơ trong khoảng thử khoảng 51 giây, không có READ_RETRY. Số ba hồ sơ Chrome là cùng một khoảng quan sát, không cộng thành sáu.

Bằng chứng: các lượt có Date 02/07/2024 và 02/08/2024 trong `tests/results/browser-sign-*/result.json`, snapshot receipts và sự kiện TRIAL_SIGN_OVERLAP. Barrier thuộc `tests/results/three-browser-9e48d9c112b7481da6ef9521b656a675`.

Một lượt ba trình duyệt trước đó bị hủy trước khi gửi ký vì Brave chụp đúng thông báo thành công của Chrome; Edge không gửi lệnh khi bên còn lại chưa sẵn sàng. Nhật ký có thể ghi SIGN_UNCONFIRMED bảo thủ ngay trước bước click bị chặn; không được coi là một chữ ký thử thành công. Journal sẽ yêu cầu kiểm tra TC trên máy chủ trước khi cho gửi lại.

Kết luận: đã chứng minh ký thật đồng thời trên Chrome + Brave + Edge bằng cùng tài khoản trên máy này. Chưa đo đủ mẫu để kết luận tốc độ tăng bao nhiêu hoặc ổn định hàng giờ. Các lỗi khởi tạo ban đầu và việc đăng nhập mới đôi lúc khiến Chrome đọc lại cần được tính vào thiết kế ứng dụng; không tuyên bố mọi cách mở nhiều trình duyệt đều ổn định.
