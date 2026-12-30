"""Offline user help shipped inside the application."""
from PySide6.QtWidgets import QDialog, QDialogButtonBox, QTextBrowser, QVBoxLayout
from ..version import APP_NAME, VERSION


def show_help(parent):
    dialog = QDialog(parent)
    dialog.setWindowTitle(f"Hướng dẫn · {APP_NAME} {VERSION}")
    dialog.resize(700, 580)
    layout = QVBoxLayout(dialog)
    text = QTextBrowser()
    text.setHtml("""
    <h2>Bắt đầu với VPCC Office</h2>
    <p>Đăng nhập CENM để tra cứu trực tuyến, hoặc chọn <b>Dữ liệu trên máy</b> để làm việc ngoại tuyến.
    Lần đầu sử dụng ngoại tuyến, tạo tài khoản quản trị với mật khẩu từ 6 ký tự.</p>
    <h3>1. Nhập và chỉnh sửa PDF</h3>
    <p>Chọn <b>Nhập PDF</b> hoặc mở tệp từ hồ sơ CENM. Mọi chỉnh sửa được giữ trong bản nháp.
    Kiểm tra trên trang chính, dùng <b>Hoàn tác</b> (Ctrl+Z), <b>Làm lại</b> (Ctrl+Y)
    và <b>Xem trang lớn</b> (F11). Bấm <b>Lưu bản mới</b> (Ctrl+S) để tạo phiên bản mới.</p>
    <p>Hãy lưu trước khi thoát hoặc tắt máy. Bản nháp chưa lưu không được tự khôi phục sau sự cố.</p>
    <h3>2. In và xuất tài liệu</h3>
    <p>In và xem trước sử dụng bản đang hiển thị. <b>Lưu PDF gốc</b> xuất bản đã lưu, không bao gồm
    chỉnh sửa chưa lưu. Tùy chọn ẩn lớp QR/chữ ký chỉ áp dụng cho xem và in, không sửa tệp gốc.</p>
    <h3>3. Tra cứu CENM</h3>
    <p>Chọn ngày, lọc theo SCC hoặc tên, chọn hồ sơ rồi mở PDF đính kèm. Cần mạng, Chrome
    và tài khoản CENM hợp lệ. Đóng công cụ Scan/Audit trước khi đăng nhập tra cứu để tránh tranh phiên.</p>
    <h3>4. Scan và ký số ngay trong Office</h3>
    <p>Mở thẻ <b>Scan / Upload</b> hoặc <b>Ký số CENM</b>, rồi mở phiên.
    Mỗi lần chỉ dùng một phiên CENM; đóng phiên đó trước khi tra cứu hoặc chuyển chức năng.</p>
    <p>Ký một ngày: chọn <b>Từ ngày</b>. Ký nhiều ngày/tháng/năm: tích <b>Ký theo khoảng ngày</b>
    và chọn cả hai mốc ngày, bao gồm ngày đầu và ngày cuối. Hồ sơ không có PDF được bỏ qua như trước.</p>
    <p>Lịch sử, tiến độ và chức năng Dừng/Hủy nằm trong từng thẻ. Office chặn đóng khi đang xử lý;
    hãy đợi hoàn tất hoặc dừng an toàn trước khi đóng. Ký thật cần quyền CENM và USB Token/phần mềm ký hợp lệ.</p>
    <h3>5. Dữ liệu và sao lưu</h3>
    <p>Nếu có cấu hình kho chung cạnh EXE, nhiều máy kết nối cùng máy dữ liệu trong LAN qua HTTPS.
    PDF, tài khoản và lịch sử được lưu tại máy giữ kho. Khi mất mạng, app báo chưa lưu lên kho chung;
    không tự chuyển sang kho riêng. Nhấn <b>Làm mới danh sách</b> để đọc thay đổi từ máy khác.</p>
    <p>Tài liệu, tài khoản và lịch sử tiếp tục nằm trong kho dữ liệu cũ trên máy.
    Quản trị có thể xem vị trí kho ở mục <b>Dung lượng</b>. Sao lưu toàn bộ kho trước khi chuyển máy.</p>
    """)
    layout.addWidget(text)
    buttons = QDialogButtonBox(QDialogButtonBox.StandardButton.Close)
    buttons.rejected.connect(dialog.reject)
    layout.addWidget(buttons)
    dialog.exec()
