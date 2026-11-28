@echo off
REM ============================================================
REM  WORKER  --  run this on the 32GB / no-GPU PC (Machine B)
REM  Exposes that PC's CPU + RAM to the main machine over the link.
REM  Copy the whole "worker" folder next to this script first.
REM ============================================================
setlocal
set HERE=%~dp0
set PORT=50052
set THREADS=12

REM No -c on purpose: -c writes an ~18GB copy of the model to this PC's disk.
REM Add -c only if you are on Wi-Fi fallback and reloads are slow.
"%HERE%..\worker\ggml-rpc-server.exe" -H 0.0.0.0 -p %PORT% -t %THREADS%
echo.
echo Worker stopped. Exit code %ERRORLEVEL%
pause
