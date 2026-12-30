"""Resume deployment from the verified local snapshot after the share reconnects."""
import hashlib
import json
from pathlib import Path
import shutil
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'office'))
from vpcc_office.version import VERSION


def main():
    destination = Path(sys.argv[1] if len(sys.argv)>1 else 'Z:/VPCCOffice')
    if not destination.parent.is_dir(): raise RuntimeError('The shared drive is disconnected. Turn on PC-SCAN and reconnect the office network first.')
    archive = ROOT/'release/.build-temp'/f'share-source-{VERSION}.zip'
    with zipfile.ZipFile(archive) as package:
        manifest = json.loads(package.read('snapshot-sha256.json'))
        if package.testzip(): raise RuntimeError('Local snapshot verification failed')
    destination.mkdir(exist_ok=True)
    files = [(archive,'DU-LIEU-CHO-KICH-HOAT.zip'),
             (ROOT/'office/USER-GUIDE.txt','HUONG-DAN.txt'), (ROOT/'office/LAN-SETUP.md','LAN-SETUP.md'),
             (ROOT/'release/activate_share.ps1','KICH-HOAT-TREN-PC-SCAN.ps1')]
    for name in (f'VPCCOffice-v{VERSION}.exe', f'VPCCOffice-v{VERSION}.exe.SHA256.txt',
                 f'VPCCOffice-{VERSION}-win64.msi', f'VPCCOffice-{VERSION}-win64.msi.SHA256.txt'):
        files.append((ROOT/'dist'/name,name))
    for source,name in files:
        target=destination/name; expected=hashlib.sha256(source.read_bytes()).digest()
        if target.exists():
            if hashlib.sha256(target.read_bytes()).digest()!=expected:
                raise RuntimeError('Existing deployment differs: '+name+'; inspect it before replacing')
        else:
            temporary=destination/(name+'.copying')
            shutil.copy2(source,temporary)
            if hashlib.sha256(temporary.read_bytes()).digest()!=expected: raise RuntimeError('Copy checksum mismatch: '+name)
            temporary.rename(target)
        print('Verified: '+name,flush=True)
    (destination/'KICH-HOAT-TREN-PC-SCAN.cmd').write_text('@echo off\r\npowershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0KICH-HOAT-TREN-PC-SCAN.ps1"\r\npause\r\n',encoding='ascii',newline='')
    (destination/'MO-VPCC-OFFICE.cmd').write_text('@echo off\r\nstart "" "%~dp0VPCCOffice-v'+VERSION+'.exe"\r\n',encoding='ascii',newline='')
    result={'version':VERSION,'snapshot_files_verified':len(manifest),'destination':str(destination),'activated':False,'source_preserved':True}
    (destination/'TRANG-THAI-TRIEN-KHAI.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
    print(json.dumps(result))


if __name__=='__main__':main()
