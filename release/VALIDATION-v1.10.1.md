# Audit 1.10.1 — xác nhận bản đang sử dụng

Đã triển khai `dist/CENMAudit-v1.10.1.exe` và chuyển lượt đang dở qua các điểm dừng giữa hồ sơ; không tạo lượt ký lại từ đầu. Bản cũ trong dist chuyển vào `CENMAudit/archive/Audit-before-1.10.1-20261212`.

Lượt cuối `run-7b25f427b48d469b89da4ffb98bf3d63`, Audit PID 18452: Chrome 2024 worker 17512, Brave 2023 worker 23864, Edge 2022 worker 19744. Cả ba phiên đã sẵn sàng, chạy Headless, phạm vi không chồng nhau. Tại 23:52:23: Chrome đọc 6 hồ sơ/6 tệp ký mới, Brave đọc 9 hồ sơ (đang gặp tệp đã ký), Edge đọc 2 hồ sơ/1 tệp ký mới; không có sự kiện thử lại/chưa hoàn tất trong khoảng kiểm tra khởi động cuối. Scan 1.1.48 vẫn chạy và phản hồi bình thường.

Các thử nghiệm, thống kê tốc độ, mức RAM và giới hạn suy luận: [BROWSER-PERFORMANCE-20261212.md](BROWSER-PERFORMANCE-20261212.md). Chứng cứ trạng thái cuối: `tests/results/final-browser-plan-active.json`. Cấu hình sửa được trong cùng giao diện Audit; thay đổi chỉ áp dụng khi bắt đầu lại, không thay phạm vi ký của worker đang chạy.

Các bộ kiểm tra đã qua: cấu hình trình duyệt/ID/phạm vi/đọc trước, nhập tiến độ cũ nửa năm theo tháng, tiếp tục chính xác hồ sơ đang dở, phân chia lượt đọc trước, journal chống ký lại khi mất xác nhận và kiểm tra quyền profile/chủ phiên. SHA256 EXE và 24 tài nguyên nhúng khớp nguồn. Nút Tạm dừng/Tiếp tục từng dòng đã kiểm tra trực tiếp, các dòng còn lại tiếp tục ký.

Không có phép đo năm trình duyệt cùng ký; Firefox và Opera đã có chữ ký thật được xác nhận song song Chrome trong các lượt riêng. Không tuyên bố Headless tự giảm RAM hay mẫu đo ngắn là tốc độ tối đa lâu dài.