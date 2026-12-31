@echo off
setlocal
cd /d "%~dp0"
if not exist "%~dp0OathOfIron.exe" (
  echo Place this launcher beside OathOfIron.exe.
  pause
  exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Windows-Performance-Compare.ps1" %*
set "RESULT=%ERRORLEVEL%"
if not "%RESULT%"=="0" echo Comparison failed. See the diagnostic output above.
pause
exit /b %RESULT%
