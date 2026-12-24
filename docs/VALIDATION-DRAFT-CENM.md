# Bản nháp PDF và tra cứu CENM — 17/12/2026

## Đã kiểm chứng

Toàn bộ 36 kiểm tra `test_office_*.py` đã đạt. Kho demo thực tế được nâng từ schema 1 lên 3 sau khi tạo backup; SQLite `quick_check` trả `ok`, giữ nguyên 1 tài khoản và nội dung 2 PDF đang có.

- Sửa PDF trả bytes trong RAM, cập nhật đúng nội dung trên `QPdfView`; kiểm tra pixel trước/sau chèn chữ và ảnh chụp `tests/results/office-draft-cenm.png` bằng Qt offscreen.
- Hoàn tác/làm lại và nhánh chỉnh sửa mới không làm tăng tệp hoặc sự kiện. Xóa vùng dùng đầu ra QBuffer trong RAM. Xem trang lớn dùng cùng tài liệu/bản nháp và trang hiện tại.
- Nút Lưu mới tạo một phiên bản và sự kiện `draft_saved`. Thử nguồn đổi ngoài app và lỗi SQLite: giữ bản nháp, không để lại PDF chưa đăng ký. Đóng/đổi tài liệu có lưu/bỏ/quay lại.
- Kiểm tra bổ sung luồng đóng cửa sổ: bấm Lưu trong hộp thoại rời tài liệu, giả lập lỗi ghi, xác nhận cửa sổ vẫn mở và bản nháp còn nguyên. Nhóm 6 kiểm tra bản nháp đã đạt sau bản sửa này.
- Đăng nhập trực tuyến chạy ở worker, trả kết quả qua Qt queued signals để SQLite và UI chỉ cập nhật ở luồng giao diện. Kiểm tra bằng tài khoản giả lập đã xác thực; không tạo tài khoản từ kết quả chưa xác thực.
- ChromeDriver thật chạy trên trang HTML mẫu riêng: điền đăng nhập, đổi ngày, đọc hai trang danh sách, chọn đúng hồ sơ/tệp, tải PDF bằng nút Xem File. Kiểm thử không gọi upload/xóa/ký hoặc đăng nhập tài khoản CENM thật.
- Widget ngày tự khởi động tra cứu, SCC/tên không dấu lọc danh sách, mở PDF trên trang chính. Kiểm tra worker, cache riêng tài khoản, tải trùng dùng lại và lưu PDF chỉ sau click Lưu.
- Trang đăng nhập công khai `https://hcm.cenm.vn/login.aspx` trả HTTP 200 và có đủ ba ID trường/nút mà adapter dùng, được kiểm tra không gửi tài khoản/mật khẩu.
- Hai skill `vpcc-qt-ui`, `vpcc-development` đã tạo dưới thư mục Codex skills của người dùng, đều đạt `quick_validate.py`.

## Chưa được chứng minh trên CENM thật

Chưa thực hiện đăng nhập có xác thực, đọc một ngày hồ sơ thực tế, tải/đối chiếu PDF thực tế bằng adapter mới. CENMAudit-v1.10.3 đang mở khi kiểm tra; mở phiên tài khoản khác có thể ngắt lượt ký. Adapter chủ động từ chối mở phiên mới khi công cụ CENM cũ đang mở. Người dùng đã được hỏi để dừng/đóng công cụ khi thuận tiện, không yêu cầu gửi mật khẩu vào chat.

Vì vậy, kiểm thử Chrome/trang mẫu chứng minh cơ chế DOM, paging, background work và download, không thay thế việc kiểm chứng quyền/phiên/dữ liệu của máy chủ thật. Mục tiêu vẫn cần bước kiểm tra trực tuyến sau khi có thể dùng phiên CENM an toàn.

## Lệnh kiểm tra

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -p "test_office_*.py" -v
```

Không build EXE. Không dừng CENMAudit, không sửa lịch sử/tiến độ/nhật ký chống ký trùng và không gửi chữ ký trong lần thay đổi này.
