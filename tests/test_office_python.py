import os
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "office"))
from vpcc_office.services.office import Office, ROLES
from pypdf import PdfReader, PdfWriter


class OfficeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.office = Office(self.root / "data")
        self.office.add_user("admin", "123456", ROLES[0])
        self.assertTrue(self.office.login("admin", "123456"))
        self.source = self.root / "fixture.pdf"
        writer = PdfWriter()
        for _ in range(3):
            writer.add_blank_page(width=300, height=400)
        writer.write(self.source)
        writer.close()
        self.doc = self.office.import_pdf(self.source)

    def tearDown(self):
        self.office.close()
        self.temp.cleanup()

    def test_password_and_permissions(self):
        with self.assertRaises(ValueError):
            self.office.add_user("short", "12345", ROLES[1])
        self.office.add_user("viewer", "abcdef", ROLES[2])
        self.assertFalse(self.office.login("viewer", "wrong"))
        self.assertIsNone(self.office.current)
        self.assertTrue(self.office.login("VIEWER", "abcdef"))
        for operation in [lambda: self.office.import_pdf(self.source),
                          lambda: self.office.remove(self.doc),
                          lambda: self.office.edit(self.doc, "rotate", {1}),
                          lambda: self.office.redact(self.doc, {1: [(0, 0, .2, .2)]}),
                          lambda: self.office.add_user("bad", "123456", ROLES[0]),
                          lambda: self.office.launch_cenm(self.root, "CENMScan-v")]:
            with self.assertRaises(PermissionError):
                operation()

    def test_pdf_operations(self):
        output = self.office.edit(self.doc, "delete", {2})
        self.assertEqual(len(PdfReader(output).pages), 2)
        self.assertEqual(len(PdfReader(self.doc).pages), 3)
        output = self.office.edit(self.doc, "rotate", {1})
        self.assertEqual(PdfReader(output).pages[0].rotation, 90)
        output = self.office.edit(self.doc, "extract", {3})
        self.assertEqual(len(PdfReader(output).pages), 1)
        output = self.office.edit(self.doc, "merge", second=self.source)
        self.assertEqual(len(PdfReader(output).pages), 6)
        output = self.office.edit(self.doc, "note", {1}, "Ghi chú tiếng Việt")
        self.assertEqual(PdfReader(output).pages[0]["/Annots"][0].get_object()["/Contents"], "Ghi chú tiếng Việt")

    def test_validation_and_trash(self):
        for pages in [{0}, {4}, {1, 2, 3}]:
            with self.assertRaises(ValueError):
                self.office.edit(self.doc, "delete", pages)
        with self.assertRaises(ValueError):
            self.office.remove(self.source)
        self.assertEqual(self.office.parse_pages("1, 2,2", 3), {1, 2})
        trash = self.office.remove(self.doc)
        self.assertFalse(self.doc.exists())
        restored = self.office.restore(trash)
        self.assertTrue(restored.exists())
        self.assertFalse(trash.exists())

    def test_page_ranges_order_and_export(self):
        self.assertEqual(self.office.parse_pages("1,2-3", 3), {1, 2, 3})
        for value in ("3-1", "1-99", "", "0", "1,a"):
            with self.assertRaises(ValueError):
                self.office.parse_pages(value, 3)
        # Distinguishable page sizes prove the requested order is preserved.
        writer = PdfWriter()
        for width in (200, 300, 400):
            writer.add_blank_page(width=width, height=500)
        custom = self.root / "ordered.pdf"
        writer.write(custom)
        writer.close()
        source = self.office.import_pdf(custom)
        output = self.office.edit(source, "reorder", [3, 1, 2])
        self.assertEqual([float(p.mediabox.width) for p in PdfReader(output).pages], [400, 200, 300])
        for order in ([1, 1, 2], [1, 2], [1, 2, 4]):
            with self.assertRaises(ValueError):
                self.office.edit(source, "reorder", order)
        exported = self.office.export_pdf(output, self.root / "export.pdf")
        self.assertEqual(output.read_bytes(), exported.read_bytes())
        with self.assertRaises(ValueError):
            self.office.export_pdf(output, source)

    @staticmethod
    def qt_app():
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtWidgets import QApplication
        app = QApplication.instance() or QApplication([])
        from PySide6.QtGui import QFontDatabase
        for font in ("segoeui.ttf", "arial.ttf"):
            QFontDatabase.addApplicationFont(str(Path(os.environ.get("WINDIR", "C:/Windows"))/"Fonts"/font))
        return app

    def test_visible_text_and_image(self):
        app = self.qt_app()
        from PySide6.QtGui import QImage, QColor
        from PySide6.QtPdf import QPdfDocument
        output = self.office.edit(self.doc, "text", {1}, "Văn phòng công chứng", options={"x": 10, "y": 10})
        self.assertIn("Văn", PdfReader(output).pages[0].extract_text())
        self.assertEqual(PdfReader(output).pages[1].extract_text(), "")
        self.assertEqual(PdfReader(self.doc).pages[0].extract_text(), "")
        image = QImage(80, 40, QImage.Format.Format_RGB32)
        image.fill(QColor("#e53935"))
        path = self.root / "stamp.png"
        self.assertTrue(image.save(str(path)))
        output = self.office.edit(self.doc, "image", {2}, options={"image": str(path), "x": 10, "y": 10, "image_width": 30})
        self.assertTrue(PdfReader(output).pages[1].images)
        # Test overlays on a rotated PDF too.
        rotated = self.office.edit(self.doc, "rotate", {1})
        text_rotated = self.office.edit(rotated, "text", {1}, "Kiểm tra", options={"x": 5, "y": 5})
        self.assertEqual(PdfReader(text_rotated).pages[0].rotation, 0)
        self.assertIn("Kiểm", PdfReader(text_rotated).pages[0].extract_text())
        with self.assertRaises(ValueError):
            self.office.edit(self.doc, "image", {1}, options={"image": str(path), "image_width": 900})

    def test_print_to_pdf_range_and_cancel(self):
        app = self.qt_app()
        from PySide6.QtPdf import QPdfDocument
        from PySide6.QtPrintSupport import QPrinter
        from vpcc_office.pdf.output import paint_pdf, print_page_indices
        document = QPdfDocument()
        document.load(str(self.doc))
        printer = QPrinter(QPrinter.PrinterMode.HighResolution)
        printer.setResolution(150)
        printer.setOutputFormat(QPrinter.OutputFormat.PdfFormat)
        target = self.root / "printed.pdf"
        printer.setOutputFileName(str(target))
        printer.setPrintRange(QPrinter.PrintRange.PageRange)
        printer.setFromTo(2, 3)
        self.assertEqual(print_page_indices(printer, 3), [1, 2])
        updates = []
        self.assertTrue(paint_pdf(document, printer, lambda done, total: updates.append((done, total)) or True))
        self.assertEqual(len(PdfReader(target).pages), 2)
        self.assertEqual(updates[-1], (2, 2))
        printer.setPageOrder(QPrinter.PageOrder.LastPageFirst)
        self.assertEqual(print_page_indices(printer, 3), [2, 1])
        printer.setOutputFileName(str(self.root / "canceled.pdf"))
        self.assertFalse(paint_pdf(document, printer, lambda *_: False))
        document.close()

    def test_empty_state_selection_and_edit_form(self):
        app = self.qt_app()
        from vpcc_office.ui.window import Window, EditDialog, STYLE
        app.setStyle("Fusion")
        app.setStyleSheet(STYLE)
        window = Window(self.office)
        self.assertEqual(window.preview_stack.currentIndex(), 0)
        self.assertTrue(all(not b.isEnabled() for b, _ in window.document_buttons))
        window.refresh(self.doc)
        window.resize(1000, 650)
        window.show()
        app.processEvents()
        self.assertEqual(window.preview_stack.currentIndex(), 1)
        window.tabs.setCurrentIndex(1)
        app.processEvents()
        tab = window.tabs.widget(1)
        from PySide6.QtWidgets import QPushButton
        for button in tab.findChildren(QPushButton):
            self.assertLessEqual(button.geometry().right(), tab.width())
        window.tabs.setCurrentIndex(2)
        app.processEvents()
        print_tab = window.tabs.widget(2)
        for button in print_tab.findChildren(QPushButton):
            self.assertLessEqual(button.geometry().right(), print_tab.width())
        self.assertLessEqual(window.width(), 1000)
        window.tabs.setCurrentIndex(1)
        captures = Path(__file__).parent / "results"
        captures.mkdir(exist_ok=True)
        window.grab().save(str(captures / "office-python-ui.png"))
        window.search.setText("fixture")
        self.assertEqual(window.selected(), self.doc)
        window.go_page(2)
        self.assertEqual(window.page_number.value(), 2)
        form = EditDialog("text", 3, 2, window)
        form.text.setPlainText("Nội dung mới")
        form.validate()
        self.assertEqual(form.page_values, [2])
        window.search.setText("khong-co-tai-lieu")
        self.assertEqual(window.preview_stack.currentIndex(), 0)
        self.assertTrue(all(not b.isEnabled() for b, _ in window.document_buttons))
        window.close()

    def redaction_fixture(self):
        app = self.qt_app()
        from PySide6.QtCore import QMarginsF, QRectF, QSizeF
        from PySide6.QtGui import QColor, QFont, QPageLayout, QPageSize, QPainter, QPdfWriter
        path = self.root / "qr-signature.pdf"
        writer = QPdfWriter(str(path))
        writer.setResolution(72)
        writer.setPageSize(QPageSize(QSizeF(300, 400), QPageSize.Unit.Point))
        writer.setPageMargins(QMarginsF(0, 0, 0, 0), QPageLayout.Unit.Point)
        painter = QPainter(writer)
        painter.setFont(QFont("Arial", 12))
        painter.drawText(35, 65, "QR_SECRET_PAYLOAD")
        painter.fillRect(QRectF(30, 40, 90, 90), QColor("black"))
        painter.fillRect(QRectF(150, 300, 100, 20), QColor("#164fd4"))
        painter.fillRect(QRectF(10, 350, 20, 20), QColor("black"))
        writer.newPage()
        painter.fillRect(QRectF(30, 40, 90, 90), QColor("#1a902b"))
        painter.end()
        del writer
        reader = PdfReader(path)
        copy = PdfWriter()
        for page in reader.pages:
            copy.add_page(page)
        copy.add_attachment("original-qr.txt", b"PRIVATE_QR_ATTACHMENT")
        copy.add_metadata({"/Subject": "PRIVATE_QR_METADATA"})
        enriched = self.root / "with-hidden-data.pdf"
        copy.write(enriched)
        copy.close()
        return self.office.import_pdf(enriched)

    def test_redaction_removes_pixels_text_and_hidden_data(self):
        app = self.qt_app()
        from PySide6.QtCore import QSize
        from PySide6.QtGui import QImage
        from PySide6.QtPdf import QPdfDocument
        source = self.redaction_fixture()
        original = source.read_bytes()
        rectangles = {1: [(.08, .08, .34, .28), (.48, .73, .40, .10)]}
        output = self.office.redact(source, rectangles, dpi=150)
        self.assertEqual(source.read_bytes(), original)
        result = PdfReader(output)
        self.assertEqual(len(result.pages), 2)
        self.assertFalse(result.attachments)
        self.assertNotIn("PRIVATE_QR_METADATA", str(result.metadata))
        self.assertNotIn("/AcroForm", result.trailer["/Root"])
        for page in result.pages:
            self.assertEqual(page.extract_text(), "")
            self.assertFalse(page.get("/Annots").get_object() if page.get("/Annots") else [])
            self.assertEqual(len(page.images), 1)
            image_object = next(ref.get_object() for ref in page["/Resources"]["/XObject"].values()
                                if ref.get_object()["/Subtype"] == "/Image")
            raw = image_object.get_data()
            pixels = QImage.fromData(raw)
            w, h = int(image_object["/Width"]), int(image_object["/Height"])
            if pixels.isNull():
                self.assertEqual(len(raw), w*h*3)
                pixels = QImage(raw, w, h, w*3, QImage.Format.Format_RGB888).copy()
            if page == result.pages[0]:
                for x, y in ((.2, .2), (.6, .77)):
                    self.assertTrue(all(c >= 250 for c in pixels.pixelColor(int(x*w), int(y*h)).getRgb()[:3]))
                self.assertTrue(all(c <= 20 for c in pixels.pixelColor(int(.06*w), int(.9*h)).getRgb()[:3]))
        document = QPdfDocument()
        document.load(str(output))
        image = document.render(0, QSize(300, 400))
        self.assertGreater(image.pixelColor(60, 80).red(), 250)
        self.assertGreater(image.pixelColor(180, 308).blue(), 250)
        self.assertLess(image.pixelColor(20, 360).red(), 20)
        # The untouched page remains visible and has the same dimensions.
        self.assertEqual(document.pageCount(), 2)
        self.assertEqual(document.pagePointSize(0).width(), 300)
        image = document.render(1, QSize(300, 400))
        self.assertLess(image.pixelColor(60, 80).red(), 80)
        document.close()

    def test_redaction_validation_cancel_and_source_change(self):
        self.qt_app()
        from vpcc_office.pdf.redaction import RedactionCanceled
        import hashlib
        valid = {1: [(0, 0, .2, .2)]}
        before = set(self.office.files())
        for regions in ({}, {0: [(0, 0, .1, .1)]}, {4: [(0, 0, .1, .1)]},
                        {1: [(-.1, 0, .2, .2)]}, {1: [(0, 0, 0, .1)]},
                        {1: [(0, 0, float("nan"), .1)]}, {1: [(.9, 0, .2, .1)]}):
            with self.assertRaises(ValueError):
                self.office.redact(self.doc, regions, dpi=150)
        with self.assertRaises(RedactionCanceled):
            self.office.redact(self.doc, valid, dpi=150, progress=lambda done, total: done < 1)
        with self.assertRaises(ValueError):
            self.office.redact(self.doc, valid, dpi=25)
        with self.assertRaises(ValueError):
            self.office.redact(self.doc, valid, dpi=150, expected_hash=hashlib.sha256(b"old").hexdigest())
        self.assertEqual(set(self.office.files()), before)
        self.assertFalse(list(self.office.documents.glob("*.tmp")))

    def test_redaction_rotated_crop_and_page_size(self):
        self.qt_app()
        source = self.redaction_fixture()
        reader = PdfReader(source)
        writer = PdfWriter()
        first = writer.add_page(reader.pages[0])
        first.cropbox.lower_left = (10, 20)
        first.cropbox.upper_right = (290, 380)
        first.rotate(90)
        second = writer.add_blank_page(width=500, height=200)
        altered = self.root / "rotated-crop.pdf"
        writer.write(altered)
        writer.close()
        source = self.office.import_pdf(altered)
        output = self.office.redact(source, {1: [(0, 0, .5, .5)]}, dpi=150)
        pages = PdfReader(output).pages
        self.assertAlmostEqual(float(pages[0].mediabox.width), 360, delta=1)
        self.assertAlmostEqual(float(pages[0].mediabox.height), 280, delta=1)
        self.assertAlmostEqual(float(pages[1].mediabox.width), 500, delta=1)
        self.assertAlmostEqual(float(pages[1].mediabox.height), 200, delta=1)

    def test_redaction_mouse_zoom_preview_and_undo(self):
        app = self.qt_app()
        from PySide6.QtCore import QPointF, Qt
        from PySide6.QtTest import QTest
        from vpcc_office.ui.redaction_dialog import RedactionDialog
        from vpcc_office.ui.window import STYLE
        app.setStyleSheet(STYLE)
        source = self.redaction_fixture()
        dialog = RedactionDialog(source)
        dialog.show()
        app.processEvents()
        self.assertFalse(dialog.save_button.isEnabled())
        canvas = dialog.canvas
        canvas.zoom(1.25)
        rect = canvas.sceneRect()
        start = canvas.mapFromScene(QPointF(rect.width()*.1, rect.height()*.1))
        end = canvas.mapFromScene(QPointF(rect.width()*.4, rect.height()*.4))
        QTest.mousePress(canvas.viewport(), Qt.MouseButton.LeftButton, pos=start)
        QTest.mouseMove(canvas.viewport(), end)
        QTest.mouseRelease(canvas.viewport(), Qt.MouseButton.LeftButton, pos=end)
        app.processEvents()
        self.assertEqual(len(dialog.regions[1]), 1)
        x, y, w, h = dialog.regions[1][0]
        self.assertAlmostEqual(x, .1, delta=.01)
        self.assertAlmostEqual(y, .1, delta=.01)
        self.assertAlmostEqual(w, .3, delta=.01)
        dialog.preview_toggle.setChecked(True)
        self.assertTrue(dialog.canvas.preview)
        pixmap = dialog.canvas.scene().items()[0].pixmap().toImage()
        self.assertGreater(pixmap.pixelColor(round(rect.width()*.2), round(rect.height()*.2)).red(), 250)
        captures = Path(__file__).parent / "results"
        captures.mkdir(exist_ok=True)
        dialog.grab().save(str(captures / "office-redaction-preview.png"))
        dialog.undo()
        self.assertFalse(dialog.regions)
        self.assertFalse(dialog.save_button.isEnabled())
        dialog.preview_toggle.setChecked(False)
        dialog.add_region((.1, .1, .2, .2))
        from unittest.mock import patch
        with patch("vpcc_office.ui.redaction_dialog.QInputDialog.getText", return_value=("2", True)):
            dialog.apply_pages()
        self.assertEqual(dialog.regions[2], dialog.regions[1])
        dialog.undo()
        self.assertNotIn(2, dialog.regions)
        dialog.page.setValue(2)
        self.assertEqual(dialog.region_list.count(), 0)
        dialog.add_region((.5, .5, .1, .1))
        self.assertEqual(len(dialog.regions), 2)
        dialog.reject()

    def test_hide_signature_layer_without_changing_original(self):
        app = self.qt_app()
        from io import BytesIO
        from pypdf.generic import (ArrayObject, DictionaryObject, DecodedStreamObject,
                                   FloatObject, NameObject, NumberObject)
        from PySide6.QtCore import QSize
        from PySide6.QtPdf import QPdfDocument
        from vpcc_office.ui.window import Window
        from vpcc_office.pdf.rendering import prepare_display_pdf
        writer = PdfWriter()
        page = writer.add_blank_page(width=300, height=400)
        appearance = DecodedStreamObject()
        appearance.set_data(b"0 0 0 rg 0 0 60 60 re f")
        appearance.update({NameObject("/Type"): NameObject("/XObject"),
                           NameObject("/Subtype"): NameObject("/Form"),
                           NameObject("/BBox"): ArrayObject([NumberObject(v) for v in (0,0,60,60)]),
                           NameObject("/Resources"): DictionaryObject()})
        widget = DictionaryObject({NameObject("/Type"): NameObject("/Annot"),
            NameObject("/Subtype"): NameObject("/Widget"), NameObject("/FT"): NameObject("/Sig"),
            NameObject("/F"): NumberObject(132),
            NameObject("/Rect"): ArrayObject([NumberObject(v) for v in (30,40,90,100)]),
            NameObject("/AP"): DictionaryObject({NameObject("/N"): writer._add_object(appearance)})})
        page[NameObject("/Annots")] = ArrayObject([writer._add_object(widget)])
        source = self.root/"signature.pdf"
        writer.write(source)
        writer.close()
        path = self.office.import_pdf(source)
        original = path.read_bytes()
        shown = prepare_display_pdf(original, show_signatures=True)
        hidden = prepare_display_pdf(original, show_signatures=False)
        # Main viewer and the print job use the same selected display copy.
        window = Window(self.office)
        window.refresh(path)
        self.assertTrue(window.hide_signatures.isChecked())
        image = window.pdf.render(0, QSize(300,400))
        color = image.pixelColor(50,330)
        self.assertTrue(color.alpha() == 0 or color.red() > 250)
        window.hide_signatures.setChecked(False)
        app.processEvents()
        image = window.pdf.render(0, QSize(300,400))
        self.assertLess(image.pixelColor(50,330).red(), 20)
        window.close()
        self.assertEqual(path.read_bytes(), original)
        self.assertFalse(PdfReader(BytesIO(hidden)).pages[0].get("/Annots"))
        self.assertIn(b"VPCCAppearance", PdfReader(BytesIO(shown)).pages[0].get_contents().get_data())

    def test_disabled_session(self):
        self.office.add_user("staff", "123456", ROLES[1])
        other = Office(self.office.root)
        try:
            self.assertTrue(other.login("staff", "123456"))
            self.office.toggle_user(other.current_id)
            with self.assertRaises(PermissionError):
                other.import_pdf(self.source)
            self.assertFalse(other.login("staff", "123456"))
        finally:
            other.close()

    def test_qt_preview_and_roles(self):
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtWidgets import QApplication, QPushButton
        from PySide6.QtPdf import QPdfDocument
        from vpcc_office.ui.window import Window
        app = QApplication.instance() or QApplication([])
        window = Window(self.office)
        window.refresh(self.doc)
        app.processEvents()
        self.assertEqual(window.pdf.pageCount(), 3)
        self.assertEqual(window.pdf.error(), QPdfDocument.Error.None_)
        window.close()
        self.office.add_user("readonly", "123456", ROLES[2])
        self.office.login("readonly", "123456")
        viewer = Window(self.office)
        buttons = {b.text(): b for b in viewer.findChildren(QPushButton)}
        self.assertFalse(buttons["Nhập PDF"].isEnabled())
        self.assertNotIn("Tài khoản", buttons)
        viewer.close()


if __name__ == "__main__":
    unittest.main()
