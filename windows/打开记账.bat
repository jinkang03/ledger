@echo off
cd /d "%~dp0"
if exist "%~dp0记账.exe" (
  start "" "%~dp0记账.exe"
  exit /b 0
)
if exist "%LocalAppData%\Programs\Python\Python313\pythonw.exe" (
  start "" "%LocalAppData%\Programs\Python\Python313\pythonw.exe" "%~dp0launch.py"
) else (
  start "" pythonw "%~dp0launch.py"
)
