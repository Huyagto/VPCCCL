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

## Kiểm tra hồ sơ với CENMAudit

Mở ứng dụng riêng `dist/CENMAudit-v1.4.1.exe` trên Windows. Báo cáo và lịch sử mặc định lưu tại `CENMAudit\BaoCao` cạnh thư mục `dist` (hiện tại là `Z:\VPCCCL\CENMAudit\BaoCao`), với tên mới cho mỗi lượt. Kết quả đối chiếu PDF và hồ sơ đã ký được ghi nhớ trong `CENMAudit\checks-*.jsonl` theo tài khoản. Nhập tài khoản và mật khẩu CENM, chọn **Từ năm**, **Đến năm** rồi chọn **Chỉ ký Token (TC)** để ký hoặc **Đối chiếu PDF** để kiểm tra nội dung.

Bản app này có sẵn báo cáo `CENMAudit-20261208-125629.csv` gồm 79 hồ sơ. Khi mở lần đầu, app đưa báo cáo vào thư mục lịch sử; mở **Lịch sử kiểm tra** để xem, lọc và chọn hồ sơ chạy lại. **Nhập CSV vào lịch sử…** kiểm tra và chép CSV cũ vào cùng thư mục, giữ lại khi đóng/mở app và khi tệp nguồn chuyển chỗ. Nhập lại cùng nội dung không tạo bản trùng; báo cáo trùng tên nhưng khác nội dung được lưu với tên mới. Danh sách giữ toàn bộ báo cáo đã lưu và tải thêm khi cần.

Audit tự xác định thư mục dữ liệu theo vị trí EXE, không dùng lịch sử trong AppData ổ C hoặc tự tìm báo cáo trong Documents/ổ E. Có thể đặt `CENM_AUDIT_DATA_DIR` để chỉ định thư mục dữ liệu khác. Chạy `CENMAudit.ps1` từ mã nguồn cũng dùng `CENMAudit\BaoCao` trong thư mục dự án theo mặc định. Thông tin đăng nhập và PIN được mã hóa riêng theo tài khoản Windows.

Khi chọn **Chỉ ký Token (TC)**, đặt **Phần ký** từ 1 đến 12, mặc định 12. Với 12 phần, mỗi phần xử lý một tháng. Audit chạy lần lượt, mỗi lúc một Chrome, rồi gộp kết quả thành một CSV. Chrome mặc định ẩn khi chạy theo từng phần. Dùng nút Xem để mở kết quả và Chrome của tháng đó, rồi bấm Ẩn để thu gọn. Audit có thể nhập PIN đã cung cấp khi xác định được hộp thoại Viettel.

Sau khi lượt chạy kết thúc, bấm **Xem** ở dòng tháng bị lỗi rồi chọn **Chạy lại phần này**. Audit dùng một Chrome để quét lại đúng kỳ, bỏ qua hồ sơ đã xác nhận đủ chữ ký trong lịch sử và lưu CSV mới. Nếu CENM từ chối serial hoặc vai trò, kiểm tra Token và quyền ký đã đăng ký trước khi chạy lại.

Trong lượt **Chỉ ký Token (TC)**, hồ sơ đã xác nhận đủ chữ ký được ghi nhớ theo tài khoản và ID hồ sơ. Lượt sau có thể bỏ qua mở hồ sơ đó ngay từ danh sách và ghi `Source=SIGNED_CACHE` trong báo cáo. Nếu hồ sơ đã thay tệp hoặc bổ sung tệp mới, chọn hồ sơ trong **Lịch sử kiểm tra** và chạy lại để kiểm tra trạng thái trên CENM.

Kết quả trên màn hình ghi ngày hồ sơ, số hồ sơ, trang, kết quả đối chiếu và kết quả ký trên cùng một dòng cho mỗi tệp. Nếu danh sách CENM thiếu ngày, màn hình ghi tháng đang kiểm tra. Cột `DossierDate` trong CSV ghi ngày hồ sơ khi có.

Chrome chạy ẩn khi bắt đầu. Trong lúc kiểm tra, bấm **Xem Chrome** để theo dõi các thao tác trên CENM và bấm **Ẩn Chrome** để tiếp tục chạy nền. Mục **Tiến độ và kết quả** hiển thị hồ sơ đang xử lý và tô màu kết quả khớp, sai số và chữ ký đã xác nhận.

Chế độ **Chỉ ký Token (TC)** thao tác trực tiếp trên danh sách tệp của CENM và đánh dấu PDF để đối chiếu sau. Lượt ký cấp quyền kết nối phần mềm trên máy cho `hcm.cenm.vn` trong phiên Chrome của Audit. Nhập PIN vào ô **PIN Viettel** để ứng dụng tự nhập khi hộp thoại Viettel xuất hiện ở từng lần ký. Chọn **Ghi nhớ PIN** để lưu PIN khi bắt đầu lượt ký và dùng lại ở các lần mở sau. Windows mã hóa PIN theo tài khoản hiện tại. Bỏ tích để xóa PIN đã lưu. Nếu cửa sổ vẫn chờ, nhập PIN trực tiếp vào cửa sổ Token. Cột `SignatureStatus` và chi tiết từng tệp trong `AttachmentChecks` ghi kết quả ký theo dấu **TC ký** sau khi tải lại hồ sơ.

Khi một lần ký gặp lỗi, ứng dụng tải lại hồ sơ. Nếu CENM xác nhận tệp chưa có dấu TC ký và lần trước chưa báo thành công, ứng dụng thử lại một lần. Nếu vẫn chưa xác nhận được chữ ký, ứng dụng ghi trạng thái của tệp đó và tiếp tục ký các tệp sau. Có thể chạy lại cùng khoảng năm với tên báo cáo mới để thử các tệp chưa ký. Ứng dụng bỏ qua tệp đã có dấu TC ký.

Nếu cửa sổ ký che danh sách và chưa tự đóng, ứng dụng mở lại phiên Chrome và tiếp tục tháng đang xử lý. Các hồ sơ đã ghi trong lượt này được bỏ qua khi khôi phục.

Khi đang ký và hộp thoại PIN Viettel đang mở, nút **Điền PIN** gửi yêu cầu sử dụng PIN đã cung cấp cho lượt hiện tại. Ứng dụng kiểm tra tiến trình Viettel và chỉ điền vào ô PIN còn trống.

Nếu hộp thoại Viettel đang mở mà app chưa nhận diện, chọn ô PIN rồi nhấn **Ctrl+Shift+F8** trong khi lượt ký đang chờ. CENMAudit xác minh tiến trình Viettel trước khi điền. Sau khi CENM xác nhận chữ ký, ứng dụng ghi nhớ đặc điểm cửa sổ để nhận diện ở các lần sau.

App tự đăng nhập và quét từng năm từ 01/01 đến 31/12. Cửa sổ hiển thị hồ sơ đang xử lý, số trên CENM và số đọc được trong từng PDF. Khi hoàn tất, bấm **Mở báo cáo**. Nút **Dừng** kết thúc lượt kiểm tra và giữ phần CSV đã ghi. Dòng `PERIOD_ERROR` trong CSV đánh dấu khoảng ngày chưa kiểm tra hết.

Mở **Lịch sử kiểm tra** để chọn báo cáo gần đây hoặc bấm **Nhập CSV vào lịch sử…**. Sau lượt ký, chọn **Đối chiếu PDF** trên màn hình chính rồi lọc **Chưa đối chiếu PDF** trong lịch sử. Đánh dấu các hồ sơ cần xử lý rồi bấm **Chạy lại hồ sơ đã chọn**. Các bộ lọc khác gồm **Chưa có tệp đính kèm**, **Chưa đọc được PDF** và **Chưa kiểm tra xong**. Ứng dụng tìm đúng ID hồ sơ trong các tháng liên quan, kiểm tra danh sách tệp hiện tại trên CENM và ghi ra CSV mới. Hồ sơ vẫn chưa tìm thấy được ghi là `RETRY_PENDING` để có thể chọn lại sau.

Chế độ **Đối chiếu PDF** dùng lại kết quả khớp hoặc sai số đã lưu cho cùng tài khoản, ID hồ sơ, ID tệp và số công chứng CENM. Số PDF đã lưu được ghi với `Source=CACHE` trong chi tiết từng tệp. Tệp đã ký vẫn được đọc khi chưa có kết quả đối chiếu lưu. Chọn **Chạy lại hồ sơ đã chọn** trong lịch sử để đọc lại PDF.

Tổng kết Token (TC) hiển thị riêng số tệp ký mới, số tệp đã có chữ ký và số tệp chưa xác nhận được chữ ký trong lượt chạy.

Có thể chạy cùng chức năng từ PowerShell nếu đang làm việc trong thư mục mã nguồn.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\CENMAudit.ps1 -FromYear 2022 -ToYear 2022
```

Thêm `-SignOnly` để chạy chế độ chỉ ký Token. Tham số `-SignWithToken` tiếp tục hỗ trợ lượt đối chiếu kết hợp ký từ PowerShell.

CENMAudit quét từng trang hồ sơ theo năm và ghi báo cáo CSV vào thư mục đang làm việc. Có thể chỉ định tệp báo cáo bằng `-ReportPath`. App bấm **Xem File** cho từng tệp đính kèm và dùng OCR của Windows để đọc số từ tối đa bốn trang cuối. Với bản scan có số đóng dấu lệch dòng, app đọc thêm vùng giữa **Số công chứng** và **Quyển số**. Tệp được tải vào thư mục tạm và xóa sau khi xử lý.

Khi cách đọc thông thường thiếu số, ứng dụng có thể định vị hàng số nhờ dòng chấm in sẵn và đọc lại với hai vùng cắt. Số từ cách đọc này được dùng khi cả hai vùng đọc đủ sáu chữ số và thống nhất.

Khi các cách cắt hàng số cho kết quả mâu thuẫn, ứng dụng đọc lại ở hai độ phân giải. Kết quả chỉ được chọn nếu có đúng một số được xác nhận ở cả hai độ phân giải và cả hai chiều cao cắt. Nếu tệp chưa tải thành công, ứng dụng mở lại hồ sơ và thử tải thêm một lần.

Bộ mẫu `cenm_audit_ocr_forms.json` đi kèm ứng dụng lưu các nhãn, mã biểu mẫu và cách đọc dấu số đã kiểm chứng. Khi chưa tìm được số, ứng dụng thử định vị lại biểu mẫu ở các độ phân giải khác và yêu cầu hai lần đọc vùng số thống nhất. Có thể bổ sung mã biểu mẫu của văn phòng bằng cách tạo `CENMAudit\ocr-forms.local.json` với trường `formCodes`, ví dụ `{"formCodes":["VPCC-SCC"]}`. Chỉ lưu mã biểu mẫu in trên trang trong tệp này. Không cần lưu PDF hay số công chứng vào bộ mẫu.

- `NOT_UPLOADED` trong cột `UploadStatus` nghĩa là hồ sơ chưa có tệp lưu.
- `MATCH` và `MISMATCH` trong cột `ContentStatus` cho biết số đọc được trùng hoặc khác số trên CENM.
- `NUMBER_NOT_FOUND`, `AMBIGUOUS_NUMBER`, `VIEW_UNAVAILABLE` và `REVIEW_REQUIRED` cần kiểm tra thủ công. Cột `AttachmentChecks` ghi kết quả và số đọc được của từng tệp.

Để tạo lại EXE, chạy `release/build-audit.ps1` bằng Windows PowerShell.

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

Scan **1.1.46** đối chiếu tên PDF, loại văn bản và dấu hiệu đã lưu trên CENM trước khi gửi. PDF hợp lệ đã có được bỏ qua; nhóm `_1`, `_2` đầy đủ cũng được nhận diện. Nếu đã có tệp nhưng chưa xác minh đúng, app báo kiểm tra và không xóa, không tải lại hay ghi đè tệp cũ. Nếu CENM báo trùng sau bước đối chiếu, app vẫn chọn **Không đồng ý** và xác minh lại.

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

Version hiện tại: **1.1.46**, sửa trực tiếp trên mã nguồn khớp EXE **v1.1.2**.
Giữ giao diện, Chrome chạy ẩn, nút Xem Chrome / Ẩn Chrome và lịch sử của bản đó.
Không thêm bước OCR/review nội dung PDF; vẫn đối chiếu Số CC và xác nhận file đã lưu trên CENM như v1.1.2.
Sửa file `VERSION` theo dạng `major.minor.patch`
khi phát hành. Build tự đặt tên `CENMScan-v1.1.46.exe` và đồng bộ version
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

Bản **CENMAudit 1.4.1** gộp Audit và ký nhiều Chrome trong cùng cửa sổ. **Tiếp tục lượt đang dở** giữ kết quả từng hồ sơ, vị trí trang và tháng đã hoàn tất trong `CENMAudit/progress`, tách theo tài khoản, chế độ và phạm vi. Tháng hoàn tất được lấy lại kết quả mà không mở Chrome để quét lại. Thẻ ký nhiều Chrome dùng chung phiên Audit hoặc mở phiên chờ từ thông tin đăng nhập ở thẻ Audit; các lượt ký dùng chung khóa USB Token. Xem [hướng dẫn bản gộp](dist/HUONG-DAN-CENM-1.4.1.txt).

Scan **1.1.46** cập nhật trạng thái bằng các bản ghi riêng, tránh lỗi ghi đè file trạng thái trên ổ chia sẻ. Thư mục phát hành chỉ giữ Scan 1.1.46 và Audit 1.4.1; dữ liệu chạy, thông tin đăng nhập, tiến độ cá nhân và bản lưu trữ cũ được bỏ qua bởi Git.
