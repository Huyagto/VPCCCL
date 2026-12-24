"""Read one exact CENM attachment for diagnosis; never upload or sign."""
from pathlib import Path
import ctypes
from ctypes import wintypes
import hashlib
import json
import re
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "office"))
from vpcc_office.integrations.cenm import CenmSession


class Blob(ctypes.Structure):
    _fields_ = [("size", wintypes.DWORD), ("data", ctypes.POINTER(ctypes.c_ubyte))]


def credentials():
    crypt = ctypes.WinDLL("crypt32", use_last_error=True)
    crypt.CryptUnprotectData.argtypes = [ctypes.POINTER(Blob), ctypes.c_void_p,
        ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(Blob)]
    crypt.CryptUnprotectData.restype = wintypes.BOOL
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.LocalFree.argtypes = [ctypes.c_void_p]
    cipher = (ROOT / "CENMAudit/login.dat").read_bytes()
    buffer = ctypes.create_string_buffer(cipher)
    source = Blob(len(cipher), ctypes.cast(buffer, ctypes.POINTER(ctypes.c_ubyte)))
    plain = Blob()
    if not crypt.CryptUnprotectData(ctypes.byref(source), None, None, None, None, 1, ctypes.byref(plain)):
        raise RuntimeError("Saved credentials unavailable for current Windows account")
    try:
        return ctypes.string_at(plain.data, plain.size).decode("utf-8").split("\n", 1)
    finally:
        ctypes.memset(plain.data, 0, plain.size)
        kernel.LocalFree(plain.data)


def main():
    day, dossier_id, file_id, account_key = sys.argv[1:5]
    if not dossier_id.isdigit() or not re.fullmatch(r"[A-F0-9]{32}", file_id):
        raise ValueError("Invalid exact dossier/file identity")
    output = ROOT / "tests/results" / ("cenm-file-diagnostics-" + dossier_id)
    output.mkdir(parents=True, exist_ok=True)
    username, password = credentials()
    if hashlib.sha256(username.strip().lower().encode()).hexdigest().upper()[:32] != account_key:
        raise RuntimeError("Account does not match report scope")
    session = None
    try:
        session = CenmSession(ROOT, output)
        session.login(username, password)
        username = password = None
        session._dossier_window()
        source = (ROOT / "legacy/cenm/cenm_dates.ps1").read_text(encoding="utf-8-sig")
        script = re.search(r"function Set-CenmAllUsers.*?\$script\s*=\s*@'\s*\n(.*?)\n'@", source, re.S).group(1)
        session.driver.execute(script, True)
        session._idle()
        if not session.driver.execute(script, False).get("all"):
            raise RuntimeError("Authorized all-users view was not confirmed")
        rows = session.lookup_date(day)
        matches = [row for row in rows if row["id"] == dossier_id]
        if len(matches) != 1:
            raise RuntimeError("Exact dossier absent from verified date results")
        session._page(matches[0]["page"])
        batch_source = (ROOT / "legacy/cenm/cenm_batch.ps1").read_text(encoding="utf-8-sig")
        select_script = re.search(r"function Select-CenmDossierRow.*?\$script\s*=\s*@'\s*\n(.*?)\n'@", batch_source, re.S).group(1)
        cell = session.driver.execute(select_script, dossier_id, False)
        session.driver.click(cell)
        time.sleep(.6)
        session._idle()
        session.driver.execute("if(window.b_choAct)clearTimeout(window.b_choAct);pcchs_hs_P_CHUYEN_HANG(0);return true;")
        session._idle()
        session._wait(lambda: session.driver.execute("return String(window.b_so_id||'')===arguments[0];", dossier_id))
        tab_script = re.search(r"function Click-CenmNotarizationTab.*?\$script\s*=\s*@'\s*\n(.*?)\n'@", source, re.S).group(1)
        session._wait(lambda: session.driver.execute(tab_script, True).get("active"))
        session._idle()
        time.sleep(2)
        if not session.driver.execute(tab_script, False).get("active"):
            raise RuntimeError("Notarization view did not remain active")
        audit_source = (ROOT / "legacy/cenm/cenm_audit.ps1").read_text(encoding="utf-8-sig")
        attachment_script = re.search(r"function Get-CenmAuditAttachments.*?\$script\s*=\s*@'\s*\n(.*?)\n'@", audit_source, re.S).group(1)
        def loaded_attachments():
            value = session.driver.execute(attachment_script, dossier_id)
            return value if value and value.get("files") else None
        model = session._wait(loaded_attachments)
        files = model["files"]
        (output / "attachment-identities.json").write_text(json.dumps({"dossier_id": dossier_id, "files": files}, ensure_ascii=False, indent=2), encoding="utf-8")
        selected = [item for item in files if item.get("id") == file_id]
        if len(selected) != 1:
            raise RuntimeError("Exact file identity absent or ambiguous")
        getter_evidence = session.driver.command("POST", "/execute/async", {"script": """
const [expectedRow,fileId]=arguments,done=arguments[arguments.length-1];
if(String(window.b_so_id)!==expectedRow){done({error:'dossier_changed'});return;}
spcchs.Fs_HS_FILE_B64_BYIDFILE(form_Fs_nsd(),fileId,'TC',function(value){
 const input=String(value||'').split('#')[0].trim();
 const valid=!!input&&/^[A-Za-z0-9+/=\\r\\n]+$/.test(input);
 let header='';if(valid){try{header=[...atob(input.replace(/\\s/g,'').slice(0,24)).slice(0,8)].map(c=>c.charCodeAt(0).toString(16).padStart(2,'0')).join('');}catch(_){}}
 done({inputLength:input.length,validBase64:valid,headerHex:header,businessError:/^loi:/i.test(input)?input.slice(0,800):null});
},function(){done({error:'read_service_failed'});},function(){done({error:'read_service_timeout'});});
""", "args": [dossier_id, file_id]})
        (output / "signing-source-evidence.json").write_text(json.dumps(getter_evidence, ensure_ascii=False, indent=2), encoding="utf-8")
        view_script = re.search(r"function Get-CenmAuditAttachmentControl.*?\$script\s*=\s*@'\s*\n(.*?)\n'@", audit_source, re.S).group(1)
        button = session.driver.execute(view_script, dossier_id, selected[0], "View", model["number"], False)
        before = set(session.driver.downloads.iterdir())
        session.driver.click(button)
        def downloaded():
            candidates = [p for p in session.driver.downloads.iterdir() if p not in before and p.is_file() and not p.name.endswith((".crdownload", ".tmp"))]
            if len(candidates) > 1:
                raise RuntimeError("Ambiguous download")
            return candidates[0] if candidates else None
        received = session._wait(downloaded, seconds=45)
        download_tab = session.driver.command("POST", "/window/new", {"type": "tab"})
        session.driver.command("POST", "/window", {"handle": download_tab["handle"]})
        session.driver.command("POST", "/url", {"url": "chrome://downloads/"})
        def download_complete():
            value = session.driver.execute("""
const manager=document.querySelector('downloads-manager');
const items=manager?.shadowRoot?.querySelector('#downloadsList')?.items||[];
if(items.length!==1)return null;
const item=items[0];
return {state:item.state,fileName:item.fileName,receivedBytes:item.receivedBytes,totalBytes:item.totalBytes};
""")
            if value:
                (output / "chrome-download-state.json").write_text(json.dumps(value, indent=2), encoding="utf-8")
            return value if value and value.get("state") in ("COMPLETE", 2) else None
        download_state = session._wait(download_complete, seconds=45)
        if download_state.get("fileName") != received.name:
            raise RuntimeError("Chrome download identity changed")
        if received.stat().st_size > 100 * 1024**2:
            raise RuntimeError("Diagnostic download exceeds limit")
        content = received.read_bytes()
        payload_evidence = {"dossier_id": dossier_id, "file_id": file_id,
            "bytes": len(content), "prefix_hex": content[:16].hex(),
            "pdf_header_offset": content[:2048].find(b"%PDF-"),
            "html": b"<html" in content[:2048].lower() or b"<!doctype html" in content[:2048].lower(),
            "sha256": hashlib.sha256(content).hexdigest().upper(), "chrome_download": download_state}
        (output / "payload-evidence.json").write_text(json.dumps(payload_evidence, indent=2), encoding="utf-8")
        if not content.lstrip().startswith(b"%PDF-"):
            (output / (file_id + ".received")).write_bytes(content)
            print(json.dumps(payload_evidence))
            raise RuntimeError("Server did not return a PDF")
        target = output / (file_id + ".pdf")
        target.write_bytes(content)
        result = {"date": day, "dossier_id": dossier_id, "file_id": file_id,
                  "bytes": len(content), "sha256": hashlib.sha256(content).hexdigest().upper()}
        (output / "download-evidence.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
        print(json.dumps(result))
    finally:
        username = password = None
        if session:
            session.close()


if __name__ == "__main__":
    main()
