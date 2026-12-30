@echo off
"%~dp0.venv\Scripts\python.exe" "%~dp0release\resume_shared.py" "Z:\VPCCOffice"
if errorlevel 1 pause
