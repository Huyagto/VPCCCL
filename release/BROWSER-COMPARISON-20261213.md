# So sánh trình duyệt ký TC trên máy đang dùng — 13/12/2026

## Một trình duyệt, đăng nhập độc lập

Đã ký thật và tải lại xác nhận TC cho 60 tệp: mỗi trình duyệt có hai lượt hợp lệ, tổng 12 tệp. Lượt đầu Chrome → Brave → Edge → Firefox → Opera; Firefox lỗi khởi tạo đã sửa và đo bù sau Opera. Lượt hai đảo Opera → Firefox → Edge → Brave → Chrome. Dùng cùng tài khoản, cùng hàng hồ sơ 2020 còn dở, từng trình duyệt chạy riêng, không chép phiên đăng nhập từ trình duyệt khác. Scan vẫn chạy nền.

| Trình duyệt | Tệp TC mới | Tệp/phút | RAM riêng trung bình (MB) | Trung vị chờ TC (ms) |
|---|---:|---:|---:|---:|
| Chrome | 12 | 5,91 | 486,7 | 5.570 |
| Opera | 12 | 5,78 | 606,0 | 5.595 |
| Edge | 12 | 5,66 | 491,5 | 5.958 |
| Firefox | 12 | 5,53 | 797,1 | 5.649,5 |
| Brave | 12 | 5,10 | 498,7 | 6.014,5 |

RAM là tổng PrivateMemory cây tiến trình xử lý (PowerShell, driver và trình duyệt), không phải RAM toàn hệ thống hay riêng một tab. Tốc độ tính tổng TC xác nhận / tổng thời gian từ lần đọc hồ sơ đầu tiên đến TC cuối cùng trong mỗi lượt; loại thời gian khởi động/khôi phục vị trí. Các tệp kế tiếp khác nhau về nội dung/kích thước; không ký lại cùng một tệp để đo. Mỗi mẫu nhỏ, không phải xếp hạng phổ quát hay cam kết tốc độ.

Chrome đứng đầu trong hai mẫu này và dùng ít RAM nhất trong cách đo toàn lượt ký. Chênh lệch Chrome–Opera nhỏ, chưa đủ kết luận bản thân engine nhanh hơn với mọi tệp. Không có bằng chứng Brave ký nhanh hơn hoặc tiết kiệm RAM hơn Chrome trong ứng dụng này. Quảng cáo giảm RAM khi duyệt nhiều website không chứng minh tốc độ ký TC: [bài đo của Brave](https://brave.com/blog/brave-outperforms-other-browsers/) có tải thử khác CENM.

Trung vị chọn/tải hồ sơ khoảng 2,9–3,0 giây, chờ TC khoảng 5,6–6,0 giây và tải lại xác minh khoảng 1,8–2,2 giây. Đây là các phần thời gian lớn; không bỏ xác nhận TC hay journal để làm đẹp số đo.

## Lỗi thiết lập đã sửa

Firefox ban đầu không mở được do đặt quyền thư mục profile lần thứ hai đòi SeSecurityPrivilege. Đổi sang đọc/ghi riêng ACL quyền truy cập bằng DirectoryInfo, không động vào quyền kiểm toán; thêm kiểm tra gọi lặp lại. Sau sửa, hai lượt Firefox đã xác nhận 12 TC. Firefox dùng thiết lập truy cập mạng cục bộ đã cấu hình, không gửi lệnh cấp quyền CDP vốn không được GeckoDriver hỗ trợ.

Các lượt hợp lệ không có READ_RETRY, STARTUP_RETRY, PASS_INCOMPLETE hay SIGN_UNCONFIRMED. Một số lượt Brave/Opera có thông báo đóng cửa sổ trong bước logout sau khi đã dừng: CENM đóng cửa sổ con; ứng dụng tiếp tục đóng phiên và trình duyệt. Không tính thông báo cleanup đó thành lỗi ký, cũng không tuyên bố mọi log đều không có cảnh báo.

## Một Chrome với nhiều tab

Đã kiểm tra hai tab trong cùng một phiên WebDriver, không ký CENM: xen thao tác chuyển tab của hai luồng làm luồng A đọc tab B 10/10 lần. Khóa thứ tự chuyển tab + thực thi cho kết quả đúng 10/10. Chứng cứ tests/results/chrome-window-isolation-*/result.json. Đây là kiểm tra cô lập điều khiển, không phải đo tốc độ ký. [Selenium mô tả việc đổi cửa sổ bằng handle](https://www.selenium.dev/documentation/webdriver/browser/windows/).

Vì vậy không cho hai luồng hiện tại tự ký qua cùng phiên điều khiển/tab đang chọn. Có thể thiết kế bộ điều phối riêng để khóa thứ tự; phép kiểm tra này không khẳng định mọi cách dùng nhiều tab đều thất bại.

## Phiên bản kiểm tra

Chrome 158.0.8127.109; Brave 159.1.101.63; Edge 155.0.4283.62; Firefox 162.0; Opera 142.0.6098.32. Sử dụng driver phù hợp đã có trên máy. Không suy từ thử một phiên sang khả năng chạy đồng thời cả năm.

## Chứng cứ

- tests/results/standalone-browser-comparison-20261213.json: số liệu tổng và đường dẫn từng block.
- tests/results/standalone-comparison-r1-810920846de7434baa5ece897a1a6acb: lượt đầu và lỗi Firefox ban đầu.
- tests/results/standalone-comparison-r11-15705da42eb446d8ad4ec9884d6a5ba9: Firefox đo bù sau sửa.
- tests/results/standalone-comparison-r2-9ceedebf82fc43efab319d05e14deb8b: lượt đảo thứ tự.
- Mỗi block có worker.jsonl, summary.json và memory.json. TC mới chỉ đếm AUDIT_SIGN_PHASES/SIGNED; không lấy tổng lịch sử được nhập.
- Nhật ký ký chống gửi lại và báo cáo tiến độ giữ chung trong CENMAudit, không tạo lịch sử riêng làm mất kết quả thử thật.
## Hai phiên Chrome riêng: đã thử ký thật và dừng vì lỗi

Dùng bộ điều phối thử nghiệm có kiểm soát của 1.10.1 trong thư mục lưu trữ, cùng một tài khoản, hai Chrome profile tách biệt nhận 09/2020 và 10/2020. Không đưa bộ điều phối này trở lại bản phát hành. Mục đích là kiểm tra việc đổi tất cả phiên phụ sang cùng engine Chrome có loại lỗi chia sẻ phiên cũ hay không.

Sau **226,9 giây quan sát**, tổng **21 TC mới** được xác nhận; xuất hiện lỗi đường truyền, timeout và AUDIT_PASS_INCOMPLETE với hai hồ sơ chưa xác nhận. Đã dừng thử nghiệm sớm, chờ ranh giới hồ sơ và lưu tiến độ. Windows xác nhận có **hai tiến trình Chrome gốc**, không phải một Chrome dùng lượng RAM của một phiên. RAM riêng trung bình **1.103,8 MB**, đỉnh **1.240,6 MB**.

Tốc độ thô 5,55 TC/phút của khoảng này không dùng để kết luận engine chạy chậm hơn: phiên 10/2020 còn đọc nhiều hồ sơ đã ký, khác mẫu một trình duyệt gồm các tệp chưa ký kế tiếp. Kết quả quan trọng là lỗi vẫn xảy ra với hai Chrome, nên chưa có cơ sở áp dụng lại phương án chia sẻ phiên. Thử nghiệm không bao phủ mọi thiết kế có thể có, ví dụ bộ điều phối khác hoặc hai lần đăng nhập hoàn toàn độc lập.

Chứng cứ: tests/results/two-chrome-sessions-52cf4bcb871f4b1e8bfe86b1f2fe6a91/summary.json, events.json, memory.json; manifest run-1b9f352eb61642b6afa052743d2b74f6. Hai worker 19404 và 16400 đã dừng.

### Khôi phục sau thử nghiệm

Dùng một Chrome đăng nhập độc lập để kiểm tra lại hai hồ sơ 20201001006427 và 20201001006507. Cả hai hiện có SignatureStatus=SIGNED, Error trống; PendingDossiers của 10/2020 đã về 0. Không bỏ qua hồ sơ lỗi hay xóa journal để tiếp tục. Chứng cứ nằm trong báo cáo tiến độ tháng 10/2020 cùng tài khoản và lượt recovery standalone-comparison-r30-*; lượt phục hồi này không đưa vào bảng so sánh cân bằng 60 tệp ở trên.