"""Build private-free internal Office CENM modules, never standalone launchers."""
from pathlib import Path
import os
import re
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def build_modules(destination, driver):
    destination = Path(destination)
    destination.mkdir(parents=True, exist_ok=True)
    audit_build = (ROOT / 'release/build-audit.ps1').read_text(encoding='utf-8-sig')
    scan_build = (ROOT / 'release/build.ps1').read_text(encoding='utf-8-sig')
    # Explicit source references only. In particular, do NOT copy audit-history/*.csv.
    resources = set(re.findall(r"'([A-Za-z_][A-Za-z_0-9]*\.(?:ps1|cs))'", audit_build + scan_build))
    resources = sorted(name for name in resources if (ROOT / 'legacy/cenm' / name).is_file())
    for name in resources:
        shutil.copy2(ROOT / 'legacy/cenm' / name, destination / name)
    shutil.copy2(ROOT / 'legacy/cenm/VERSION', destination / 'VERSION')
    host = ROOT / 'office/vpcc_office/integrations/CenmHost.ps1'
    (destination / 'CenmHost.ps1').write_text(host.read_text(encoding='utf-8-sig'), encoding='utf-8-sig')
    (destination / 'driver-build.txt').write_text(driver.parent.parent.name, encoding='ascii')
    driver_target = destination / '.cenm-driver' / driver.parent.parent.name / 'chromedriver-win64'
    driver_target.mkdir(parents=True, exist_ok=True)
    shutil.copy2(driver, driver_target / driver.name)
    for notice in driver.parent.glob('*.chromedriver'):
        shutil.copy2(notice, driver_target / notice.name)
    sources = re.findall(r"\$arguments \+= Join-Path \$PSScriptRoot '([^']+\.cs)'", audit_build)
    sources = [ROOT / 'release' / name for name in sources]
    sources += [ROOT / 'legacy/cenm/CenmChromeWindows.cs', ROOT / 'release/OfficeCenmBridge.cs']
    compiler = Path(os.environ.get('WINDIR', 'C:/Windows')) / 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
    args = [str(compiler), '/nologo', '/target:library', '/platform:x64', '/optimize+', '/codepage:65001',
            '/define:CENM_UNIFIED', '/out:' + str(destination / 'OfficeCenm.dll')]
    args += ['/reference:' + name + '.dll' for name in ('System.Windows.Forms', 'System.Drawing', 'System.Security', 'System.Web.Extensions', 'Microsoft.VisualBasic')]
    args += ['/resource:' + str(destination / name) + ',' + name for name in resources]
    args += ['/resource:' + str(driver) + ',chromedriver.exe', '/resource:' + str(destination / 'driver-build.txt') + ',driver-build.txt']
    subprocess.run(args + list(map(str, sources)), cwd=ROOT, check=True)
    return destination


if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', required=True)
    parser.add_argument('--driver', required=True)
    arguments = parser.parse_args()
    build_modules(arguments.output, Path(arguments.driver))
