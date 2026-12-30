@echo off
if exist "%~dp0dist\VPCCOffice-v1.3.0.exe" (
  start "" "%~dp0dist\VPCCOffice-v1.3.0.exe"
  exit /b
)
"%~dp0.venv\Scripts\python.exe" "%~dp0office\main.py"
if errorlevel 1 pause
