from pathlib import Path
from PySide6.QtCore import Qt, QBuffer, QIODevice, QTimer
from PySide6.QtGui import QKeySequence, QShortcut
from PySide6.QtPrintSupport import QPrinter, QPrintDialog, QPrintPreviewDialog, QAbstractPrintDialog
from PySide6.QtPdf import QPdfDocument
from PySide6.QtPdfWidgets import QPdfView
from PySide6.QtWidgets import (
    QApplication, QComboBox, QDialog, QDialogButtonBox, QFileDialog,
    QFormLayout, QHBoxLayout, QInputDialog, QLabel, QLineEdit, QListWidget,
    QListWidgetItem, QMainWindow, QMessageBox, QPushButton, QSplitter,
    QVBoxLayout, QWidget, QTabWidget, QSpinBox, QDoubleSpinBox, QTextEdit,
    QStackedWidget, QProgressDialog, QCheckBox, QDockWidget,
)

from ..config import ROLES, PROJECT_ROOT as ROOT
from ..pdf.output import paint_pdf
from .redaction_dialog import RedactionDialog
from ..pdf.redaction import RedactionCanceled
from ..pdf.rendering import prepare_display_pdf
from .storage_dialog import StorageDialog

from .edit_dialog import EditDialog
from .theme import STYLE
from ..version import APP_NAME, VERSION
from .dossiers import DossierPanel
from .cenm_module import CenmModulePanel
from ..integrations.modules import CenmModules

class Window(QMainWindow):
    def __init__(self, office):
        super().__init__()
        self.office = office
        user = office.require()
        self.setWindowTitle(f"{APP_NAME} {VERSION} • {user['name']} / {user['role']}")
        self.resize(1360, 880)
        self.setMinimumSize(1000, 650)
        self.document_buttons = []
        self._loading = False
        self.draft = None
        self._closing_when_idle = False
        body = QWidget()
        self.workspaces = QTabWidget()
        self.setCentralWidget(self.workspaces)
        self.workspaces.addTab(body, "Tài liệu & PDF")
        self.office.cenm_modules = CenmModules(self.office.root, ROOT)
        self.office.cenm_modules.shared_root = getattr(self.office, "cenm_shared_root", None)
        self._pending_cenm = None
        self._closing_cenm = False
        self.cenm_panels = {}
        for mode, label in (("scan", "Scan / Upload"), ("audit", "Ký số CENM")):
            panel = CenmModulePanel(mode, lambda checked=False, m=mode: self.safe(lambda: self.open_cenm_module(m)),
                                    lambda: self.safe(self.close_cenm_module), user["role"] in ROLES[:2])
            self.cenm_panels[mode] = panel
            self.workspaces.addTab(panel, label)
        self.module_timer = QTimer(self)
        self.module_timer.setInterval(250)
        self.module_timer.timeout.connect(self.poll_cenm_module)
        self.module_timer.start()
        layout = QVBoxLayout(body)
        layout.setContentsMargins(18, 14, 18, 10)
        header = QHBoxLayout()
        heading = QLabel("VPCC OFFICE")
        heading.setObjectName("heading")
        header.addWidget(heading)
        header.addStretch()
        identity = QLabel(f"{user['name']}  ·  {user['role']}")
        header.addWidget(identity)
        if user["role"] == ROLES[0]:
            self.button(header, "Tài khoản", self.accounts)
            self.button(header, "Dung lượng", self.storage)
        self.button(header, "Đăng xuất", self.close)
        layout.addLayout(header)
        draft_bar = QHBoxLayout()
        self.draft_status = QLabel("Chọn tài liệu để xem và chỉnh sửa")
        draft_bar.addWidget(self.draft_status, 1)
        self.undo_button = self.button(draft_bar, "Hoàn tác", self.undo_draft)
        self.redo_button = self.button(draft_bar, "Làm lại", self.redo_draft)
        self.discard_button = self.button(draft_bar, "Bỏ thay đổi", self.discard_draft)
        self.save_draft_button = self.button(draft_bar, "Lưu bản mới", self.save_draft, edit=True)
        self.save_draft_button.setObjectName("primary")
        layout.addLayout(draft_bar)
        self.tabs = QTabWidget()
        layout.addWidget(self.tabs)
        groups = []
        for label in ("Tài liệu", "Chỉnh sửa", "In && lưu"):
            tab = QWidget()
            if label == "Chỉnh sửa":
                outer = QVBoxLayout(tab)
                outer.setContentsMargins(12, 10, 12, 10)
                row, page_tools = QHBoxLayout(), QHBoxLayout()
                outer.addLayout(row)
                outer.addLayout(page_tools)
            else:
                row = QHBoxLayout(tab)
                row.setContentsMargins(12, 10, 12, 10)
            self.tabs.addTab(tab, label)
            groups.append(row)
        self.button(groups[0], "Nhập PDF", self.import_files, edit=True).setObjectName("primary")
        self.button(groups[0], "Tra cứu CENM", self.show_dossiers)
        self.button(groups[0], "Thùng rác", self.restore, edit=True)
        self.button(groups[0], "Tải scan CENM", lambda: self.cenm("CENMScan-v"), edit=True)
        self.button(groups[0], "Ký số CENM", lambda: self.cenm("CENMAudit-v"), edit=True)
        groups[0].addStretch()
        self.button(groups[1], "Xóa QR / hình chữ ký…", self.redact_regions, edit=True, document=True).setObjectName("primary")
        for label, op in [("Chèn chữ", "text"), ("Chèn ảnh", "image"), ("Ghi chú", "note"),
                          ("Xoay trang", "rotate"), ("Xóa trang", "delete"), ("Trích trang", "extract"),
                          ("Ghép PDF", "merge"), ("Đổi thứ tự", "reorder")]:
            row = groups[1] if op in {"text", "image", "note"} else page_tools
            self.button(row, label, lambda operation=op: self.edit(operation), edit=True, document=True)
        groups[1].addStretch()
        page_tools.addStretch()
        self.button(groups[2], "In tài liệu…", self.print_document, document=True).setObjectName("primary")
        self.button(groups[2], "Xem trước khi in", self.print_preview, document=True)
        self.button(groups[2], "Lưu PDF gốc…", self.export, document=True).setToolTip("Lưu nguyên tệp đang chọn, vẫn giữ lớp ký số gốc. Tùy chọn ẩn QR/chữ ký chỉ áp dụng cho xem và in.")
        self.hide_signatures = QCheckBox("Ẩn QR / chữ ký số khi xem và in")
        self.hide_signatures.setChecked(bool(self.office.preference("hide_signatures", True)))
        self.hide_signatures.setToolTip("Ẩn lớp ký số riêng trong bản xem và bản in. QR/chữ ký đã dính vào ảnh scan cần xóa bằng khoanh vùng. Lưu ra ngoài vẫn là PDF gốc.")
        self.hide_signatures.toggled.connect(self.signature_preference_changed)
        groups[2].addWidget(self.hide_signatures)
        self.button(groups[2], "Lịch sử tài liệu", self.history, document=True)
        groups[2].addStretch()
        split = QSplitter(Qt.Orientation.Horizontal)
        layout.addWidget(split, 1)
        sidebar = QWidget()
        side = QVBoxLayout(sidebar)
        side.setContentsMargins(0, 6, 10, 0)
        self.count_label = QLabel("TÀI LIỆU")
        side.addWidget(self.count_label)
        self.search = QLineEdit()
        self.search.setPlaceholderText("Tìm tên tài liệu…")
        self.search.textChanged.connect(lambda: self.refresh())
        side.addWidget(self.search)
        self.files = QListWidget()
        self.files.setHorizontalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self.files.setTextElideMode(Qt.TextElideMode.ElideMiddle)
        self.files.currentItemChanged.connect(self.preview)
        side.addWidget(self.files)
        self.button(side, "Làm mới danh sách", self.refresh_from_disk)
        split.addWidget(sidebar)
        right = QWidget()
        panel = QVBoxLayout(right)
        panel.setContentsMargins(4, 6, 0, 0)
        self.document_title = QLabel("Chọn tài liệu để bắt đầu")
        self.document_title.setObjectName("documentTitle")
        self.document_title.setWordWrap(True)
        panel.addWidget(self.document_title)
        zoom = QHBoxLayout()
        self.button(zoom, "‹", lambda: self.go_page(self.page_number.value()-1), document=True)
        self.page_number = QSpinBox()
        self.page_number.setRange(1, 1)
        self.page_number.setPrefix("Trang ")
        self.page_number.valueChanged.connect(self.go_page)
        zoom.addWidget(self.page_number)
        self.page_count = QLabel("/ 0")
        zoom.addWidget(self.page_count)
        self.button(zoom, "›", lambda: self.go_page(self.page_number.value()+1), document=True)
        self.button(zoom, "Vừa trang", lambda: self.viewer.setZoomMode(QPdfView.ZoomMode.FitInView), document=True)
        self.button(zoom, "Vừa rộng", lambda: self.viewer.setZoomMode(QPdfView.ZoomMode.FitToWidth), document=True)
        self.button(zoom, "100%", self.actual_size, document=True)
        self.button(zoom, "Xem trang lớn", self.large_preview, document=True)
        zoom.addStretch()
        panel.addLayout(zoom)
        self.pdf = QPdfDocument(self)
        self.pdf_buffer = QBuffer(self)
        self.viewer = QPdfView(self)
        self.viewer.setDocument(self.pdf)
        self.viewer.setPageMode(QPdfView.PageMode.MultiPage)
        self.viewer.setZoomMode(QPdfView.ZoomMode.FitToWidth)
        self.viewer.pageNavigator().currentPageChanged.connect(self.sync_page)
        self.preview_stack = QStackedWidget()
        empty = QWidget()
        empty_layout = QVBoxLayout(empty)
        empty_layout.addStretch()
        empty_title = QLabel("Tài liệu của bạn, ngay tại đây")
        empty_title.setObjectName("heading")
        empty_title.setAlignment(Qt.AlignmentFlag.AlignCenter)
        empty_layout.addWidget(empty_title)
        instructions = QLabel("Nhập PDF vào thư viện, rồi chọn một tệp ở cột trái.\nDùng thẻ Chỉnh sửa để sửa; thẻ In & lưu để in hoặc lưu bản sao.")
        instructions.setAlignment(Qt.AlignmentFlag.AlignCenter)
        instructions.setWordWrap(True)
        empty_layout.addWidget(instructions)
        empty_layout.addStretch()
        self.preview_stack.addWidget(empty)
        self.preview_stack.addWidget(self.viewer)
        panel.addWidget(self.preview_stack, 1)
        footer = QHBoxLayout()
        self.save_hint = QLabel("Chỉnh sửa trên bản nháp → xem kết quả → bấm Lưu bản mới khi đã hài lòng.")
        self.save_hint.setObjectName("muted")
        self.save_hint.setWordWrap(True)
        footer.addWidget(self.save_hint, 1)
        self.button(footer, "Xóa tài liệu…", self.remove, edit=True, document=True)
        panel.addLayout(footer)
        split.addWidget(right)
        split.setSizes([290, 1030])
        split.setCollapsible(0, False)
        split.setCollapsible(1, False)
        for key, callback in [("Ctrl+O", self.import_files), ("Ctrl+P", self.print_document),
                              ("Ctrl+Shift+S", self.export), ("Ctrl+F", self.search.setFocus),
                              ("Ctrl+S", self.save_draft), ("Ctrl+Z", self.undo_draft),
                              ("Ctrl+Y", self.redo_draft), ("F11", self.large_preview)]:
            shortcut = QShortcut(QKeySequence(key), self)
            shortcut.activated.connect(lambda action=callback: self.safe(action))
        self.refresh()
        self.update_draft_controls()
        self.lookup_panel = DossierPanel(self.office, self)
        self.lookup_panel.pdfReady.connect(lambda path: self.safe(lambda: self.refresh(path)))
        self.lookup_panel.loginRequested.connect(self.close)
        self.lookup_panel.idle.connect(self.lookup_idle)
        self.lookup_dock = QDockWidget("Hồ sơ CENM", self)
        self.lookup_dock.setWidget(self.lookup_panel)
        self.lookup_dock.setAllowedAreas(Qt.DockWidgetArea.LeftDockWidgetArea | Qt.DockWidgetArea.RightDockWidgetArea)
        self.addDockWidget(Qt.DockWidgetArea.RightDockWidgetArea, self.lookup_dock)
        self.lookup_dock.setVisible(self.lookup_panel.online)
        help_menu = self.menuBar().addMenu("Trợ giúp")
        help_menu.addAction("Hướng dẫn sử dụng", self.show_help).setShortcut(QKeySequence("F1"))
        help_menu.addAction("Giới thiệu VPCC Office", self.show_about)
        help_menu.addAction("Nơi lưu dữ liệu…", self.change_storage)
        if getattr(office, "shared", False) and user["role"] == ROLES[0]:
            help_menu.addAction("Tài khoản và máy đã sử dụng", self.usage_history)

    def change_storage(self):
        self.storage_change_requested = True
        if not self.close():
            self.storage_change_requested = False

    def usage_history(self):
        dialog = QDialog(self); dialog.setWindowTitle("Lịch sử sử dụng theo tài khoản và máy")
        dialog.resize(940, 540); layout = QVBoxLayout(dialog)
        note = QLabel("Tên máy do app gửi; địa chỉ IP do máy dữ liệu ghi nhận. Hiển thị 500 thao tác gần nhất.")
        note.setWordWrap(True); layout.addWidget(note)
        entries = QListWidget(); layout.addWidget(entries)
        for row in self.office.usage_history():
            entries.addItem(f"{row['created_at']} UTC • {row['actor_name'] or 'Hệ thống'} • {row['machine']} • {row['peer']} • {row['action']}")
        close = QPushButton("Đóng"); close.clicked.connect(dialog.accept); layout.addWidget(close)
        dialog.exec()

    def show_help(self):
        from .help_dialog import show_help
        show_help(self)

    def show_about(self):
        QMessageBox.about(self, APP_NAME, f"<h2>{APP_NAME}</h2><p>Phiên bản {VERSION} · Windows 64-bit</p>"
                          "<p>Quản lý PDF, tra cứu CENM, scan/upload và ký số theo ngày hoặc khoảng ngày.</p>"
                          "<p>Tệp gốc được giữ nguyên. Chỉ lưu thay đổi khi chọn <b>Lưu bản mới</b>.</p>")

    def show_dossiers(self):
        if self.office.cenm_modules.active:
            raise ValueError("Hãy đóng phiên Scan/Ký số trước khi tra cứu CENM.")
        self.workspaces.setCurrentIndex(0)
        self.lookup_dock.show()
        self.lookup_dock.raise_()
        self.resizeDocks([self.lookup_dock], [420], Qt.Orientation.Horizontal)

    def lookup_idle(self):
        if self._closing_when_idle:
            self.close()

    def button(self, layout, label, callback, edit=False, document=False):
        button = QPushButton(label)
        button.setEnabled(not edit or self.office.require()["role"] in ROLES[:2])
        button.clicked.connect(lambda checked=False: self.safe(callback))
        layout.addWidget(button)
        if document:
            self.document_buttons.append((button, edit))
        return button

    def safe(self, callback):
        try:
            callback()
        except Exception as exc:
            QMessageBox.warning(self, "Không hoàn tất", str(exc))

    def signature_preference_changed(self, checked):
        def update():
            self.office.set_preference("hide_signatures", bool(checked))
            self.refresh()
        self.safe(update)

    def refresh_from_disk(self):
        self.office.reconcile_documents()
        self.refresh()

    def history(self):
        path = self.selected()
        entry = self.office.document_info(path)
        dialog = QDialog(self)
        dialog.setWindowTitle("Lịch sử và phiên bản PDF")
        dialog.resize(760, 480)
        layout = QVBoxLayout(dialog)
        layout.addWidget(QLabel(f"{entry['display_name']} • phiên bản đang xem: {entry['version']}"))
        items = QListWidget()
        labels = {"draft_saved": "Lưu bản PDF đã chỉnh sửa", "cenm_download": "Nhận PDF từ CENM",
                  "import": "Nhập PDF", "discover_existing": "Đồng bộ tệp có sẵn", "trash": "Chuyển vào thùng rác",
                  "restore": "Khôi phục", "export": "Lưu bản sao", "redact": "Xóa vùng", "print_sent": "Gửi lệnh in",
                  "edit_text": "Chèn chữ", "edit_image": "Chèn ảnh", "edit_note": "Thêm ghi chú",
                  "edit_delete": "Xóa trang", "edit_rotate": "Xoay trang", "edit_extract": "Trích trang",
                  "edit_merge": "Ghép PDF", "edit_reorder": "Đổi thứ tự trang"}
        for event in self.office.document_history(path):
            import json
            machine = json.loads(event['details_json']).get('machine', '')
            items.addItem(f"{event['created_at']} UTC • {event['actor'] or 'Hệ thống'} • {machine} • {labels.get(event['action'], event['action'])}")
        layout.addWidget(items)
        close = QPushButton("Đóng")
        close.clicked.connect(dialog.accept)
        layout.addWidget(close)
        dialog.exec()
        dialog.deleteLater()

    def storage(self):
        self.office.require(ROLES[0])
        dialog = StorageDialog(ROOT, self)
        dialog.exec()
        dialog.deleteLater()

    def selected(self):
        item = self.files.currentItem()
        if not item:
            raise ValueError("Hãy chọn một tài liệu PDF.")
        return self.office.document(item.data(Qt.ItemDataRole.UserRole))

    def refresh(self, select=None):
        if self.draft and self.draft.dirty:
            if select is not None and Path(select) != self.draft.source:
                if not self.confirm_leave_draft():
                    return
            else:
                select = self.draft.source
        if select is None and self.files.currentItem():
            select = self.files.currentItem().data(Qt.ItemDataRole.UserRole)
        self.pdf.close()
        self.files.blockSignals(True)
        self.files.clear()
        chosen = None
        for path in self.office.files():
            info = self.office.document_info(path)
            name = info["display_name"] if info else path.name
            version = info["version"] if info else 1
            if self.search.text().casefold() not in name.casefold() and not (self.draft and self.draft.dirty and path == self.draft.source):
                continue
            size = info["size_bytes"] if info else path.stat().st_size
            size_text = f"{size:,} B" if size < 1024 else f"{size / 1024:,.0f} KB"
            item = QListWidgetItem(f"{name}\nBản {version} · {size_text}")
            item.setToolTip(str(path))
            item.setData(Qt.ItemDataRole.UserRole, path)
            self.files.addItem(item)
            if select and path == select:
                chosen = item
        if chosen:
            self.files.setCurrentItem(chosen)
        self.files.blockSignals(False)
        self.preview(chosen)
        self.count_label.setText(f"TÀI LIỆU  ·  {self.files.count()}")
        storage = f"Kho chung: {self.office.url}" if getattr(self.office, "shared", False) else str(self.office.root)
        self.statusBar().showMessage(f"{self.files.count()} tài liệu • {storage}")

    def preview(self, item, previous=None):
        path = Path(item.data(Qt.ItemDataRole.UserRole)) if item else None
        if self.draft and self.draft.dirty and path != self.draft.source:
            if not self.confirm_leave_draft():
                self.select_path(self.draft.source)
                return
            self.select_path(path)
        self.pdf.close()
        self.preview_stack.setCurrentIndex(0)
        self.document_title.setText("Chọn tài liệu để bắt đầu")
        self.page_count.setText("/ 0")
        self.page_number.setEnabled(False)
        for button, edit in self.document_buttons:
            button.setEnabled(False)
        if path:
            self.safe(lambda: self.load_preview(path))
        else:
            self.draft = None
        self.update_draft_controls()

    def select_path(self, path):
        self.files.blockSignals(True)
        for index in range(self.files.count()):
            item = self.files.item(index)
            if item.data(Qt.ItemDataRole.UserRole) == path:
                self.files.setCurrentItem(item)
                break
        self.files.blockSignals(False)

    def load_preview(self, path):
        path = self.office.document(path)
        if self.draft is None or self.draft.source != path:
            self.draft = self.office.new_draft(path)
        # Keep the preview in memory so Qt's renderer never locks the source PDF.
        self.pdf_buffer.close()
        self.pdf_buffer.setData(prepare_display_pdf(self.draft.content, show_signatures=not self.hide_signatures.isChecked()))
        self.pdf_buffer.open(QIODevice.OpenModeFlag.ReadOnly)
        self.pdf.load(self.pdf_buffer)
        if self.pdf.error() != QPdfDocument.Error.None_:
            raise ValueError(f"Không mở được PDF: {self.pdf.error().name}")
        self.preview_stack.setCurrentIndex(1)
        info = self.office.document_info(path)
        self.document_title.setText(f"{info['display_name']}  ·  Bản {info['version']}" + ("  ·  Đang ẩn lớp QR/chữ ký số" if self.hide_signatures.isChecked() else ""))
        self.page_count.setText(f"/ {self.pdf.pageCount()}")
        self.page_number.setEnabled(True)
        self.page_number.blockSignals(True)
        self.page_number.setRange(1, max(1, self.pdf.pageCount()))
        self.page_number.setValue(1)
        self.page_number.blockSignals(False)
        for button, edit in self.document_buttons:
            button.setEnabled(not edit or self.office.require()["role"] in ROLES[:2])
        self.update_draft_controls()

    def update_draft_controls(self):
        draft = self.draft
        editable = self.office.require()["role"] in ROLES[:2]
        self.undo_button.setEnabled(bool(editable and draft and draft.can_undo))
        self.redo_button.setEnabled(bool(editable and draft and draft.can_redo))
        self.save_draft_button.setEnabled(bool(editable and draft and draft.dirty))
        self.discard_button.setEnabled(bool(editable and draft and (draft.dirty or draft.can_redo)))
        self.draft_status.setText("Bản nháp chưa lưu • có thể hoàn tác" if draft and draft.dirty
                                  else "Chưa có thay đổi • tệp gốc được giữ nguyên")

    def render_draft(self, page=None):
        page = page or self.page_number.value()
        self.pdf.close()
        self.load_preview(self.draft.source)
        self.go_page(min(page, self.pdf.pageCount()))
        self.update_draft_controls()

    def apply_edit(self, operation, pages=(), text="", second=None, options=None):
        self.office.require(*ROLES[:2])
        if not self.draft:
            raise ValueError("Hãy chọn tài liệu trước.")
        self.draft.apply(operation, pages, text, second, options)
        self.render_draft()

    def undo_draft(self):
        self.office.require(*ROLES[:2])
        if self.draft and self.draft.can_undo:
            self.draft.undo()
            self.render_draft()

    def redo_draft(self):
        self.office.require(*ROLES[:2])
        if self.draft and self.draft.can_redo:
            self.draft.redo()
            self.render_draft()

    def discard_draft(self):
        self.office.require(*ROLES[:2])
        if self.draft:
            self.draft.discard()
            self.render_draft()

    def save_draft(self):
        if not self.draft or not self.draft.dirty:
            return None
        target = self.office.save_draft(self.draft)
        self.draft = None
        self.search.blockSignals(True)
        self.search.clear()
        self.search.blockSignals(False)
        self.refresh(target)
        self.statusBar().showMessage(f"Đã lưu bản mới: {target.name}", 15000)
        return target

    def confirm_leave_draft(self):
        if not self.draft or not self.draft.dirty:
            return True
        box = QMessageBox(self)
        box.setWindowTitle("Bản nháp chưa lưu")
        box.setText("Lưu thay đổi trước khi rời tài liệu?")
        save = box.addButton("Lưu bản mới", QMessageBox.ButtonRole.AcceptRole)
        discard = box.addButton("Bỏ thay đổi", QMessageBox.ButtonRole.DestructiveRole)
        box.addButton("Quay lại", QMessageBox.ButtonRole.RejectRole)
        box.exec()
        if box.clickedButton() == save:
            try:
                return self.save_draft() is not None
            except Exception as exc:
                QMessageBox.warning(self, "Chưa lưu được bản nháp", str(exc))
                return False
        if box.clickedButton() == discard:
            self.draft.discard()
            return True
        return False

    def large_preview(self):
        self.selected()
        page = self.page_number.value()-1
        dialog = QDialog(self)
        dialog.setWindowTitle("Xem trang lớn • " + ("Bản nháp chưa lưu" if self.draft.dirty else "PDF"))
        layout = QVBoxLayout(dialog)
        layout.addWidget(QLabel("Đang xem đúng bản nháp trên trang chính. Đóng cửa sổ để tiếp tục sửa hoặc lưu."))
        viewer = QPdfView(dialog)
        viewer.setDocument(self.pdf)
        viewer.setPageMode(QPdfView.PageMode.SinglePage)
        viewer.setZoomMode(QPdfView.ZoomMode.FitToWidth)
        navigation = QHBoxLayout()
        page_input = QSpinBox()
        page_input.setRange(1, self.pdf.pageCount())
        page_input.setValue(page+1)
        page_input.setPrefix("Trang ")
        from PySide6.QtCore import QTimer, QPointF
        page_input.valueChanged.connect(lambda number: viewer.pageNavigator().jump(number-1, QPointF()))
        navigation.addWidget(page_input)
        navigation.addWidget(QLabel(f"/ {self.pdf.pageCount()}"))
        navigation.addStretch()
        layout.addLayout(navigation)
        layout.addWidget(viewer, 1)
        close = QPushButton("Quay lại chỉnh sửa")
        close.clicked.connect(dialog.accept)
        layout.addWidget(close)
        dialog.showMaximized()
        QTimer.singleShot(0, lambda: viewer.pageNavigator().jump(page, QPointF()))
        dialog.exec()
        viewed_page = viewer.pageNavigator().currentPage()+1
        viewer.setDocument(None)
        self.go_page(viewed_page)
        dialog.deleteLater()

    def go_page(self, number):
        if not self.pdf.pageCount():
            return
        number = max(1, min(number, self.pdf.pageCount()))
        from PySide6.QtCore import QPointF
        self.viewer.pageNavigator().jump(number-1, QPointF())

    def sync_page(self, index):
        self.page_number.blockSignals(True)
        self.page_number.setValue(index+1)
        self.page_number.blockSignals(False)

    def actual_size(self):
        self.viewer.setZoomMode(QPdfView.ZoomMode.Custom)
        self.viewer.setZoomFactor(1.0)

    def import_files(self):
        self.office.require(*ROLES[:2])
        if not self.confirm_leave_draft():
            return
        paths, _ = QFileDialog.getOpenFileNames(self, "Nhập tài liệu", "", "PDF (*.pdf)")
        last, errors = None, []
        for path in paths:
            try:
                last = self.office.import_pdf(path)
            except Exception as exc:
                errors.append(f"{Path(path).name}: {exc}")
        self.refresh(last)
        if errors:
            raise ValueError("\n".join(errors))

    def edit(self, operation):
        self.office.require(*ROLES[:2])
        path = self.selected()
        form = EditDialog(operation, self.pdf.pageCount(), self.page_number.value(), self)
        if form.exec() != QDialog.DialogCode.Accepted:
            form.deleteLater()
            return
        QApplication.setOverrideCursor(Qt.CursorShape.WaitCursor)
        try:
            self.apply_edit(operation, form.page_values, form.text.toPlainText(), form.second, form.options())
        finally:
            QApplication.restoreOverrideCursor()
            form.deleteLater()
        self.statusBar().showMessage("Đã cập nhật bản nháp. Xem trên trang lớn rồi bấm Lưu bản mới.", 15000)

    def export(self):
        path = self.selected()
        target, _ = QFileDialog.getSaveFileName(self, "Lưu bản PDF ra ngoài", str(Path.home()/path.name), "PDF (*.pdf)")
        if target:
            if not target.lower().endswith(".pdf"):
                target += ".pdf"
                if Path(target).exists() and QMessageBox.question(self, "Tệp đã tồn tại", "Ghi đè tệp đích?") != QMessageBox.StandardButton.Yes:
                    return
            self.office.export_pdf(path, target)
            self.statusBar().showMessage(f"Đã lưu: {target}", 10000)

    def redact_regions(self):
        self.office.require(*ROLES[:2])
        path = self.selected()
        form = RedactionDialog(path, self.page_number.value(), self, source_bytes=self.draft.content)
        if form.exec() != QDialog.DialogCode.Accepted:
            form.deleteLater()
            return
        regions, dpi = form.regions, form.quality.currentData()
        form.deleteLater()
        progress = QProgressDialog("Đang tạo PDF đã xóa vùng…", "Hủy", 0, 100, self)
        progress.setWindowModality(Qt.WindowModality.WindowModal)
        progress.setMinimumDuration(0)
        progress.setAutoClose(False)
        progress.setAutoReset(False)
        def update(done, total):
            progress.setLabelText(f"Đang dựng lại trang {min(done+1, total)}/{total}…")
            progress.setValue(round(done/total*100))
            QApplication.processEvents()
            return not progress.wasCanceled()
        try:
            self.draft.redact(regions, dpi, update)
        except RedactionCanceled as exc:
            self.statusBar().showMessage(str(exc), 10000)
            return
        finally:
            progress.close()
        self.render_draft()
        self.statusBar().showMessage("Đã xóa vùng trên bản nháp. Có thể hoàn tác; chưa tạo file mới.", 15000)

    def new_printer(self):
        self.selected()
        printer = QPrinter(QPrinter.PrinterMode.HighResolution)
        printer.setResolution(300)
        printer.setDocName(self.selected().stem)
        return printer

    def print_document(self):
        printer = self.new_printer()
        dialog = QPrintDialog(printer, self)
        dialog.setWindowTitle("In tài liệu PDF")
        dialog.setMinMax(1, self.pdf.pageCount())
        dialog.setOption(QAbstractPrintDialog.PrintDialogOption.PrintPageRange, True)
        if dialog.exec() == QDialog.DialogCode.Accepted:
            progress = QProgressDialog("Đang chuẩn bị trang in…", "Dừng in", 0, 100, self)
            progress.setWindowModality(Qt.WindowModality.WindowModal)
            progress.setMinimumDuration(0)
            def update(done, total):
                progress.setLabelText(f"Đang gửi trang {min(done+1, total)}/{total}…")
                progress.setValue(round(done/total*100))
                QApplication.processEvents()
                return not progress.wasCanceled()
            try:
                finished = paint_pdf(self.pdf, printer, update)
                if finished:
                    self.office.record_print(self.selected(), self.hide_signatures.isChecked())
                self.statusBar().showMessage("Đã gửi tài liệu tới máy in." if finished else "Đã yêu cầu dừng in.", 10000)
            finally:
                progress.close()

    def print_preview(self):
        printer = self.new_printer()
        dialog = QPrintPreviewDialog(printer, self)
        dialog.setWindowTitle("Xem trước khi in")
        dialog.resize(1000, 750)
        dialog.paintRequested.connect(lambda device: self.safe(lambda: paint_pdf(self.pdf, device)))
        dialog.exec()

    def remove(self):
        path = self.selected()
        if not self.confirm_leave_draft():
            return
        if QMessageBox.question(self, "Thùng rác", f"Chuyển {path.name} vào thùng rác?") == QMessageBox.StandardButton.Yes:
            self.pdf.close()
            self.office.remove(path)
            self.draft = None
            self.refresh()

    def restore(self):
        files = self.office.trashed_files()
        if not files:
            QMessageBox.information(self, "Thùng rác", "Thùng rác đang trống.")
            return
        name, ok = QInputDialog.getItem(self, "Khôi phục PDF", "Chọn tài liệu:", [p.name for p in files], editable=False)
        if ok:
            self.refresh(self.office.restore(self.office.trash / name))

    def cenm(self, prefix):
        self.open_cenm_module("scan" if prefix == "CENMScan-v" else "audit")

    def open_cenm_module(self, mode):
        self.office.require(*ROLES[:2])
        if self.lookup_panel.busy:
            raise ValueError("Đang tra cứu hồ sơ. Chờ lượt đọc kết thúc trước khi mở công cụ Scan/Ký số.")
        manager = self.office.cenm_modules
        panel = self.cenm_panels[mode]
        if manager.active:
            if manager.mode == mode:
                self.workspaces.setCurrentWidget(panel)
                return
            if manager.state()["busy"]:
                self.workspaces.setCurrentWidget(self.cenm_panels[manager.mode])
                raise ValueError("Phiên CENM đang xử lý. Hãy đợi hoàn tất hoặc dừng trong thẻ hiện tại trước khi chuyển.")
            self._pending_cenm = mode
            manager.request_close()
            return
        self.lookup_dock.hide()
        self.workspaces.setCurrentWidget(panel)
        self.office.launch_cenm(ROOT, "CENMScan-v" if mode == "scan" else "CENMAudit-v", int(panel.surface.winId()))
        self.lookup_panel.failed("Phiên tra cứu đã đóng để dùng Scan/Ký số. Hồ sơ đã lưu vẫn xem ngoại tuyến được.")

    def close_cenm_module(self):
        manager = self.office.cenm_modules
        if manager.active and manager.state()["busy"]:
            raise ValueError("Đang xử lý hoặc có hộp thoại đang mở. Hãy đợi hoàn tất, hoặc bấm Dừng/Hủy trong mô-đun trước khi đóng phiên.")
        manager.request_close()

    def poll_cenm_module(self):
        manager = self.office.cenm_modules
        active = manager.active
        state = manager.state()
        if getattr(self.office, "shared", False) and self.office._module_started and not active:
            self.safe(self.office.module_idle)
        if active and manager.closing and state.get("ready") and not state["busy"] and not manager.command_path.exists():
            # A new action may have started between the last idle report and Close.
            # The native host rejects that Close; retry only after it is idle again.
            manager.request_close()
        for mode, panel in self.cenm_panels.items():
            selected = active and manager.mode == mode
            panel.open_button.setEnabled(not self._closing_cenm and not selected and self.office.current["role"] in ROLES[:2])
            panel.close_button.setEnabled(selected and state.get("ready", False) and not manager.closing)
            panel.placeholder.setVisible(not selected)
            if selected:
                panel.status.setText("Đang đóng phiên…" if manager.closing else
                                     "Đang mở mô-đun…" if not state.get("ready") else
                                     "Phiên CENM đang xử lý / có hộp thoại mở" if state["busy"] else "Phiên CENM sẵn sàng")
            else:
                panel.status.setText(manager.last_error or "Sẵn sàng mở phiên CENM.")
        if not active and self._pending_cenm:
            mode, self._pending_cenm = self._pending_cenm, None
            self.safe(lambda: self.open_cenm_module(mode))
        if not active and self._closing_cenm:
            self._closing_cenm = False
            self.close()

    def accounts(self):
        dialog = QDialog(self)
        dialog.setWindowTitle("Quản lý tài khoản")
        dialog.resize(600, 450)
        layout = QVBoxLayout(dialog)
        users = QListWidget()
        layout.addWidget(users)
        def reload_users():
            users.clear()
            for user in self.office.users():
                item = QListWidgetItem(f"{user['name']} • {user['role']} • {'Đã khóa' if user['disabled'] else 'Hoạt động'}")
                item.setData(Qt.ItemDataRole.UserRole, user["id"])
                users.addItem(item)
        def create():
            form = QDialog(dialog)
            form.setWindowTitle("Tạo tài khoản")
            fields = QFormLayout(form)
            name, password, role = QLineEdit(), QLineEdit(), QComboBox()
            password.setEchoMode(QLineEdit.EchoMode.Password)
            password.setPlaceholderText("Ít nhất 6 ký tự")
            role.addItems(ROLES)
            role.setCurrentIndex(1)
            fields.addRow("Tên tài khoản (trùng CENM nếu dùng trực tuyến)", name)
            fields.addRow("Mật khẩu ngoại tuyến ban đầu", password)
            fields.addRow("Vai trò", role)
            hint = QLabel("Đăng nhập CENM thành công sẽ đồng bộ mật khẩu trên máy theo tài khoản đó. Quyền này chỉ áp dụng trong app.")
            hint.setWordWrap(True)
            fields.addRow(hint)
            buttons = QDialogButtonBox(QDialogButtonBox.StandardButton.Ok | QDialogButtonBox.StandardButton.Cancel)
            fields.addRow(buttons)
            def save():
                self.office.add_user(name.text(), password.text(), role.currentText())
                form.accept()
                reload_users()
            buttons.accepted.connect(lambda: self.safe(save))
            buttons.rejected.connect(form.reject)
            form.exec()
        def toggle():
            if users.currentItem():
                self.office.toggle_user(users.currentItem().data(Qt.ItemDataRole.UserRole))
                reload_users()
        self.button(layout, "Tạo tài khoản", create)
        self.button(layout, "Khóa / mở khóa tài khoản đã chọn", toggle)
        reload_users()
        dialog.exec()

    def closeEvent(self, event):
        manager = self.office.cenm_modules
        if manager.active and manager.state()["busy"]:
            QMessageBox.information(self, "Phiên CENM đang mở", "Hãy đợi xử lý hoàn tất hoặc dừng an toàn trong thẻ Scan/Ký số, rồi đóng Office. Nếu đang mở hộp thoại, hãy đóng hộp thoại trước.")
            event.ignore()
            return
        if not self.confirm_leave_draft():
            event.ignore()
            return
        if not self.lookup_panel.stop():
            self._closing_when_idle = True
            event.ignore()
            return
        if manager.active:
            self._pending_cenm = None
            self._closing_cenm = True
            manager.request_close()
            event.ignore()
            return
        self.module_timer.stop()
        self.pdf.close()
        super().closeEvent(event)
