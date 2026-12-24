@echo off
"%~dp0.venv\Scripts\python.exe" "%~dp0office\main.py"
if errorlevel 1 pause
