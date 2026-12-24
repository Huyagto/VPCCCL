# Audit 1.10.5 — lỗi quyền Token sau khôi phục phiên

## Bằng chứng ban đầu

Log `CENMAudit/logs/run-20261219-142945-0ce4fb.jsonl`: sau 571 tệp ký thành công, 15:39:35 ngày 19/12/2026 gặp lỗi đường truyền. Lượt đăng nhập mới nhận `TOKEN_PERMISSION_DENIED` ở hồ sơ `20230925393889`, tệp `D723C7018A57414C807F72C8002CBFBB`. Báo cáo tiến độ giữ nguyên thông báo CENM: serial Token không được phân quyền hoặc không đúng vai trò Công chứng viên/TCHN đã đăng ký. Ứng dụng chờ thủ công.

20:20:33 cùng ngày: chính hồ sơ/tệp đó được xác nhận `SIGNED` sau phiên mới và hai lượt đọc lại trạng thái chưa ký. Đây là bằng chứng lỗi đã hết ở lần thử lại; chưa đủ để kết luận nguyên nhân phía máy chủ hoặc bảo đảm không tái diễn.

## Sửa và kiểm thử

- Giữ nguyên lỗi gốc qua catch của kỳ; không thay bằng câu chung chung làm mất thông tin serial/vai trò.
- Chờ người dùng kiểm tra và bấm Thử lại ngay sau lỗi quyền. Sau yêu cầu đó, đóng Chrome do worker sở hữu, tạo phiên mới, đăng nhập và chờ hồ sơ sẵn sàng trước khi tiếp tục.
- Lỗi mạng trong bước tạo phiên mới vẫn đi qua vòng phục hồi, không tiếp tục Audit trên phiên đăng nhập thất bại. Lỗi quyền lặp lại vẫn chờ thủ công. Không thay đổi phân quyền trên CENM.
- Không thay đổi journal, chống gửi lại, xác minh hồ sơ/tệp hoặc PIN.

Đạt: `audit_permission_retry`, `audit_completion_retry`, `audit_signing_journal`, `audit_single_token`, `audit_retry_controls`, `audit_single_browser_fallback`, `audit_token_flow -NativeGridMark`, `cenm_release_resources`. Kiểm thử trình duyệt dùng DOM giả lập trên data URL; không ký thật trong bài kiểm thử. SHA256, phiên bản assembly và 24 tài nguyên nguồn nhúng Audit khớp; Scan 1.1.49 giữ nguyên, 16 tài nguyên nguồn khớp.

## Triển khai và giới hạn

Đóng lượt 1.10.4 bằng FormClosing, chờ worker thoát và nhả khóa tài khoản rồi đóng ứng dụng. Mở Audit 1.10.5 PID 15168; worker mới PID 6756, log `run-20261219-202424-041ec5.jsonl`. Phạm vi giữ năm 2023, 12 phần, Resume=true, MultiBrowser=false, Chrome. Khi dừng bản cũ, tháng 9 ở trang 27/33, 587 hồ sơ, 585 tệp ký mới, 1 tệp đã ký, 0 tệp lỗi và 1 hồ sơ chưa có tệp. Các tháng 1–8 đã hoàn tất.

20:24:58: binary mới đã xác nhận tệp đầu tiên `SIGNED`, RowId `20230926399714`, FileId `B8F147A0445942479E475F0242966DC0`, sau tải lại kiểm tra 2011 ms. Tổng tháng 9 tăng lên 586 tệp ký mới, Failed=0. Hash mô-đun retry đang chạy khớp nguồn đã sửa. Đã xóa EXE/checksum/hướng dẫn 1.10.4 sau khi xác minh bản mới hoạt động.

20:26:00: PID 6756 còn sống, log cập nhật 20:25:54; Signed=591, Failed=0, chưa có READ_RETRY/AUDIT_PASS_INCOMPLETE hoặc kết quả ký khác SIGNED/ALREADY_SIGNED trong log mới. Như vậy có 6 tệp ký mới được xác nhận bằng binary 1.10.5 kể từ mốc 585 khi chuyển bản. Đây là xác minh tiếp tục bình thường; nhánh quyền lặp lại mới được kiểm chứng bằng giả lập, chưa tái hiện trên CENM thật sau cập nhật.

20:27: đối chiếu `Get-CenmAuditLatestRows` và `Test-CenmAuditRowComplete` giữa báo cáo `BaoCao/CENMAudit-20261219-100613.csv` và báo cáo tiến độ tháng 9 hiện tại. Cả **17/17 hồ sơ từng chưa hoàn tất** đã hoàn tất; 16 dòng là SIGNED, hồ sơ `20230914939097` chuyển từ SIGN_UNCONFIRMED sang ALREADY_SIGNED. Không còn hồ sơ nào trong nhóm này bị treo. Đây là đối chiếu bản ghi mới nhất theo ID, không dùng bản ghi thành công cũ để che lỗi về sau. Lượt mới tiếp tục ở trang 28/33, Signed=598, Failed=0, PendingDossiers=0, không có lỗi trong log mới.

## Kiểm chứng cuối kỳ trên CENM thật

20:49:42 ngày 19/12/2026: tháng 9 hoàn tất trang 33/33. Bản lưu tiến độ có State=completed, PendingDossiers=0, FailedFiles=0, PeriodErrors=0. Đối chiếu bản ghi mới nhất của toàn bộ **714 hồ sơ**: 712 SIGNED, 1 ALREADY_SIGNED, 1 NO_FILE; không có dòng chưa hoàn tất. Hồ sơ chưa có tệp là `20230922245034`, được ghi rõ NO_FILE, không tính là đã ký. Cả 17 hồ sơ lỗi cũ đều đã hoàn tất.

Binary 1.10.5 xác nhận **127 tệp ký mới** trong kỳ này kể từ mốc 585 khi chuyển bản. Tất cả có ReloadVerifyMs lớn hơn 0; không có khóa RowId/FileId xác nhận trùng trong lượt mới hoặc trùng các tệp đã xác nhận ở lượt trước. Không có READ_RETRY, AUDIT_PASS_INCOMPLETE hoặc kết quả ký thất bại trong lượt mới đến lúc đối chiếu. SHA256 binary vẫn khớp checksum phát hành.

20:51:22 và 20:51:33: tự chuyển sang tháng 10 và xác nhận hai tệp đầu tiên SIGNED, Failed=0. UI tháng 9 hiển thị Xong; worker PID 6756 và ứng dụng PID 15168 tiếp tục hoạt động. Đọc CSV tháng 10 bằng Import-Csv xác nhận có bản ghi được lưu; không mở phiên hoặc gửi lại chữ ký để kiểm tra.

Bằng chứng máy đọc được: `tests/results/audit-1.10.5-live-validation-20261219.json`. Các lỗi đã xác định đã được sửa, đóng gói và kiểm chứng qua hết kỳ từng bị lỗi. Giới hạn: nhánh nhận lại lỗi quyền Token trên binary mới được kiểm chứng bằng giả lập; máy chủ không tái phát lỗi đó trong lượt xác minh thật. Kết quả này không phải cam kết máy chủ không bao giờ phát sinh lỗi mạng hoặc từ chối quyền hợp lệ.
