# Kho dữ liệu Office dùng chung qua LAN

Từ 1.3.0, EXE và MSI đều mở màn hình chọn nơi lưu khi khởi chạy lần đầu. Không cần chọn đường dẫn trước khi build app. Chọn **Máy này giữ kho chung nhiều máy** trên máy giữ dữ liệu để chuẩn bị và khởi chạy dịch vụ, hoặc **Kết nối kho chung** trên các máy khác và chọn tệp `office-connection.json`. Có thể mở lại từ **Trợ giúp → Nơi lưu dữ liệu**. MSI chọn nơi cài chương trình; nơi lưu dữ liệu được chọn riêng trong app.

Quản trị có màn hình **Tài khoản và máy đã sử dụng**: đăng nhập/đăng xuất và thao tác ghi với tài khoản, tên máy được client gửi, IP do server quan sát và thời gian server. Lịch sử PDF cũng ghi máy thực hiện. Không coi tên máy là bằng chứng phần cứng hoặc danh tính Windows đã xác thực.

Office 1.2.0 dùng một dịch vụ HTTPS để nhiều máy cùng truy cập database SQLite trên **ổ đĩa cục bộ của máy giữ kho**. Dữ liệu đặt cạnh EXE, nhưng máy khách không mở SQLite trực tiếp qua ổ mạng. Tài khoản, quyền, PDF, phiên bản, thùng rác và lịch sử được kiểm tra trên máy dữ liệu. Không có tính năng tự chuyển sang kho riêng khi mất mạng.

## Chuẩn bị trên máy giữ thư mục chung

Ví dụ máy giữ kho có thư mục cục bộ `D:\Office`, được chia sẻ thành `\\MAY-KHO\Office`. Thay các đường dẫn bằng vị trí thực tế. Thực hiện trên chính máy giữ thư mục, đóng Office và các phiên CENM trước khi sao chép.

```powershell
.\VPCCOffice-v1.3.0.exe --prepare-shared --folder 'D:\Office' --source "$env:LOCALAPPDATA\VPCCOffice-Python-Demo" --share-path '\\MAY-KHO\Office' --legacy-root 'D:\VPCCCL'
.\VPCCOffice-v1.3.0.exe --serve --folder 'D:\Office'
```

Lệnh đầu sao chép database bằng SQLite Backup API và xác minh SHA256 các PDF; giữ nguyên dữ liệu nguồn. Sao chép các thư mục báo cáo, tiến độ và nhật ký ký cũ nếu `--legacy-root` có dữ liệu. Không sao chép PIN, mật khẩu CENM, browser profile hoặc worker đang chạy. Kho đích đã tồn tại sẽ bị từ chối ghi đè. Thông tin kiểm chứng ở `VPCCOffice-data/migration.json`.

Chứng thư TLS riêng của văn phòng được tạo khi chuẩn bị. `office-connection.json` chỉ có địa chỉ, chứng thư công khai và đường dẫn dùng chung; không chứa mật khẩu. Database và khóa TLS nằm trong `VPCCOffice-data`, được giới hạn quyền NTFS cho tài khoản chạy dịch vụ, SYSTEM và Administrators. Không cấp quyền đọc thư mục này cho mọi người. Người dùng chỉ cần đọc EXE/config và quyền phù hợp trên `VPCCOffice-cenm`. Quyền Office không thay thế quyền Windows trên thư mục.

Nếu Windows chặn kết nối, quản trị cấu hình firewall **TCP 8765, LocalSubnet, mạng Private/Domain** trên máy giữ kho. Không mở cổng ra Internet. Nên giữ địa chỉ/tên máy ổn định. Máy giữ kho cần chạy lại dịch vụ sau khi khởi động Windows; dịch vụ hiện chạy theo tài khoản đã khởi chạy, chưa cài Windows Service hay lịch tự khởi động.

## Trên các máy sử dụng

Mở `\\MAY-KHO\Office\VPCCOffice-v1.3.0.exe`. App đọc config cạnh EXE, đăng nhập tài khoản đã sao chép lên kho chung. Thanh trạng thái ghi địa chỉ kho chung. Nhiều máy có thể chỉnh sửa các bản nháp và lưu thành những phiên bản riêng; không ghi đè bản gốc. Máy khách chỉ giữ bộ đệm PDF để hiển thị trong hồ sơ Windows của người đó. Nhấn **Làm mới danh sách** để nhận thay đổi từ máy khác.

Chế độ **Kho chung và tra cứu CENM** yêu cầu mật khẩu hiện tại đăng nhập được cả kho Office và CENM. Chế độ chỉ kho chung dùng tài khoản Office; Scan/Ký đăng nhập CENM riêng trong mô-đun như trước. Không coi đăng nhập kho chung là bằng chứng đã xác thực CENM.

Mỗi lần chỉ một phiên tra cứu/Scan/Ký CENM trong văn phòng. Khóa dùng chung được lưu bền vững; mất mạng hoặc khởi động lại dịch vụ không tự mở khóa. Nếu máy đang ký gặp sự cố, quản trị cần xác minh phiên đó đã dừng và bảo toàn signing-journal trước khi xử lý khóa. Không xóa nhật ký để chạy lại.

## Sao lưu, chuyển máy và giới hạn

Đóng các phiên Office/CENM và dừng dịch vụ trước khi sao lưu toàn bộ `VPCCOffice-data`, `VPCCOffice-cenm` và config. Không chỉ sao chép tệp SQLite đang chạy; WAL có thể chứa giao dịch chưa checkpoint. Chuyển máy giữ kho cần cấu hình lại địa chỉ, chứng thư và quyền Windows; không chỉ đổi tên EXE. Chứng thư máy chủ có hạn 397 ngày, cần quản trị chuẩn bị thay thế trước khi hết hạn.

Đường dẫn tới thư mục scan đầu vào bên ngoài app cần hợp lệ trên máy đang upload. Các bản nháp chưa bấm Lưu vẫn là bản làm việc riêng trong RAM, không tự khôi phục sau crash. Chưa kiểm chứng mạng, quyền chia sẻ, USB Token hoặc hồ sơ thật của văn phòng chỉ bằng các fixture HTTPS/SQLite.
