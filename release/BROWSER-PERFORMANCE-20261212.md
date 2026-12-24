# Đo ký nhiều trình duyệt — Audit 1.10.1, 12/12/2026

> Cập nhật 13/12: phương án này đã ngừng áp dụng trong 1.10.2 vì các phiên phụ lỗi khi chạy lâu. Các mẫu đo ngắn dưới đây được giữ để tra cứu, không chứng minh độ ổn định dài hạn. Xem [bản sửa](VALIDATION-v1.10.2.md).

Máy đang chạy Scan đồng thời. Đếm tệp ký mới từ sự kiện AUDIT_SIGN_PHASES/SIGNED trong đúng khoảng đo, sau xác nhận TC; không lấy tổng bộ đếm lịch sử. RAM là tổng PrivateMemory của cây tiến trình Audit, không phải RAM toàn hệ thống. Mỗi lượt khoảng hai phút, phạm vi hồ sơ và trạng thái khởi động khác nhau; đây là số đo tại máy này, không phải cam kết tốc độ hay xếp hạng trình duyệt.

| Cấu hình | Tệp mới / giây đo | Tệp/phút | RAM riêng TB / đỉnh (MB) | Sự kiện thử lại/chưa hoàn tất |
|---|---:|---:|---:|---:|
| Ba trình duyệt ký, cửa sổ ẩn | 16 / 122,9 | 7,81 | 1.867,9 / 1.918,2 | 0 |
| Một Chrome ký, Headless | 10 / 122,0 | 4,92 | 555,9 / 575,4 | 0 |
| Một ký + hai đọc trước, Headless | 11 / 122,9 | 5,37 | 1.430,5 / 1.479,9 | 0 |
| Ba trình duyệt ký, Headless | 17 / 124,6 | 8,19 | 1.981,9 / 2.046,1 | 0 |
| Hai ký + một đọc trước, Headless | 8 / 124,0 | 3,87 | 1.490,7 / 1.565,0 | 3 |

Ba ký đạt khoảng 1,66 lần một ký trong hai khoảng quan sát này. Không đủ cơ sở nói Headless giảm RAM: lượt ba Headless dùng nhiều RAM hơn lượt ba cửa sổ ẩn. RAM hệ thống trống thấp nhất ở lượt ba ký khoảng 771 MB; không tự mở cả năm trình duyệt trên máy này để tránh tạo thêm áp lực bộ nhớ.

Lượt hai ký + một đọc trước có READ_RETRY (lỗi đường truyền), AUDIT_PASS_INCOMPLETE và READ_RETRY (timeout). Tiến độ được giữ để chạy tiếp. Không quy toàn bộ chênh lệch tốc độ cho vai trò đọc trước vì tải máy/chất lượng kết nối khác nhau. Một ký + hai đọc trước chỉ tăng một tệp trong mẫu ngắn, chưa chứng minh lợi ích ổn định. Với nhiều hồ sơ chưa ký, chọn ba dòng ký như người dùng yêu cầu; vẫn hỗ trợ cấu hình đọc trước khi cần.

## Firefox và Opera: thử ký thật cùng tài khoản

- Firefox: lượt thành công đầu xác nhận 1 chữ ký; lượt tiếp theo xác nhận 3, cả ba có hoạt động ký chồng thời gian với Chrome. Chrome tiếp tục và xác nhận 7 hồ sơ trong lượt thứ hai; không có read-retry ở Chrome trong lượt này.
- Opera: xác nhận 3 chữ ký, cả ba có hoạt động ký chồng thời gian với Chrome; Chrome xác nhận 24 hồ sơ, không có read-retry trong lượt này.
- TC được đọc lại từ CENM sau tải lại, kết quả ghi CSV và nhật ký chống gửi lại dùng chung tài khoản. Các phép thử dùng hồ sơ 2023 thuộc phạm vi đã cho phép.
- Các lượt thiết lập ban đầu đã lỗi: Firefox do callback khác ngữ cảnh trang; Opera do driver/chế độ giao thức và mở cửa sổ con. Đã sửa ngữ cảnh Firefox, dùng OperaDriver W3C và khởi tạo trong một cửa sổ cho Opera, rồi mới có các kết quả thành công trên.
- Không so thời gian tổng 101,5 giây Firefox với 292,3 giây Opera như tốc độ thuần: các lượt có số hồ sơ bỏ qua và thời gian chờ chồng với Chrome khác nhau. Chưa đo năm trình duyệt cùng ký, chưa có cơ sở kết luận nhanh hơn ba.

## Bản 1.10.1 và kiểm tra

Cấu hình riêng từng dòng: Chrome/Brave/Edge/Firefox/Opera, Ký TC hoặc Đọc trước, khoảng năm/tháng, bật/tắt và Headless. Cho phép nhiều dòng cùng trình duyệt; từ chối phạm vi ký chồng nhau, ID trùng và mục tiêu đọc trước không hợp lệ. Đọc trước chỉ đọc, không nhập PIN/ký.

Nút Tạm dừng/Tiếp tục đã thử trực tiếp trong giao diện: tạm dừng Brave 15 giây, Brave ký thêm 0 tệp, Chrome và Edge mỗi bên ký thêm 1. Tiến độ và journal giữ nguyên qua các lần đổi cấu hình; lịch sử cũ 2022 theo nửa năm được nhập vào tháng đúng ngày, không dùng nhầm số trang nửa năm.

Đã qua: audit_browser_plan, audit_split_year_resume, audit_resume, audit_reader_bounds, audit_signing_journal, audit_lane_lifecycle. 24 tài nguyên PS/C# nhúng trong EXE khớp mã nguồn đã kiểm tra; SHA256 EXE khớp tệp phát hành.

Cấu hình cuối theo yêu cầu: Chrome ký 2024, Brave ký 2023, Edge ký 2022, cả ba Headless. Dữ liệu và trình duyệt portable/driver giữ dưới CENMAudit cạnh dist. Không thay đổi lượt Scan đang chạy.

## Chứng cứ trên máy

- `tests/results/browser-bench-*/summary.json`, `memory.json`, `events.json`: số đo và các sự kiện theo khoảng giờ.
- `tests/results/firefox-live-trial-3.txt`, `firefox-live-trial-4.txt`, `opera-live-trial-single-root.txt`: kết quả ký thật.
- `tests/results/independent-lane-pause.json`: kiểm tra nút tạm dừng riêng.
- `CENMAudit/BaoCao/CENMAudit-BrowserTrial-*.csv`: báo cáo tệp thử; journal chống gửi lại giữ cùng dữ liệu ứng dụng.
- `CENMAudit/browser-plan.user-requested.json`: cấu hình ba năm người dùng chọn; `browser-plan.json` là cấu hình dùng khi chạy.
Trạng thái cuối đã xác minh tại 23:52:23: cả ba worker đúng năm, Chrome 6 tệp ký mới, Brave đã đọc 9 hồ sơ, Edge 1 tệp ký mới; 0 sự kiện thử lại/chưa hoàn tất trong khoảng khởi động cuối. Chi tiết trong tests/results/final-browser-plan-active.json.
