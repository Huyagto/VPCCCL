"""Stage a verified Office package and source snapshot on an authorized share."""
from pathlib import Path
import hashlib
import json
import os
import shutil
import sys
import sqlite3
import tempfile
import zipfile
from contextlib import closing

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'office'))
from vpcc_office.config import data_directory
from vpcc_office.services.storage import copy_local
from vpcc_office.version import VERSION


def main():
    destination = Path(sys.argv[1])
    destination.mkdir(parents=True, exist_ok=True)
    snapshot = destination/'DU-LIEU-CHO-KICH-HOAT.zip'
    if snapshot.exists(): raise RuntimeError('Snapshot already exists; do not merge or overwrite it')
    from PySide6.QtCore import QLockFile
    from vpcc_office.integrations.cenm import active_legacy_tools
    if active_legacy_tools(): raise RuntimeError('Close all CENM sessions before taking a snapshot')
    source_root=data_directory()
    lock=QLockFile(str(source_root/'office.lock'));lock.setStaleLockTime(0)
    if not lock.tryLock(0): raise RuntimeError('Office source is in use')
    checked=0
    local_archive=ROOT/'release/.build-temp'/('share-source-'+VERSION+'.zip')
    checks={}
    try:
        with tempfile.TemporaryDirectory(prefix='office-share-backup-') as temporary:
            database=Path(temporary)/'office.sqlite3'
            with closing(sqlite3.connect(source_root/'office.sqlite3')) as original,closing(sqlite3.connect(database)) as backup:
                original.backup(backup)
                if backup.execute('PRAGMA quick_check').fetchone()[0]!='ok':raise RuntimeError('Database backup is invalid')
            with zipfile.ZipFile(local_archive,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=3) as package:
                def add(path,name):
                    nonlocal checked
                    if path.is_symlink() or path.is_junction():raise RuntimeError('Snapshot contains an external file link')
                    content=path.read_bytes()
                    checks[name]=hashlib.sha256(content).hexdigest()
                    package.writestr(name,content)
                    checked+=1
                    if checked%10000==0:print('Archived files: '+str(checked),flush=True)
                add(database,'office.sqlite3')
                for name in ('documents','trash','backups'):
                    for path in (source_root/name).rglob('*'):
                        if path.is_file():add(path,path.relative_to(source_root).as_posix())
                operational={'CENMAudit':('BaoCao','progress','signing-journal','imports','DocTruoc'),'CENMScan-backup':('history','scan-progress','queue-state')}
                for tool,names in operational.items():
                    for name in names:
                        for path in (ROOT/tool/name).rglob('*'):
                            if path.is_file():add(path,'cenm/'+path.relative_to(ROOT).as_posix())
                package.writestr('snapshot-sha256.json',json.dumps(checks,indent=2))
    finally:lock.unlock()
    shutil.copy2(local_archive,snapshot)
    if hashlib.sha256(local_archive.read_bytes()).digest()!=hashlib.sha256(snapshot.read_bytes()).digest():raise RuntimeError('Shared snapshot hash differs')
    with zipfile.ZipFile(snapshot) as package:
        if package.testzip():raise RuntimeError('Shared snapshot ZIP verification failed')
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
