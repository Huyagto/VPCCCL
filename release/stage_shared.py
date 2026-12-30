"""Stage a verified Office package and source snapshot on an authorized share."""
from pathlib import Path
import hashlib
import json
import os
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'office'))
from vpcc_office.config import data_directory
from vpcc_office.services.storage import copy_local
from vpcc_office.version import VERSION


def main():
    destination = Path(sys.argv[1])
    destination.mkdir(parents=True, exist_ok=True)
    snapshot = destination/'DU-LIEU-CHO-KICH-HOAT'
    if snapshot.exists(): raise RuntimeError('Snapshot already exists; do not merge or overwrite it')
    staging = ROOT/'release/.build-temp'/('share-source-'+VERSION)
    if staging.exists(): raise RuntimeError('Local verified source snapshot already exists; inspect it before restaging')
    copy_local(data_directory(), staging, legacy_root=ROOT)
    shutil.copytree(staging,snapshot)
    checked=0
    for path in staging.rglob('*'):
        if path.is_file():
            if hashlib.sha256(path.read_bytes()).digest()!=hashlib.sha256((snapshot/path.relative_to(staging)).read_bytes()).digest(): raise RuntimeError('Snapshot checksum mismatch')
            checked+=1
    for name in (f'VPCCOffice-v{VERSION}.exe',f'VPCCOffice-v{VERSION}.exe.SHA256.txt',f'VPCCOffice-{VERSION}-win64.msi',f'VPCCOffice-{VERSION}-win64.msi.SHA256.txt'):
        source=ROOT/'dist'/name; target=destination/name
        if target.exists(): raise RuntimeError('Release file already exists; do not overwrite a shared running app')
        shutil.copy2(source,target)
        if hashlib.sha256(source.read_bytes()).digest()!=hashlib.sha256(target.read_bytes()).digest(): raise RuntimeError('Release copy checksum mismatch')
    for source,name in ((ROOT/'office/USER-GUIDE.txt','HUONG-DAN.txt'),(ROOT/'office/LAN-SETUP.md','LAN-SETUP.md'),(ROOT/'release/activate_share.ps1','KICH-HOAT-TREN-PC-SCAN.ps1')):
        shutil.copy2(source,destination/name)
    command='@echo off\r\npowershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0KICH-HOAT-TREN-PC-SCAN.ps1"\r\npause\r\n'
    (destination/'KICH-HOAT-TREN-PC-SCAN.cmd').write_text(command,encoding='ascii',newline='')
    (destination/'MO-VPCC-OFFICE.cmd').write_text('@echo off\r\nstart "" "%~dp0VPCCOffice-v'+VERSION+'.exe"\r\n',encoding='ascii',newline='')
    result={'version':VERSION,'destination':str(destination),'snapshot_files_verified':checked,'activated':False,'source_preserved':True}
    (destination/'TRANG-THAI-TRIEN-KHAI.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
    print(json.dumps(result,ensure_ascii=False))


if __name__=='__main__':main()
