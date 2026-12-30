"""Build an MSI with a selectable install folder; user data is never MSI-owned."""
import hashlib
from pathlib import Path
import subprocess
import sys
from urllib.request import urlretrieve
import zipfile
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "office"))
from vpcc_office.version import VERSION


def main():
    work = ROOT / "release/.build-temp/msi"
    work.mkdir(parents=True, exist_ok=True)
    tools = work / "wix3141"
    if not (tools / "candle.exe").exists():
        archive = work / "wix314-binaries.zip"
        subprocess.run(["curl.exe", "-L", "--fail", "--retry", "3", "--output", str(archive), "https://github.com/wixtoolset/wix3/releases/download/wix3141rtm/wix314-binaries.zip"], check=True)
        if hashlib.sha256(archive.read_bytes()).hexdigest() != "6ac824e1642d6f7277d0ed7ea09411a508f6116ba6fae0aa5f2c7daa2ff43d31":
            raise RuntimeError("WiX checksum mismatch")
        with zipfile.ZipFile(archive) as package: package.extractall(tools)
    exe = ROOT / "dist" / f"VPCCOffice-v{VERSION}.exe"
    source = work / "Office.wxs"
    source.write_text(fr'''<?xml version="1.0" encoding="utf-8"?>
<Wix xmlns="http://schemas.microsoft.com/wix/2006/wi">
 <Product Id="*" Name="VPCC Office" Language="1033" Version="{VERSION}" Manufacturer="VPCC" UpgradeCode="57AD29F4-352B-444F-A21A-28A19BEE8BD8">
  <Package InstallerVersion="500" Compressed="yes" InstallScope="perUser" Platform="x64"/>
  <MajorUpgrade DowngradeErrorMessage="A newer VPCC Office version is already installed."/>
  <MediaTemplate EmbedCab="yes"/>
  <Property Id="WIXUI_INSTALLDIR" Value="INSTALLFOLDER"/>
  <Property Id="WIXUI_EXITDIALOGOPTIONALTEXT" Value="Open VPCC Office to choose where to store your data. Uninstall keeps your data."/>
  <Directory Id="TARGETDIR" Name="SourceDir">
   <Directory Id="LocalAppDataFolder"><Directory Id="Programs" Name="Programs"><Directory Id="INSTALLFOLDER" Name="VPCC Office">
    <Component Id="OfficeFiles" Guid="*" Win64="yes">
     <File Id="OfficeExe" Source="{escape(str(exe))}" Name="VPCCOffice.exe" KeyPath="yes"/>
     <File Id="UserGuide" Source="{escape(str(ROOT / 'office/USER-GUIDE.txt'))}" Name="HUONG-DAN.txt"/>
     <File Id="LanGuide" Source="{escape(str(ROOT / 'office/LAN-SETUP.md'))}" Name="LAN-SETUP.md"/>
    </Component>
   </Directory></Directory></Directory>
   <Directory Id="ProgramMenuFolder"><Directory Id="OfficeMenu" Name="VPCC Office">
    <Component Id="OfficeShortcut" Guid="*" Win64="yes">
     <Shortcut Id="StartMenu" Name="VPCC Office" Target="[INSTALLFOLDER]VPCCOffice.exe" WorkingDirectory="INSTALLFOLDER"/>
     <Shortcut Id="StorageSetup" Name="VPCC Office - Data location" Target="[INSTALLFOLDER]VPCCOffice.exe" Arguments="--storage-setup" WorkingDirectory="INSTALLFOLDER"/>
     <RemoveFolder Id="RemoveOfficeMenu" On="uninstall"/>
     <RegistryValue Root="HKCU" Key="Software\VPCC\Office" Name="Installed" Type="integer" Value="1" KeyPath="yes"/>
    </Component>
   </Directory></Directory>
  </Directory>
  <Feature Id="MainFeature" Title="VPCC Office" Level="1"><ComponentRef Id="OfficeFiles"/><ComponentRef Id="OfficeShortcut"/></Feature>
  <UIRef Id="WixUI_InstallDir"/>
  <WixVariable Id="WixUILicenseRtf" Value="{escape(str(work / 'notice.rtf'))}"/>
 </Product>
</Wix>''', encoding="utf-8")
    (work / "notice.rtf").write_text(r"{\rtf1\ansi VPCC Office\par Install the application in the folder you choose.\par Choose the data location when first opening Office.\par Existing accounts, PDFs and history are not included in this installer.\par Uninstall does not delete your database or documents.}", encoding="ascii")
    obj = work / "Office.wixobj"
    subprocess.run([str(tools / "candle.exe"), "-nologo", "-arch", "x64", "-out", str(obj), str(source)], check=True)
    output = ROOT / "dist" / f"VPCCOffice-{VERSION}-win64.msi"
    subprocess.run([str(tools / "light.exe"), "-nologo", "-sval", "-ext", str(tools / "WixUIExtension.dll"), "-out", str(output), str(obj)], check=True)
    checksum = hashlib.sha256(output.read_bytes()).hexdigest().upper()
    output.with_suffix(".msi.SHA256.txt").write_text(checksum + "  " + output.name + "\n", encoding="ascii")
    print(str(output))


if __name__ == "__main__": main()
