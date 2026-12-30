DEMO HIỆN TẠI ĐÃ CHUYỂN SANG PYTHON. Chạy trong Terminal VS Code: .\.venv\Scripts\python.exe office\main.py — xem office/PYTHON-DEMO.md. Hướng dẫn C#/PowerShell/EXE bên dưới là bản trước.

VPCC OFFICE: mo dist/VPCCOffice.exe. Huong dan tai office/README.md. Ban nen tang co tai khoan noi bo, phan quyen, quan ly PDF va mo Scan/Ky so hien co.

# VPCCCL - CENM Scan

Ứng dụng Windows chọn nhiều thùng hồ sơ và upload PDF lên CENM theo Số CC.

## Sử dụng

- Mở bản EXE mới nhất trong `dist`, nhập tài khoản/mật khẩu trên client.
- Để thêm nhanh, bấm **Chọn nhiều thùng**, chọn thư mục cha rồi tích vào các thư mục THÙNG muốn thêm. Có nút **Chọn tất cả / Bỏ chọn**; không cần nhập số thùng. Chương trình kiểm tra toàn bộ thư mục/PDF trước khi tạo các dòng; tối đa 200 thùng mỗi lần. Vẫn có thể bấm từng dòng để chọn một thùng.
- Có thể chọn thư mục ngày để quét tất cả nhóm bên dưới. **Kiểm tra thùng còn sót** đối chiếu các thùng với lịch sử trên máy. Khi theo dõi thư mục ngày, app phát hiện thùng mới trong cả nhóm có sẵn và nhóm mới, chờ PDF ổn định khoảng 10 giây rồi tự xếp hàng. Với thùng đã có từ trước, dùng **Kiểm tra thùng còn sót** để chọn thùng cần xếp hàng.
- Sau khi chọn, bấm **Bắt đầu** riêng tại dòng muốn chạy hoặc bấm **Xếp hàng** các dòng còn lại.
- Trạng thái hiển thị ngay trong cột **Thao tác**; rê chuột để xem chi tiết.
- Cột **STT** đánh số các dòng. Tích cột **Chọn**, rồi bấm **Bắt đầu đã chọn** để xếp hàng nhiều thùng hoặc **Hủy đã chọn** để hủy nhiều thùng đang chạy/đang chờ. Có nút **Chọn tất cả / Bỏ chọn**; thùng không được tích giữ nguyên trạng thái. Các thùng vẫn chạy tuần tự theo thứ tự danh sách.
- Nút xám khi chưa có đủ tài khoản, mật khẩu, thư mục và PDF hợp lệ. Khi chạy, dòng khóa nút; thành công hiện **Hoàn thành**, lỗi cho **Thử lại**.
- Mỗi tài khoản chỉ có một worker và một phiên Chrome CENM hoạt động. Trong lúc một dòng chạy, có thể bấm **Xếp hàng** cho các thùng khác; chúng tự chạy tuần tự sau khi worker trước logout, đóng Chrome và giải phóng token.
- Có thể bấm **Hủy** tại dòng đang chạy. Chương trình không gửi thêm file mới, nhưng vẫn chờ CENM xác nhận file vừa gửi để tránh tải trùng. File đã lưu và số đếm được giữ lại.
- Trước khi gửi, chương trình kiểm tra văn bản đính kèm. File đúng đã tồn tại sẽ được bỏ qua; nếu CENM vẫn hiện cảnh báo đè file, chương trình chọn **Không đồng ý** và xác minh lại thay vì ghi đè.
- Nếu quét hết khoảng ngày của thùng mà vẫn còn PDF chưa tìm thấy hồ sơ, chương trình tự dò thêm **ngày kế tiếp** theo Số CC. Lượt kiểm tra cuối ghi nhớ và quay lại đúng ngày của từng hồ sơ.
- Khi gặp lỗi kết nối/HTTP 500/“chưa khai báo kết nối”, chương trình đóng popup, thử logout, chuyển tab lỗi sang trang trắng để dừng vòng popup, xóa cookie rồi đăng nhập lại và trở về đúng ngày, trang, dòng. Popup tái xuất hiện được xử lý trong vòng lặp có giới hạn nên không làm treo ứng dụng. Không gửi lại thao tác upload/xóa chưa xác nhận.
- Chrome chạy ẩn; dùng **Xem Chrome / Ẩn Chrome** ở dòng đang xử lý. Nút này bị khóa ở dòng chưa chạy, đang xếp hàng hoặc đã kết thúc để không mở nhầm Chrome của thùng khác.
- Dùng **Lịch sử thùng** để lọc theo số thùng/thư mục, kết quả và khoảng ngày. Nút **Bỏ lọc** khôi phục toàn bộ danh sách.

## Ký Token TC với CENMAudit

Mở `dist/CENMAudit-v1.10.6.exe`.

Audit cho chọn **một trình duyệt ký**: Chrome, Brave, Edge, Firefox hoặc Opera. Từng trình duyệt đăng nhập độc lập; không chép phiên từ trình duyệt khác, không tự mở phiên đọc trước. Chế độ ký đồng thời vẫn bị khóa vì thử hai Chrome đã tái hiện lỗi đường truyền.

**Chrome được giữ làm mặc định cho năm 2020**, chia theo tháng và bật **Tiếp tục lượt đang dở**. Lịch sử các năm khác và năm 2024 hoàn tất được giữ nguyên. Mỗi trình duyệt đã có hai lượt đo hợp lệ (12 TC mới), tổng 60 TC: Chrome 5,91 tệp/phút, Opera 5,78, Edge 5,66, Firefox 5,53, Brave 5,10. Mẫu đo không dùng cùng tệp để ký lại và không phải cam kết tốc độ lâu dài.

Trình duyệt chạy Headless; theo dõi trạng thái ngay trong Audit. Xem [hướng dẫn](../dist/HUONG-DAN-CENM-1.10.14.txt), [số đo và giới hạn](../release/BROWSER-COMPARISON-20261213.md) và [xác nhận bản đang chạy](../release/VALIDATION-v1.10.14.md).

LỊCH SỬ VÀ TIẾN ĐỘ
Mở Lịch sử ký. Mặc định là Tất cả lịch sử và tiến độ, không còn chỉ mở một CSV hoặc ẩn các hồ sơ đã ký. Dữ liệu gồm báo cáo trong CENMAudit/BaoCao và các lượt đang dở/đã hoàn tất trong CENMAudit/progress.

Chọn năm 2020 để xem lịch sử đã nhập từ ổ Z. Có thể kết hợp tháng, trạng thái ký, tiến độ đang dở/hoàn tất và ô tìm theo số hồ sơ, số CC, tên tệp hoặc nội dung lỗi. Bỏ lọc đưa các bộ lọc về mặc định.

Mỗi dòng là một tệp đính kèm, hoặc hồ sơ chưa có tệp. App hiển thị 50 dòng mỗi lần; bấm Xem thêm hoặc cuộn để tải tiếp. Tên dài được rút gọn; nhấp đúp để xem đầy đủ. Khi có cập nhật từ lượt đang ký, trang đầu tự cập nhật nếu bạn chưa chọn hoặc cuộn sâu; nếu đang đọc/chọn, nút Làm mới báo có cập nhật và giữ nguyên phần bạn đang xem.

Dữ liệu trùng giữa báo cáo và tiến độ được hợp nhất theo hồ sơ/tệp, ưu tiên kết quả mới nhất. Kết quả ký riêng của một tệp không xóa lịch sử các tệp khác trong hồ sơ. Hồ sơ đã có chữ ký không bị coi là còn chờ đối chiếu PDF.

KÝ RIÊNG TỆP CHƯA KÝ HOẶC KÝ LỖI
Lọc Chưa ký, Chưa ký xong, Ký chưa xác nhận/thất bại hoặc Token bị từ chối. Tích đúng tệp rồi bấm Ký riêng các tệp đã chọn. Có thể chọn nhiều tệp qua các trang/bộ lọc. Tệp đã ký bị khóa chọn; trước khi ký, app vẫn đọc lại trạng thái hiện tại trên CENM và bỏ qua tệp đã có dấu TC.

Khi lượt chính đang chạy, app hỏi chuyển sang ký riêng: chờ giữa hai hồ sơ, lưu tiến độ và đóng phiên của lượt chính, ký riêng các tệp đã chọn qua một Chrome, rồi tự tiếp tục phạm vi cũ. Hai lượt không ký đồng thời. Nếu bạn bấm Dừng trong thao tác ký riêng, app không tự chạy tiếp lượt chính.

Báo cáo ký riêng lưu riêng với tên CENMAudit-KyRieng-*.csv. Trạng thái tác vụ lưu trong CENMAudit/retry-jobs; không có mật khẩu/PIN trong tệp tác vụ. Nếu tệp đã chọn không còn hoặc tên bị trùng, app ghi lỗi; không ký tệp khác thay thế. Với lịch sử cũ chỉ ghi kỳ theo năm, app dùng ngày hồ sơ hợp lệ để tìm trong tháng tương ứng.

TIẾN ĐỘ ĐÃ ĐỒNG BỘ TỪ Z
Khi chọn năm trên màn hình chính, app hiện tiến độ đã lưu trước khi bấm chạy. Năm 2020 giữ các tháng 01–08 đã hoàn tất và tháng 09 đang dở tại trang 21. Lượt 2022 cũ lưu theo hai nửa năm; app nhận diện hai phần này khi chọn năm 2022. Nút Tiếp tục lượt đang dở giữ nguyên chức năng bỏ qua các phần/hồ sơ đã xác nhận trong lượt đó.

Lịch sử đã được nhập về D, không phụ thuộc việc ổ Z còn kết nối. Báo cáo gốc trên Z và bản sao lưu nhập dữ liệu được giữ nguyên. Không chép đè thông tin đăng nhập hoặc PIN.

KÝ TC VÀ DỮ LIỆU
Một trình duyệt xử lý lần lượt các tháng trong phạm vi đã chọn. Chỉ ký tệp chưa ký; xác nhận đúng ID hồ sơ, ID/tên/loại tệp, dấu X duy nhất và dấu TC sau khi tải lại. Không còn đối chiếu nội dung PDF/OCR. Báo cáo và nhật ký chống gửi lại chữ ký dùng chung tài khoản; mỗi tháng chỉ có một worker sở hữu.
Audit và YTS.Plugin cùng chạy quyền thường để tự nhập PIN. PIN chỉ gửi tới bản YTS đã phê duyệt trong lượt ký đang hoạt động; tệp đã ký không ký lại.
Dữ liệu nằm trong CENMAudit cạnh dist. Khi chuyển máy, đóng app và mang theo cả hai thư mục; thông tin đăng nhập/PIN mã hóa Windows cần nhập lại khi đổi tài khoản Windows hoặc máy.


Mã nguồn: `powershell -NoProfile -ExecutionPolicy Bypass -File .\legacy\cenm\CENMAudit.ps1 -FromYear 2022 -ToYear 2022 -SignOnly`. Cung cấp thông tin qua `-ReadCredentialFromStdin`; không đưa mật khẩu/PIN vào dòng lệnh. Đóng gói bằng `release/build-audit.ps1`.

## Lịch sử

Scan đọc và ghi lịch sử tại `CENMScan-backup\history` trong thư mục ứng dụng (hiện tại là `Z:\VPCCCL\CENMScan-backup\history`), dùng ngay các bản ghi có sẵn tại đây.
Khi mở EXE trong `dist`, ứng dụng lấy thư mục `CENMScan-backup` ở thư mục cha của `dist`; khi chạy mã nguồn, lấy thư mục cạnh `cenm_history.ps1`.
Không tự lấy lịch sử từ ổ C hoặc đường dẫn ổ Y cũ. Có thể chỉ định thư mục khác bằng biến môi trường `CENM_HISTORY_DIR`.
Lịch sử gồm số thùng, thư mục, thời gian bắt đầu/kết thúc, số PDF và kết quả.
Chỉ ghi **Hoàn tất** sau khi upload và kiểm tra thành công. Lỗi giữ lại số PDF đã lưu;
phiên bị tắt đột ngột hiển thị **Bị gián đoạn**. Chạy lại cùng thùng tạo bản ghi mới.
Lần hủy được ghi là **Đã hủy**. Nếu mất kết nối đúng lúc CENM đang nhận file cuối,
trạng thái là **Đã hủy (chưa xác nhận)** và nút chạy lại bị khóa để tránh gửi trùng.
Các lần chạy từ bản có tính năng lịch sử sẽ tự động được ghi nhận; báo cáo cũ không tự nhập vào.

Dữ liệu JSON giữ lại khi đổi bản EXE. Các lượt chạy mới tiếp tục ghi vào cùng thư mục lịch sử.
Không cần cài database. Các máy truy cập cùng thư mục này dùng chung các bản ghi lịch sử.
Không lưu mật khẩu trong lịch sử; tùy chọn ghi nhớ đăng nhập dùng mã hóa Windows riêng.

## Bỏ qua PDF đã lưu và kiểm tra hồ sơ đã ký

Scan **1.1.48** đối chiếu tên PDF, loại văn bản và dấu hiệu đã lưu trên CENM trước khi gửi. PDF hợp lệ đã có được bỏ qua; nhóm `_1`, `_2` đầy đủ cũng được nhận diện. Nếu đã có tệp nhưng chưa xác minh đúng, app báo kiểm tra và không xóa, không tải lại hay ghi đè tệp cũ. Nếu CENM báo trùng sau bước đối chiếu, app vẫn chọn **Không đồng ý** và xác minh lại.

Lỗi `Replace` khi lưu lịch sử không phải thao tác thay PDF trên CENM. Lịch sử mới được ghi thành snapshot riêng rồi mới công bố; không cần thay thế hoặc xóa file lịch sử đang bị khóa. App chỉ hiển thị bản cập nhật hợp lệ mới nhất của mỗi lượt, kể cả khi file cũ chưa dọn được. Khi sao lưu/di chuyển, giữ nguyên toàn bộ thư mục lịch sử.

Audit **1.4.1** tối ưu **Chỉ ký Token (TC)** cho hồ sơ đã ký: đọc các dấu TC trong một lượt từ bảng tệp, bỏ qua thao tác chọn/ký lại từng tệp đã được xác nhận. Hồ sơ đã lưu đủ chữ ký theo đúng tài khoản được bỏ qua ngay từ danh sách ở lượt sau. Lần đọc hồ sơ mới tránh ép tải lại lần hai khi đã theo dõi được yêu cầu tải đúng dòng và trang đã ổn định; thiếu bằng chứng sẽ dùng cách kiểm tra đầy đủ. Chọn chạy lại từ lịch sử khi tệp trên CENM đã thay đổi. `SIGNED_GRID` và `SIGNED_CACHE` trong `AttachmentChecks.Source` cho biết nguồn xác nhận; `AUDIT_DOSSIER_TIMING` trong log ghi thời gian xử lý.

## Danh sách dài và tải thêm

Scan **1.1.44** và Audit **1.3.56** chỉ tải **50 dòng lịch sử** ban đầu. Cuộn tới cuối hoặc bấm **Xem thêm** để tải phần kế tiếp. Đọc tệp và lọc lịch sử chạy ở nền; đổi bộ lọc sẽ hủy yêu cầu cũ. Bộ lọc vẫn tìm trên toàn bộ lịch sử, kể cả phần chưa mở. Lịch sử Scan ưu tiên các bản ghi vừa cập nhật.

Danh sách báo cáo Audit thêm **20 báo cáo** mỗi lần; không bỏ các báo cáo còn lại. Tên tệp dài được rút gọn trong bảng, nhấp đúp hồ sơ để xem nội dung đầy đủ. Tích chọn được giữ khi tải thêm và đổi bộ lọc; **Chọn phần đã tải** chỉ chọn các dòng đang có trong bảng, **Bỏ chọn** xóa toàn bộ lựa chọn.

Danh sách thùng còn sót của Scan hiện **50 thùng** mỗi lần. Chi tiết nhật ký phiên ký Audit ban đầu hiện **100 dòng gần nhất**; bấm **100 dòng trước** hoặc **Mới nhất** để xem phần cần đọc. Khi đang xem trang nhật ký cũ, tiến độ mới không kéo màn hình về cuối.

## Di chuyển ứng dụng và dữ liệu

Từ Scan **1.1.43** và Audit **1.3.55**, dữ liệu ứng dụng mặc định lưu cạnh thư mục `dist`:

- `CENMScan-backup`: lịch sử Scan, tài khoản đã mã hóa, cấu hình, hàng đợi, log, driver và các tệp chạy được giải nén từ EXE.
- `CENMAudit`: báo cáo, bộ nhớ kiểm tra, tài khoản/PIN đã mã hóa, trạng thái Token, log, driver và worker.
- Mỗi ứng dụng có thư mục `temp` riêng cho Chrome, PDF tải xuống và tệp biên dịch tạm. Hồ sơ Chrome được dọn sau khi đóng phiên.

Đóng ứng dụng trước khi di chuyển. Chép cùng lúc `dist`, `CENMScan-backup` và `CENMAudit` sang cùng một thư mục cha mới rồi mở EXE trong `dist`. Ứng dụng tự lấy đường dẫn theo vị trí mới, không cần AppData hoặc thư mục Temp cũ trên ổ C. Chrome, PowerShell và phần mềm USB Token vẫn dùng bản đã cài trên Windows.

Tài khoản và PIN vẫn mã hóa bằng Windows. Khi đổi máy hoặc tài khoản Windows, cần nhập lại và chọn ghi nhớ; lịch sử và báo cáo vẫn dùng được. Không đổi sang lưu mật khẩu/PIN dạng văn bản.

## Build và kiểm tra

`powershell -ExecutionPolicy Bypass -File release/build.ps1`

Version hiện tại: **1.1.48**, sửa trực tiếp trên mã nguồn khớp EXE **v1.1.2**.
Giữ giao diện, Chrome chạy ẩn, nút Xem Chrome / Ẩn Chrome và lịch sử của bản đó.
Không thêm bước OCR/review nội dung PDF; vẫn đối chiếu Số CC và xác nhận file đã lưu trên CENM như v1.1.2.
Sửa file `VERSION` theo dạng `major.minor.patch`
khi phát hành. Build tự đặt tên `CENMScan-v1.1.48.exe` và đồng bộ version
trong thuộc tính EXE, tiêu đề client và file SHA256 đi kèm.

Các kiểm tra ở thư mục `tests` dùng dữ liệu mô phỏng, không upload lên CENM thật.

Thư mục theo dõi hiển thị phía trên danh sách, có thể sao chép đường dẫn. PDF mới hoặc cập nhật trong THÙNG đã có được chờ ổn định 10 giây rồi tự xếp hàng lại khi thùng không đang chạy. File đã lưu được đối chiếu trước khi gửi.

Khi thấy popup Lỗi đường truyền, app ghi CONNECTION_ALERT_DETECTED, đóng popup, reload trang trong cùng phiên Chrome rồi đăng nhập lại và khôi phục hồ sơ. Không tự gửi lại lệnh upload hoặc xóa tại lớp WebDriver.

Nút Kiểm tra thùng còn sót đối chiếu các THÙNG trong thư mục đang theo dõi với lịch sử trên máy và hàng đợi. Có thể tích chọn rồi xếp hàng thùng chưa hoàn thành/chưa xếp hàng; các lượt chưa xác nhận file cuối cần kiểm tra riêng.

Đổi thư mục theo dõi bằng nút bên cạnh đường dẫn. Kiểm tra thùng còn sót đối chiếu cả lịch sử và hàng đợi hiện tại, phân biệt chưa có trong danh sách, chưa tích chọn và đã tích nhưng chưa xếp hàng. Thùng lỗi giữ dòng đỏ và chi tiết; không bật popup chặn hàng đợi, tự chạy thùng tiếp theo.

Thùng hoàn thành tự rời hàng chờ sau khi lưu lịch sử. Tích các thùng lỗi/đã hủy rồi bấm Bỏ thùng đã chọn để dọn danh sách; lịch sử giữ lại, theo dõi tự động không thêm lại thùng đã bỏ trong phiên app hiện tại. Thùng đang chạy hoặc đang chờ cần hủy trước khi bỏ.

Một thư mục scan có thể chứa THÙNG cùng số của nhiều năm. Chọn theo tên thư mục đầy đủ; năm hồ sơ được lấy từ khoảng ngày trong tên thùng. Chọn nhiều, theo dõi tự động và kiểm tra thùng còn sót đều giữ đúng đường dẫn; chỉ báo trùng số khi cùng năm trong cùng thư mục scan.

Nếu còn PDF chưa khớp sau khoảng ngày chính, app dò từng ngày theo thứ tự +1, -1, +2, -2 quanh khoảng ngày của thùng. Mỗi lượt chỉ lọc một ngày; dừng khi tìm đủ PDF. Lượt kiểm tra cuối trở lại đúng ngày đã tìm thấy từng hồ sơ.

Phục hồi kết nối ưu tiên ngày của hồ sơ đang xử lý và trở lại đúng trang/dòng. Lượt xác minh buộc tải lại hồ sơ, thử đọc lại dữ liệu đính kèm một lần nếu chưa thấy file và bỏ qua hồ sơ không có PDF cần kiểm tra.

Driver dùng chung theo nhánh Chrome trong CENMScan-backup\drivers. Ưu tiên driver đóng gói sẵn, sau đó driver đã tải; khi Chrome đổi nhánh, dùng danh mục tải gọn. Lỗi chuẩn bị driver hiển thị phiên bản Chrome, bước bị lỗi và địa chỉ tải. Bản 1.1.39 đóng gói driver nhánh 158.0.8127.

Nhận diện văn bản dài CENM tự tách thành tên gốc_1, _2, _3... theo đúng toàn bộ tên PDF gốc và loại VB. Nhóm có ít nhất hai phần liên tiếp từ 1, đều có dấu hiệu lưu được công nhận để bỏ qua upload và xác minh. Nếu đã có phần tách nhưng chưa xác minh được nhóm, app dừng thùng thay vì gửi lại PDF tạo trùng. Không tự xóa các dòng trùng đã có.

Chọn hồ sơ bằng click Chrome, chờ GridX cập nhật trước khi ép tải lại. Nếu ID còn là dòng cũ, thử chọn lại tối đa 3 lần; sai ID kéo dài đưa vào khôi phục kết nối, không gửi file và ghi cả ID mong đợi/ID thực tế vào log.

Từ v1.1.39, mỗi PDF được xác minh Số CC, tên/nhóm phần tách, loại VB và dấu hiệu lưu ngay khi xử lý. Chỉ tăng bộ đếm sau xác minh. Không chạy lượt kiểm tra toàn thùng cuối cùng; dữ liệu chưa rõ được tải lại và kiểm tra ngay tại hồ sơ đó, chỉ đọc/khôi phục, không gửi lại trong bước xác minh. Báo cáo cenm-check vẫn ghi PASS/FAIL theo từng file.

Kiểm tra thùng còn sót đối chiếu tên thư mục THÙNG đầy đủ với mọi lượt Hoàn thành trong lịch sử, không phụ thuộc đường dẫn hay thời gian sao chép. Cùng tên đã hoàn thành ở thư mục khác được bỏ qua; thùng đang chạy/chờ cùng tên ở thư mục khác cũng không bị báo còn sót. Vẫn phân biệt số thùng giống nhau nhưng năm/khoảng ngày khác nhau.

Nhiều dòng hồ sơ cùng Số CC được xử lý bằng cùng PDF tương ứng, mỗi dòng kiểm tra file đã có và xác minh riêng. Bộ đếm tính theo PDF duy nhất; không sửa Số CC trên CENM và không gửi lại file đã tồn tại trên từng dòng.

Bản **CENMAudit 1.4.1** gộp Audit và ký nhiều Chrome trong cùng cửa sổ. **Tiếp tục lượt đang dở** giữ kết quả từng hồ sơ, vị trí trang và tháng đã hoàn tất trong `CENMAudit/progress`, tách theo tài khoản, chế độ và phạm vi. Tháng hoàn tất được lấy lại kết quả mà không mở Chrome để quét lại. Thẻ ký nhiều Chrome dùng chung phiên Audit hoặc mở phiên chờ từ thông tin đăng nhập ở thẻ Audit; các lượt ký dùng chung khóa USB Token. Xem [hướng dẫn bản gộp](../dist/HUONG-DAN-CENM-1.4.1.txt).

Scan **1.1.48** cập nhật trạng thái bằng các bản ghi riêng, tránh lỗi ghi đè file trạng thái trên ổ chia sẻ. Thư mục phát hành chỉ giữ Scan 1.1.48 và Audit 1.4.1; dữ liệu chạy, thông tin đăng nhập, tiến độ cá nhân và bản lưu trữ cũ được bỏ qua bởi Git.

Audit 1.8.2 giữ lượt khi lỗi, có nút Thử lại ngay, chỉ báo hoàn tất sau khi xác nhận đủ tệp và ghi nhật ký trước khi gửi ký. Xem release/VALIDATION-v1.8.2.md để biết kiểm thử và giới hạn phép đo tốc độ.

Audit 1.8.2 tránh tải hồ sơ lần thứ hai sau khi CENM đã tự tải để xác nhận ký; thiếu bằng chứng đúng hồ sơ/tệp thì dùng cách tải đầy đủ. Xem release/VALIDATION-v1.8.2.md cho số đo thực tế.

Scan 1.1.48 tự lưu hàng đợi và tiến độ từng hồ sơ đã xác minh; khôi phục Chrome crash và giữ thùng đang dở khi lỗi mạng kéo dài. Xem dist/HUONG-DAN-SCAN-1.1.48.txt và release/VALIDATION-Scan-v1.1.48.md.

Nguồn `Switch-CenmDossierWindow` ưu tiên cửa sổ hồ sơ đang có. Nếu chỉ còn `https://hcm.cenm.vn/menuM.aspx`, hàm bấm mục `barG_pcchs_hs_st` đang hiển thị để mở lại hồ sơ, tối đa một lần thành công trên mỗi cửa sổ menu trong một lượt chờ. Vẫn báo kỳ chưa hoàn tất nếu không mở được; không coi tổng hồ sơ đã ghi là xác nhận đủ kỳ. Kiểm thử giả lập: `powershell -NoProfile -ExecutionPolicy Bypass -File tests/dossier_window_recovery.ps1` (menu còn lại, hồ sơ đã mở, phần tử hết hiệu lực, popup không mở, sai trang và hủy). Có trong Audit **1.10.5** và Scan **1.1.49**, kiểm tra SHA256 và nguồn nhúng bằng `tests/cenm_release_resources.ps1`.

Audit **1.10.5** giữ lỗi gốc `CENM_TOKEN_PERMISSION` qua tầng kỳ và hiển thị thông báo serial/vai trò khi chờ thủ công. Sau khi người dùng kiểm tra và bấm Thử lại ngay, `Restart-CenmAuditPermissionSession` tạo phiên đăng nhập mới trước khi tiếp tục đúng tiến độ. Không tự ký lại nếu máy chủ vẫn từ chối quyền; không xóa signing-journal. Kiểm thử `tests/audit_permission_retry.ps1` bao phủ lỗi quyền lặp lại, lỗi mạng trong lúc đăng nhập mới và hủy; `tests/audit_completion_retry.ps1`, `tests/audit_signing_journal.ps1`, `tests/audit_retry_controls.ps1` bảo vệ tiếp tục kỳ, chống gửi lại và nút thử lại.

Audit **1.10.6** và Scan **1.1.50** nhận diện trang dịch vụ HTTP 502/503/504 trước và sau bước đăng nhập. Lỗi hết lượt phục hồi nội bộ giữ mã `CENM_RELOGIN_REQUIRED`; lỗi dịch vụ có mã `CENM_SERVICE_UNAVAILABLE`. Vòng Audit tạo phiên mới trước khi thử lại lỗi kết nối, không tiếp tục trên trang đăng nhập lỗi và không chuyển thành chờ kiểm tra Token sau ba lượt lỗi dịch vụ. Backoff tối đa 60 giây, vẫn hủy được; lỗi quyền Token thật vẫn chờ thủ công. Kiểm thử `tests/audit_service_recovery.ps1` và `tests/login_service_dom.ps1` bao phủ lỗi kéo dài, phục hồi thành công và JavaScript thật trên DOM giả lập.

Audit **1.10.9** bỏ qua nguồn PDF rỗng trong luồng ký số: giữ `SOURCE_FILE_EMPTY` với dấu nguồn `EMPTY_SIGNING_SOURCE`, không ghi lỗi, không tính là đã ký và không giữ kỳ ở trạng thái chưa hoàn tất. PowerShell resume và C# completion cùng chấp nhận kết quả bỏ qua có đủ danh sách tệp; lịch sử hiển thị rõ lý do. Kết quả lỗi cũ vẫn được đọc lại, không sửa lịch sử thành đã ký. Trước khi gửi lại journal chưa xác nhận, đọc lại TC hai lần và kiểm tra nguồn ký; nguồn chưa xác minh vẫn là lỗi kết nối. Giữ schema journal 1, PIN guard và ưu tiên xác nhận TC thật. Kiểm thử `tests/audit_plugin_failure.ps1`, `tests/audit_empty_source_gate.ps1` và `tests/audit_signing_journal.ps1`.
