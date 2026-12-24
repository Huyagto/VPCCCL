# Audit 1.10.3 — Chọn một trình duyệt, tiếp tục năm 2020

## Kết quả đã triển khai

Đang chạy dist/CENMAudit-v1.10.3.exe, PID 22008, worker 15792, Chrome Headless, duy nhất một trình duyệt trong cây tiến trình Audit. Năm 2020, chia 12 tháng, Resume=true và MultiBrowser=false đã lưu. Tại 11:34:59 ngày 13/12/2026: xác nhận 9 TC mới kể từ khởi động, 0 READ_RETRY/STARTUP_RETRY/PASS_INCOMPLETE/SIGN_UNCONFIRMED/READ_RECOVERY_FAILED. Audit phản hồi bình thường; Scan 1.1.48 PID 21688 vẫn chạy.

Chứng cứ: tests/results/standalone-browser-final-active.json và CENMAudit/logs/run-20261213-113250-f5ea6e.jsonl. Năm 2024 và các lịch sử khác giữ nguyên, không đổi trở lại phạm vi 2022–2024. Phần 09/2020 đang tiếp tục từ kết quả đã lưu.

## Thay đổi

- Thêm lựa chọn Chrome/Brave/Edge/Firefox/Opera trong cùng Audit. Chỉ một trình duyệt chạy, đăng nhập độc lập; lưu lựa chọn và khóa thay đổi trong lúc ký. Cài đặt cũ bật MultiBrowser không tái bật ký đồng thời. Chọn trình duyệt lạ trong cấu hình được trả về Chrome.
- Giữ Chrome làm mặc định theo số đo thực tế; không suy ít RAM đồng nghĩa ký nhanh. Có hai lượt hợp lệ cho mỗi trình duyệt, 60 TC được xác nhận, số đo và giới hạn trong [BROWSER-COMPARISON-20261213.md](BROWSER-COMPARISON-20261213.md).
- Firefox chạy đúng ngữ cảnh trang, dùng quyền mạng cục bộ trong profile; không gọi cấp quyền CDP không hỗ trợ. Đặt ACL profile chỉ sửa quyền truy cập, không đòi SeSecurityPrivilege khi gọi lặp lại.
- Không mở reader/phiên phụ trong bản phát hành; giữ journal, kiểm tra ID/tệp và xác nhận TC sau tải lại.
- Bản cũ đã chuyển ra khỏi dist; chỉ giữ Audit 1.10.3 cùng Scan 1.1.48. Bản 1.10.1 chỉ dùng trong thử nghiệm có kiểm soát, đã dừng và không còn hoạt động.

## Kiểm tra nhiều phiên và khôi phục

Hai tab chung một phiên điều khiển: chuyển tab xen nhau đọc sai tab 10/10, khóa thứ tự đúng 10/10; đây là kiểm tra điều khiển không ký CENM.

Hai Chrome profile riêng dùng cách chia sẻ phiên cũ: 21 TC mới trong 226,9 giây rồi gặp lỗi đường truyền/timeout/chưa hoàn tất. Không áp dụng lại phương án này. Hai hồ sơ 20201001006427 và 20201001006507 đã được một Chrome đăng nhập mới xử lý lại đúng quy trình: SIGNED, Error trống, PendingDossiers tháng 10/2020 về 0. Lượt khôi phục còn xác nhận tổng 6 TC mới, không có lỗi ký/thử lại. Dữ liệu được giữ cùng tài khoản và tiến độ tháng; không xóa dấu lỗi để giả hoàn tất.

## Kiểm tra hồi quy và nguồn phát hành

- audit_single_browser_fallback: EXE chặn đường chạy đồng thời; worker không tạo reader; cài đặt cũ không bật lại multi; giữ phạm vi/resume; chọn Brave không mở thêm phiên; lựa chọn lạ trả về Chrome.
- audit_standalone_browser: cả năm cấu hình dùng driver/binary tương ứng và không lấy phiên nguồn kể cả khi có biến môi trường helper cũ; tên lạ bị từ chối.
- audit_lane_lifecycle: bảo vệ đường dẫn/quyền profile, gọi đặt ACL lặp lại được, kiểm tra chủ phiên sống/đúng thời điểm.
- audit_single_token, audit_resume, audit_split_year_resume, audit_signing_journal đều qua: giữ đọc/ký đúng ID, tiếp tục đúng hồ sơ, nhập lịch sử đúng tài khoản, mất xác nhận không ký lại mù.
- Binary SHA256 khớp tệp phát hành; 24 tài nguyên nhúng PS/C# khớp mã nguồn. Bản đang chạy đã có TC mới được xác nhận bằng chính binary này.

Các phép đo là mẫu trên máy hiện tại, không chứng minh không bao giờ có lỗi CENM hay trình duyệt nào nhanh nhất mọi trường hợp. Không bỏ xác minh để tăng số đo.