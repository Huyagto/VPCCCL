# VPCC Office — chạy Python trong VS Code

```powershell
.\.venv\Scripts\python.exe office\main.py
```

Hoặc **Tasks: Run Task → VPCC Office: Python demo**. Chỉ chạy nguồn, không xuất EXE.

## Sửa PDF, xem kết quả rồi mới lưu

1. Nhập/chọn PDF trên máy hoặc mở PDF từ hồ sơ CENM.
2. Mở **Chỉnh sửa**, chọn chèn chữ/ảnh/ghi chú, xoay/xóa/trích/ghép/đổi thứ tự trang hoặc khoanh vùng xóa QR/chữ ký.
3. Bấm **Áp dụng vào bản nháp**. Kết quả hiện trên trang chính; chưa tạo tệp hoặc phiên bản database.
4. Dùng **Xem trang lớn** / `F11` để kiểm tra bản đang sửa. **Hoàn tác** / `Ctrl+Z` và **Làm lại** / `Ctrl+Y` thay đổi bản nháp, không đụng tệp gốc.
5. Hài lòng thì bấm **Lưu bản mới** / `Ctrl+S`. App mới tạo PDF và ghi một phiên bản SQLite. **Bỏ thay đổi** trả về bản gốc. Khi đổi tài liệu/đăng xuất/đóng app còn bản nháp, chọn Lưu, Bỏ hoặc Quay lại.

Bản nháp giữ trong RAM, có giới hạn 384 MB cho lịch sử; không tự phục hồi khi máy/app bị tắt đột ngột. Nếu tệp gốc thay đổi bên ngoài, app không ghi đè mà giữ bản nháp và báo lỗi. Chưa hỗ trợ sửa trực tiếp chữ có sẵn hoặc OCR.

**Lưu PDF gốc…** trong thẻ **In & lưu** xuất nguyên bản đã lưu đang chọn; không phải nút lưu bản nháp. Dùng **Lưu bản mới** trước nếu muốn xuất thay đổi. In/xem trước in sử dụng bản đang hiển thị, kể cả bản nháp chưa lưu.

## Tài khoản CENM và hồ sơ theo ngày

Màn hình đăng nhập có hai chế độ:

- **Tài khoản CENM trực tuyến**: nhập đúng tài khoản/mật khẩu CENM. App xác thực với `hcm.cenm.vn`, sau đó ánh xạ tài khoản trên máy theo tên CENM và đồng bộ mật khẩu băm. Không lưu mật khẩu rõ/PIN trong SQLite hoặc command line. Chrome tra cứu có hồ sơ tạm riêng; phiên được đóng khi đăng xuất.
- **Dữ liệu trên máy (ngoại tuyến)**: dùng tài khoản đã có để xem PDF/cache trên máy; không chứng minh mật khẩu hiện tại còn hợp lệ trên CENM. Lần đầu chưa có tài khoản có thể tạo quản trị ngoại tuyến, mật khẩu ít nhất 6 ký tự.

Tài khoản CENM đầu tiên trên kho hoàn toàn mới được tạo quản trị cục bộ; nếu kho đã có người dùng thì tài khoản CENM mới mặc định là nhân viên. Tài khoản trùng tên giữ vai trò cũ và không tự được mở khóa nếu quản trị đã khóa. Quyền trên CENM vẫn do máy chủ quyết định.

Sau đăng nhập trực tuyến, bảng **Hồ sơ CENM** mở cạnh trang PDF:

1. Nhập/chọn **ngày/tháng/năm**. App tự lấy mọi trang hồ sơ của ngày đó ở nền; có nút **Lấy hồ sơ** để làm mới.
2. Nhập **SCC, tên khách hàng hoặc số hồ sơ** để lọc nhanh, có hỗ trợ tìm tên không dấu. Ngày không có hồ sơ hiển thị danh sách trống; lỗi mạng không được coi là kết quả trống mới.
3. Chọn hồ sơ → chọn tệp đính kèm → **Mở PDF trên trang chính**. App đối chiếu ID hồ sơ, ID/tên/loại tệp trước khi bấm Xem File; không bấm nút upload/xóa/ký.
4. PDF gốc được cache khi chủ động mở; cùng nội dung/ID đã có sẽ được dùng lại. Chỉnh sửa PDF sau đó chỉ lưu khi bấm Lưu bản mới.

Cache hồ sơ và PDF CENM tách theo tài khoản. Bản sửa giữ chủ sở hữu của PDF CENM. Ngoại tuyến chỉ xem được ngày/tệp đã lưu của chính tài khoản. Chọn **Tra cứu CENM** để mở lại bảng; **Đăng nhập CENM…** quay về đăng nhập.

**Đóng CENMAudit/CENMScan trước khi mở một phiên tra cứu mới** để không giành phiên tài khoản với lượt ký/upload. App không tự dừng công cụ cũ. Nếu mở Scan/Ký số từ app, phiên tra cứu được đóng trước. Việc đọc trên CENM thật còn cần kiểm chứng với tài khoản/phiên thực tế; các kiểm thử tự động dùng dữ liệu giả lập và Chrome riêng.

## In không hiện lớp QR/chữ ký số

Mặc định **Ẩn QR / chữ ký số khi xem và in**, lưu tùy chọn theo tài khoản. Chỉ ẩn lớp ký số riêng (`/Sig` và QR trong lớp đó); không xóa nội dung trên tệp gốc. QR/chữ ký đã dính vào ảnh cần khoanh vùng. Chọn máy in, khoảng trang, số bản trong hộp thoại in. Dữ liệu in dựng thành ảnh tối đa 300 dpi, giữ tỷ lệ vừa vùng in.

Khoanh vùng xóa cho chọn nhiều vùng, phóng to, hoàn tác và áp dụng vị trí sang trang khác. **Áp dụng vào bản nháp** dựng toàn bộ bản nháp thành PDF ảnh đã xóa pixel vùng chọn; không mang theo OCR, biểu mẫu, tệp đính kèm hoặc chữ ký số điện tử. Chỉ **Lưu bản mới** mới ghi bản này ra đĩa. Mọi nội dung trong vùng khoanh đều bị xóa; không phục hồi nội dung bị QR che.

## Tài khoản, dữ liệu và dung lượng

Quản trị quản lý tài khoản và nút **Dung lượng**. Nhân viên sửa PDF/mở công cụ CENM; tài khoản chỉ xem được xem/in/xuất bản đã lưu và tra cứu CENM bằng phiên của mình.

Dữ liệu ở `%LOCALAPPDATA%\VPCCOffice-Python-Demo`: SQLite, `documents/`, `trash/`, `backups/`. PDF nhập tay dùng chung theo quyền; PDF/cache CENM tách tài khoản trong app. Không mã hóa toàn bộ database/PDF; quyền app không thay thế quyền Windows. Xem [SQLite và sao lưu](../docs/SQLITE.md).

Log chẩn đoán được kiểm tra ở nền tối đa một lần/ngày khi mở Python: giữ 30 ngày, mục tiêu 200 MB. **Dung lượng** cho dọn kết quả kiểm thử cũ: 14 ngày, mục tiêu 512 MB, chỉ dọn khi bấm nút. Giữ tệp hoạt động trong 48 giờ gần nhất và bỏ qua tệp khóa/đã đổi. Không dọn tài liệu, database, báo cáo, lịch sử/tiến độ/hàng đợi hoặc nhật ký chống ký trùng. CENM cũ vẫn dùng kho `CENMAudit/`, `CENMScan-backup/` riêng.

## Kiểm tra và cấu trúc

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -p "test_office_*.py" -v
```

`vpcc_office/ui/`: giao diện; `services/`: nghiệp vụ/bản nháp; `database/`: SQLite; `pdf/`: xử lý PDF; `integrations/`: kết nối CENM. Nguồn CENM cũ ở `legacy/cenm/`; C# demo cũ ở `office/legacy/dotnet/`.

Hai skill Codex đã thêm: `vpcc-qt-ui`, `vpcc-development`. Chúng ghi ngắn gọn cách điều hướng mã nguồn, yêu cầu bản nháp, giao diện và các kiểm tra cần chạy; không thay đổi quyền triển khai hoặc cho phép build EXE.
