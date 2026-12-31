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

Không build EXE. Không dừng CENMAudit, không sửa lịch sử/tiến độ/nhật ký chống ký trùng và không gửi chữ ký trong lần thay đổi ngày 17/12/2026.

## Office 1.1.0 tích hợp Scan/Ký — 30/12/2026

Scan/upload và ký số được đưa vào các thẻ của Office bằng DLL nội bộ và host STA; không phụ thuộc EXE Scan/Audit rời. Ký một ngày hoặc khoảng ngày đầy đủ, lịch sử, tiến độ, Dừng/Hủy và các quy tắc chống gửi ký lặp được giữ nguyên. Các kho CENMAudit và CENMScan-backup hiện có được mở tại chỗ; không di chuyển hoặc xóa dữ liệu.

- 44 kiểm thử `test_office_*.py` đạt: PDF, tài khoản, SQLite, tra cứu, đường dẫn dữ liệu cũ/máy mới, cách ly phiên, thông tin nhạy cảm và vòng đời đóng Office. Tình huống tác vụ bắt đầu giữa lúc báo rảnh và nhận yêu cầu đóng được kiểm tra bằng fixture; host chỉ đóng sau khi rảnh lại. Có kiểm tra Chrome giữ tạm handle của PDF vừa tải.
- `tests/manual/review_office_modules.py` mở cả hai giao diện WinForms trong Office, kiểm tra HWND con có đúng cha Qt, chụp giao diện ở 1000×650 và 1360×1000, kiểm tra mutex và đóng phiên bình thường. Dữ liệu tạm; không bấm Bắt đầu ký/upload. Ảnh ở `tests/results/office-integrated-modules/`.
- `tests/cenm_release_resources.ps1` kiểm tra DLL không có executable entry point, không nhúng CSV/credentials và 26 resource nguồn khớp hash. `tests/audit_exact_day_ui.ps1` kiểm tra trực tiếp các picker dd/MM/yyyy, lưu/khôi phục phạm vi, khóa ngày khi chạy và tách tiến độ theo ngày/khoảng ngày.
- Các fixture `source_layout`, `audit_date_range`, `audit_exact_day`, `audit_single_browser_fallback`, `audit_completion_retry`, `audit_permission_retry`, `audit_plugin_failure`, `audit_tsa_recovery`, `audit_signing_journal`, `audit_retry_controls` đạt; không gọi ký/upload thật.
- Build Office chạy hai lượt tự kiểm tra EXE trên kho tạm: PDF/SQLite/Qt và mở/kiểm tra control nhúng/đóng mô-đun Scan/Ký. Manifest ghi kết quả, SHA256 EXE và DLL. ZIP chỉ chứa Office EXE, checksum, manifest và hướng dẫn; không có dữ liệu cá nhân.

Không ký hay upload hồ sơ thật để kiểm thử bản tích hợp. Quyền tài khoản, USB Token, phần mềm ký, mạng và máy chủ CENM vẫn cần được kiểm chứng trong vận hành thực tế. Không cam kết mọi lỗi bên ngoài ứng dụng đều bị loại bỏ. Việc ẩn hình chữ ký khi xem/in không sửa PDF gốc.

## Kho chung LAN 1.2.0 — 30/12/2026

Kiểm tra bằng dịch vụ HTTPS thật trên loopback với CA riêng và nhiều client: đăng nhập, PDF/phiên bản/tùy chọn/thùng rác/lịch sử chung; lưu hai bản nháp đồng thời; mất phản hồi Save và thử lại sau khởi động client không tạo trùng; giữ bản nháp khi mất mạng; máy khách không tạo SQLite làm kho chính; chặn quyền xem/ghi, thu hồi tài khoản và cách ly PDF CENM theo người dùng. Có kiểm tra Qt đọc/sửa/lưu qua facade kho chung. Khóa CENM còn sau khi khởi tạo lại API, chỉ chủ phiên giải phóng sau khi dừng.

Chuẩn bị dữ liệu thử giữ nguyên tài khoản, hash PDF và nguồn; sao chép signing-journal và bỏ qua credentials. Chứng thư không thuộc CA văn phòng bị từ chối. EXE được tự kiểm tra riêng cho PDF/SQLite, mô-đun native và hai client HTTPS. Chưa triển khai vào ổ chung thực tế vì đang chờ người dùng cung cấp đường dẫn thay cho Z:. Chưa kiểm chứng SMB, firewall, máy giữ kho hoặc hồ sơ/Token thật trên mạng văn phòng.

## Chọn nơi lưu, MSI và theo dõi máy 1.3.0

58 kiểm thử đạt, bao gồm màn hình thiết lập chọn thư mục qua worker, bản sao portable giữ tài khoản/nguồn, từ chối kho đã mất marker thay vì tự tạo kho trống, và nhật ký LAN ghi tài khoản/tên máy do client gửi/IP server quan sát. Không ghi PIN/mật khẩu vào lịch sử. Chọn lại nơi lưu đóng phiên hiện tại trước khi khởi động thiết lập mới.

MSI WiX có lựa chọn thư mục cài, EXE cố định tên trong thư mục cài, shortcut và shortcut mở lại thiết lập. Database/PDF không thuộc thành phần MSI, nên gỡ app không gỡ dữ liệu. Đã kiểm tra administrative extraction bằng msiexec (exit 0), hash EXE giải nén và tự kiểm tra PDF/SQLite/HTTPS của EXE đó (exit 0). Chưa coi administrative extraction là kiểm chứng đầy đủ cài/gỡ trên máy khác.

Người dùng đã chọn lại ổ Z. Bản app và snapshot dữ liệu được chuẩn bị tại Z:\VPCCOffice; cần chạy kích hoạt trên PC-SCAN để database mở trên ổ cục bộ máy giữ share. Không có quyền quản trị từ xa/WinRM nên chưa tự khởi chạy dịch vụ ở PC-SCAN; không tuyên bố đồng bộ live đã hoạt động chỉ từ bản sao trên SMB. Dữ liệu gốc và nhật ký ký được giữ nguyên.

## Dùng lại tài khoản CENM ngoài app — 1.3.1

Sau xác thực CENM bên ngoài, Scan/Upload và Audit nhận đúng tài khoản qua anonymous stdin pipe rồi ẩn toàn bộ khung tài khoản/mật khẩu bên trong. Thông tin dùng lại chỉ ở phiên Office, không nằm trong CLI, environment hoặc database; đổi tài khoản/đăng xuất/đóng app xóa bản giữ trong phiên theo best effort của runtime. Đăng nhập Office ngoại tuyến không được coi là đã xác thực CENM. PIN Token vẫn là bước riêng.

60 kiểm thử Office đạt; `tests/office_identity_ui.ps1` kiểm tra trực tiếp giao diện WinForms: giá trị tài khoản được truyền đúng, khung đăng nhập bị ẩn và không hiện lại sau đổi layout, Audit không ghi credentials dùng lại. Scan giữ nguyên credential cũ trên đĩa và không ghi/đổi nó trong chế độ Office identity. Hai mô-đun cũng được kiểm tra nhúng thực tế qua host STA với tài khoản fixture và đóng bình thường; không đăng nhập CENM, upload hoặc ký hồ sơ thật. Ảnh ở tests/results/office-integrated-modules.
