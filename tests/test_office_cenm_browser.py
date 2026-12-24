"""Exercise the actual Chrome/DOM adapter on a local fixture, never on CENM."""
import base64
from io import BytesIO
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"office"))
from pypdf import PdfWriter, PdfReader
from vpcc_office.config import PROJECT_ROOT
from vpcc_office.integrations.cenm import WebDriver, CenmSession, ORIGIN
from vpcc_office.integrations import cenm_dom as dom


class BrowserTests(unittest.TestCase):
    def test_real_dom_login_date_paging_selection_and_download(self):
        writer=PdfWriter(); writer.add_blank_page(width=300,height=400)
        pdf=BytesIO(); writer.write(pdf); writer.close()
        encoded=base64.b64encode(pdf.getvalue()).decode()
        html = '''<!doctype html><meta charset="utf-8">
        <input id="ctl00_ContentPlaceHolder1_MA_NSD"><input id="ctl00_ContentPlaceHolder1_pas" type="password">
        <button id="ctl00_ContentPlaceHolder1_log" onclick="window.entered=[document.getElementById('ctl00_ContentPlaceHolder1_MA_NSD').value,document.getElementById('ctl00_ContentPlaceHolder1_pas').value]">Đăng nhập</button>
        <input id="ctl00_ContentPlaceHolder1_NGAYD"><input id="ctl00_ContentPlaceHolder1_NGAYC" onchange="document.getElementById('ctl00_ContentPlaceHolder1_GR_lke_slide_an').value=1;renderList()">
        <input id="ctl00_ContentPlaceHolder1_GR_lke_slide_an" value="1" onchange="renderList()"><span id="ctl00_ContentPlaceHolder1_GR_lke_slide_trang">2</span>
        <span id="ctl00_ContentPlaceHolder1_NPa_cc">Công chứng</span>
        <table id="ctl00_ContentPlaceHolder1_GR_lke"></table>
        <table id="ctl00_ContentPlaceHolder1_GR_fi"></table><button onclick="downloadPdf()">Xem File</button>
        <script>
        window.b_so_id='';window.selectedFile=null;
        function renderList(){const p=Number(document.getElementById('ctl00_ContentPlaceHolder1_GR_lke_slide_an').value);
          const day=document.getElementById('ctl00_ContentPlaceHolder1_NGAYD').value;
          document.getElementById('ctl00_ContentPlaceHolder1_GR_lke').innerHTML=`<tr hang="${p}" onclick="b_so_id='${p}';renderFiles()"><td cot="so_id">${p}</td><td cot="so_hs">HS${p}</td><td cot="so_cc">000${p}</td><td cot="ngay_cc">${day}</td><td cot="ten_kh">${p===1?'Nguyễn Văn A':'Trần Thị B'}</td></tr>`;
        }
        function renderFiles(){document.getElementById('ctl00_ContentPlaceHolder1_GR_fi').innerHTML=`<tr hang="1" onclick="selectedFile={id_file:'f1',ten:'fixture.pdf',loai:'VB'}"><td cot="id_file">f1</td><td cot="ten">fixture.pdf</td><td cot="loai">VB</td></tr>`}
        function GridX_Fas_layGtriA(grid,key){return selectedFile?.[key]||''}
        function downloadPdf(){const raw=atob('PDF_PAYLOAD');const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([Uint8Array.from(raw,c=>c.charCodeAt(0))],{type:'application/pdf'}));a.download='fixture.pdf';document.body.appendChild(a);a.click();a.remove()}
        renderList();</script>'''.replace('PDF_PAYLOAD',encoded)
        with tempfile.TemporaryDirectory() as temp:
            driver=WebDriver(PROJECT_ROOT,Path(temp))
            try:
                driver.command("POST","/url",{"url":"data:text/html;base64,"+base64.b64encode(html.encode()).decode()})
                button=driver.execute(dom.LOGIN,"fixture-user","fixture-password")
                driver.click(button)
                self.assertEqual(driver.execute("return window.entered"),["fixture-user","fixture-password"])
                session=CenmSession(PROJECT_ROOT,Path(temp),driver=driver)
                session.username="fixture-user";session.authenticated=True
                with patch.object(session,"_origin",return_value=urlsplit(ORIGIN+"/App_form/pcchs/pcchs_hs.aspx")):
                    rows=session.lookup_date("2026-12-17")
                    self.assertEqual([r["scc"] for r in rows],["0001","0002"])
                    self.assertEqual(rows[0]["name"],"Nguyễn Văn A")
                    files=session.attachments("1")
                    self.assertEqual(files,[{"id":"f1","name":"fixture.pdf","type":"VB"}])
                    content=session.download("1",files[0])
                    self.assertEqual(len(PdfReader(BytesIO(content)).pages),1)
                    self.assertFalse(list(driver.downloads.glob("*.pdf")))
            finally:
                driver.close()


if __name__ == "__main__": unittest.main()
