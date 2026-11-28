@echo off
REM ============================================================
REM  Elevates and runs tune-wifi-latency.ps1. Accepts the same args:
REM    scripts\tune-wifi-latency.cmd                  apply
REM    scripts\tune-wifi-latency.cmd -Restore          undo
REM    scripts\tune-wifi-latency.cmd -PeerIp 192.168.5.27
REM ============================================================
setlocal
set HERE=%~dp0
net session >nul 2>&1
if errorlevel 1 (
  echo [tune] Asking for administrator rights...
  powershell -NoProfile -Command "Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','\"%HERE%tune-wifi-latency.ps1\"','%*' -Verb RunAs"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%HERE%tune-wifi-latency.ps1" %*
echo.
pause
endlocal
