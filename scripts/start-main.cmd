@echo off
REM ============================================================
REM  MAIN  --  run this on the 64GB + RTX 3000 Ada PC (Machine A)
REM
REM  Usage:
REM    scripts\start-main.cmd               fastest: local GPU + local RAM only
REM    scripts\start-main.cmd <WORKER_IP>   cluster: also use the other PC
REM    scripts\start-main.cmd 127.0.0.1     cluster path, worker on this PC
REM
REM  Example: scripts\start-main.cmd 192.168.5.27
REM ============================================================
setlocal
set HERE=%~dp0
set ROOT=%HERE%..
set RPC_PORT=50052
set MODEL=%ROOT%\models\Qwen3-30B-A3B-Instruct-2507-Q4_K_M.gguf

if not exist "%MODEL%" (
  echo [main] Missing model: %MODEL%
  exit /b 1
)

if "%~1"=="" goto local

REM ---------------- CLUSTER PATH: worker on the other PC ----------------
set WORKER_IP=%~1
if not "%WORKER_IP%"=="127.0.0.1" (
  powershell -NoProfile -Command "if (-not (Test-NetConnection -ComputerName %WORKER_IP% -Port %RPC_PORT% -InformationLevel Quiet -WarningAction SilentlyContinue)) { exit 1 }"
  if errorlevel 1 (
    echo [main] Cannot reach %WORKER_IP%:%RPC_PORT%
    echo [main] Start scripts\start-worker.cmd on the other PC first.
    exit /b 1
  )
)
echo [main] cluster mode: worker %WORKER_IP%:%RPC_PORT%
REM -ts 3,1 : ~75%% of layers on the local GPU, ~25%% on the worker's CPU.
REM Measured 12.1 tok/s (12.2 with -ts 5,1) against 40.1 for local mode. Giving the
REM worker LESS work does not speed it up, so the worker's CPU is not the limit --
REM the round trips are. Run scripts\tune-wifi-latency.cmd on both PCs to cut them.
REM This path exists so a model too big for 64 GB still loads, not to go faster.
"%ROOT%\main\llama-server.exe" -m "%MODEL%" --rpc %WORKER_IP%:%RPC_PORT% -ngl 99 -ts 3,1 -c 16384 -fa on --host 127.0.0.1 --port 8080 --cache-prompt
goto done

REM ---------------- FAST PATH: this PC only ----------------
:local
echo [main] local mode: GPU attention + 64 GB RAM experts, no worker
REM -ngl 99         : offload all 48 layers to the GPU...
REM -ncmoe 32       : ...but keep the MoE expert weights of 32 of those layers in
REM                   system RAM. Attention/dense stays on the GPU, the 16
REM                   remaining layers' experts fit in VRAM. This is what gets
REM                   ~33 tok/s instead of ~8 from a plain -ngl 99.
REM --load-mode none: read weights into RAM instead of mmap; faster for the
REM                   CPU-side experts (llama.cpp warns about this combination)
"%ROOT%\main\llama-server.exe" -m "%MODEL%" -ngl 99 -ncmoe 32 -c 16384 -fa on --load-mode none --host 127.0.0.1 --port 8080 --cache-prompt

:done
endlocal
