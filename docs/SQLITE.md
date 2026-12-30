# SQLite của VPCC Office

Database giữ tại `%LOCALAPPDATA%\VPCCOffice-Python-Demo\office.sqlite3`. PDF vẫn nằm trong `documents/` hoặc `trash/` cạnh database; không đưa nội dung PDF vào BLOB.

## Dữ liệu đang quản lý

| Bảng | Nội dung |
| --- | --- |
| `users` | Tài khoản, mật khẩu băm có salt, vai trò, trạng thái khóa |
| `documents` | Đường dẫn tương đối, tên hiển thị, SHA-256, số trang, dung lượng, trạng thái, nhóm phiên bản và bản cha |
| `events` | Thao tác nhập/sửa/xóa vùng/thùng rác/khôi phục/xuất, lệnh in đã gửi qua hộp thoại in chính và quản lý tài khoản |
| `preferences` | Tùy chọn theo tài khoản, hiện có chế độ ẩn lớp ký số khi xem/in |
| `tool_runs` | Lần mở công cụ Scan/Ký số, PID và trạng thái khởi chạy |
| `cenm_accounts` | Ánh xạ tài khoản đã xác thực CENM, thời điểm xác thực; không lưu mật khẩu rõ |
| `cenm_lookup_days` | Ngày đã tra cứu và thời điểm đồng bộ, gồm cả ngày không có hồ sơ |
| `cenm_dossiers` | Hồ sơ theo tài khoản/ngày: SCC, tên, số hồ sơ, trang nguồn |
| `cenm_pdf_cache` | PDF gốc đã mở, ID hồ sơ/tệp CENM, SHA-256 và liên kết tài liệu để tránh tải trùng |

`tool_runs.launched` chỉ có nghĩa đã mở công cụ, không chứng minh upload/ký thành công. Hàng đợi, báo cáo, lịch sử CENM và nhật ký chống ký trùng vẫn dùng kho cũ; chưa nhập chúng vào SQLite.

App đọc danh mục từ database. Khi mở app hoặc bấm **Làm mới danh sách**, app đối chiếu các tệp trong kho để thêm PDF cũ/chép tay, cập nhật thông tin đã đổi và đánh dấu tệp không còn tồn tại. Lần đồng bộ đầu tiên coi PDF cũ là bản độc lập; không tự đoán quan hệ phiên bản trong lịch sử trước khi có database. Các phiên bản được tạo từ giờ có liên kết với bản cha và số thứ tự trong cùng nhóm. Nút **Lịch sử tài liệu** hiển thị tối đa 200 thao tác mới nhất trong nhóm; dữ liệu cũ hơn vẫn ở database.

## Nâng cấp và an toàn dữ liệu

Schema dùng `PRAGMA user_version`, hiện là 3: schema 2 bổ sung tài khoản/cache CENM, schema 3 bổ sung chủ sở hữu PDF CENM. Khi nâng từ database cũ, app dùng SQLite Backup API sao lưu trước nâng cấp tại `backups/migrations/schema-<version>-*.sqlite3`. Giữ nguyên tài khoản và mật khẩu băm khi chỉ nâng schema. Đăng nhập CENM thành công mới đồng bộ mật khẩu băm của đúng tài khoản đó. Database thuộc schema mới hơn sẽ bị từ chối mở để tránh hạ cấp nhầm.

Chỉnh sửa tương tác hiện là bản nháp trong RAM: không tạo PDF mới, không thêm `documents`/`events` khi chỉ áp dụng thay đổi, hoàn tác hoặc xem lớn. Bấm **Lưu bản mới** mới tạo một phiên bản cùng sự kiện `draft_saved`. Bản nháp kiểm tra SHA-256 nguồn trước khi lưu; nếu nguồn bị đổi bên ngoài thì giữ bản nháp, báo lỗi và không công bố tệp mới. Bản nháp chưa lưu không phục hồi sau khi thoát/crash; app hỏi lưu/bỏ/quay lại khi rời tài liệu.

`documents.cenm_owner_id` và cache CENM được giới hạn theo tài khoản. Bản sửa kế thừa chủ sở hữu từ PDF nguồn CENM. PDF nhập tay vẫn dùng chung theo quyền của văn phòng như trước. Quyền trong app không thay thế ACL Windows trên thư mục dữ liệu.

Kết nối bật foreign keys, WAL, `synchronous=FULL` và chờ khóa tối đa 15 giây. Không đặt database trên ổ mạng để nhiều máy cùng mở trực tiếp.

## Kho chung LAN từ Office 1.2.0

Khi có `office-connection.json` cạnh EXE, desktop dùng `services/shared.py` và dịch vụ HTTPS `server/api.py`. Chỉ máy giữ kho mở `VPCCOffice-data/office.sqlite3` trên ổ cục bộ; PDF nằm trong `documents/` của kho đó. Các desktop dùng bộ đệm riêng tài khoản để hiển thị; thiếu kết nối không được coi là lưu thành công hoặc tự tạo database riêng. Nhấn Làm mới để nhận thay đổi từ máy khác. Xem [cấu hình LAN](../office/LAN-SETUP.md).

Server kiểm tra session/vai trò cho mỗi thao tác, không nhận SQL hoặc đường dẫn filesystem từ máy khách. `lan_sessions` chỉ lưu hash token và thời hạn. `lan_requests` lưu mã, hash nội dung và kết quả nghiệp vụ để phát lại yêu cầu ghi khi mất phản hồi; save có định danh giữ qua lần thử lại/khởi động desktop. `lan_lease` giữ một phiên CENM toàn văn phòng và không tự hết hạn khi mất mạng. Không đưa mật khẩu CENM/PIN vào các bảng này.

Một giao dịch request bao gồm metadata, sự kiện và kết quả idempotency. Các context giao dịch service trở thành SAVEPOINT bên trong request. PDF đã lưu là bản bất biến; hai bản nháp cùng nguồn tạo hai phiên bản riêng thay vì ghi đè. Thùng rác trong chế độ LAN đổi trạng thái metadata, giữ tệp gốc tại chỗ để giao dịch không phụ thuộc một lần rename filesystem. File mới chưa commit không được tự công bố qua reconcile trên server; cần quản trị xử lý orphan sau sự cố, không tự quét xóa tệp.

Lệnh chuẩn bị kho chỉ sao chép sau khi giữ khóa nguồn Office/dịch vụ. Dùng SQLite Backup API và kiểm tra hash PDF; dữ liệu nguồn không bị xóa. Chứng thư nội bộ xác thực tên máy/IP qua CA riêng trong config. Khóa TLS và database được bảo vệ bằng ACL hệ điều hành. Không nhúng dữ liệu văn phòng hoặc chứng thư riêng của nơi triển khai vào gói phát hành.

Khi sửa/nhập PDF, app tạo tệp mới rồi ghi metadata và sự kiện trong một giao dịch SQLite. Nếu giao dịch thất bại, bản mới chưa được công bố sẽ được gỡ; thao tác chuyển thùng rác/khôi phục được đổi lại vị trí cũ nếu cập nhật database lỗi. Database và hệ thống tệp không có giao dịch chung: khi máy tắt giữa chừng, lần đối chiếu tiếp theo khôi phục danh mục từ tệp còn trên đĩa, nhưng thao tác cuối/quan hệ phiên bản có thể chưa được ghi đầy đủ.

Không ghi mật khẩu, PIN hay nội dung ghi chú/chữ vừa chèn vào `events`. Database và PDF không mã hóa; quyền ứng dụng không thay thế quyền truy cập tệp Windows. Dọn log chỉ đụng tệp chẩn đoán, không xóa database, bản sao lưu hoặc nhật ký nghiệp vụ.

## Sao lưu

Đóng app rồi sao lưu **toàn bộ** `%LOCALAPPDATA%\VPCCOffice-Python-Demo` để có cả database và các PDF mà nó tham chiếu. Các bản trong `backups/migrations` chỉ sao lưu database trước đổi schema, không phải bản sao lưu toàn bộ tài liệu. Không chép riêng `office.sqlite3` khi app đang chạy; WAL có thể chứa dữ liệu chưa checkpoint.
