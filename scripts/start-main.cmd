@echo off
REM ============================================================
REM  MAIN  --  run this on the 64GB + RTX 3000 Ada PC (Machine A)
REM  Usage:  start-main.cmd <WORKER_IP>
REM  Example: start-main.cmd 169.254.10.2
REM  Use 127.0.0.1 to self-test the whole split on this PC only.
REM ============================================================
setlocal
set HERE=%~dp0
set ROOT=%HERE%..

if "%~1"=="" (
  echo Usage: %~nx0 ^<WORKER_IP^>
  echo   find it with:  scripts\find-worker.ps1
  echo   self-test with: %~nx0 127.0.0.1
  exit /b 1
)
set WORKER_IP=%~1
set RPC_PORT=50052
set MODEL=%ROOT%\models\Qwen3-30B-A3B-Instruct-2507-Q4_K_M.gguf

if not exist "%MODEL%" (
  echo [main] Missing model: %MODEL%
  exit /b 1
)

REM Reachability check first - fails fast instead of hanging in model load
powershell -NoProfile -Command "if (-not (Test-NetConnection -ComputerName %WORKER_IP% -Port %RPC_PORT% -InformationLevel Quiet -WarningAction SilentlyContinue)) { exit 1 }"
if errorlevel 1 (
  echo [main] Cannot reach %WORKER_IP%:%RPC_PORT%
  echo [main] Start scripts\start-worker.cmd on the other PC first.
  exit /b 1
)

REM -ngl 99 : offload every layer that fits (8GB VRAM + worker RAM)
REM -ts 3,1 : ~75%% local GPU / 25%% remote worker. Try 2,1 (more worker) if VRAM is tight.
REM -c 16384 : 16k context
"%ROOT%\main\llama-server.exe" -m "%MODEL%" --rpc %WORKER_IP%:%RPC_PORT% -ngl 99 -ts 3,1 -c 16384 --host 127.0.0.1 --port 8080 --cache-prompt -fa on
endlocal
