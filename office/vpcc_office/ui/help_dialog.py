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
    <p>Scan và ký số được mở bằng công cụ CENM riêng nếu đã có trên máy.</p>
    <h3>4. Dữ liệu và sao lưu</h3>
    <p>Tài liệu, tài khoản và lịch sử tiếp tục nằm trong kho dữ liệu cũ trên máy.
    Quản trị có thể xem vị trí kho ở mục <b>Dung lượng</b>. Sao lưu toàn bộ kho trước khi chuyển máy.</p>
    """)
    layout.addWidget(text)
    buttons = QDialogButtonBox(QDialogButtonBox.StandardButton.Close)
    buttons.rejected.connect(dialog.reject)
    layout.addWidget(buttons)
    dialog.exec()
