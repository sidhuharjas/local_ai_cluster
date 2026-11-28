# Local MoE across two Windows PCs over USB-C

Status: **the AI stack is installed and verified on this PC. The USB-C link between the two PCs is NOT up yet** — see "Blocker" below.

## What is actually installed here (there is no project code; this is a runtime setup)

| Thing | Value |
|---|---|
| Folder | `D:\local_ai` |
| llama.cpp | build **b12835** (win CUDA 12.4) in `main/` |
| Worker build | same **b12835** (win CPU) in `worker/` — must match exactly |
| Model | `models\Qwen3-30B-A3B-Instruct-2507-Q4_K_M.gguf` (17.28 GiB, MoE 30.5B total / 3B active) |
| GPU | RTX 3000 Ada **Laptop, 8 GB** (8187 MiB, ~7 GB free) — not 12 GB |
| RPC server | `ggml-rpc-server.exe`, protocol v10.0.2, port 50052 |

Measured on this PC (self-test, worker = localhost):

- model load ~14 s (cold), ~38 s through the full script path
- generation **~27-29 tok/s**, prompt **~22-29 tok/s**
- `llama-bench` with all layers on the RPC device: **23.9 tok/s**, proving cross-machine tensor offload works
- backend line confirms `CUDA,RPC` together

## Blocker: the two PCs are not linked

`scripts\check-link.ps1` shows only the **USB4 Host Router** — no USB4 *Device Router* / peer. So Windows sees a USB4-capable port with nothing negotiated on it. There is no "Thunderbolt Networking" / USB4 adapter and no 169.254.x.x link-local IP for it.

Fix in this order:

1. **Cable.** Needs a USB4 / Thunderbolt 3/4 **40 Gbps data** cable. Most USB-C cables sold for charging are USB 2.0 (480 Mbps) and cannot carry the link.
2. **Both ports must be USB4/TB.** Plug the cable in, then check `Thunderbolt Control Center` (Microsoft Store) — approve the connected device, set to "Always connect".
3. Install/repair **Intel Thunderbolt / USB4 drivers** on both PCs, reboot.
4. Re-run `scripts\check-link.ps1`. You want a new adapter at 10–40 Gbps, then static IPs:
   - Main: `169.254.10.1 / 255.255.255.0`
   - Worker: `169.254.10.2 / 255.255.255.0`
   - no gateway

**Fallback while the cable is sorted:** both PCs on the same Wi-Fi/LAN works with the exact same commands — just use that IP instead. Wi-Fi 6E at 2.4 Gbps is slower than USB4 but usable; prompt processing suffers most.

## Run it

1. Copy `worker-bundle.zip` to the other PC (32 GB, no GPU), extract it there so `worker\` and `scripts\` sit together. Start `scripts\start-worker.cmd`, leave the window open.
2. On the worker PC, allow the port once (Admin PowerShell):
   `New-NetFirewallRule -DisplayName "llama RPC" -Direction Inbound -Protocol TCP -LocalPort 50052 -Action Allow`
3. On this PC:
   - `powershell -File scripts\find-worker.ps1` (scan the link subnet), or `scripts\check-link.ps1 -Target <ip>`
   - `scripts\start-main.cmd <worker-ip>`
4. Open `http://127.0.0.1:8080` — chat UI. OpenAI-compatible API at `http://127.0.0.1:8080/v1`.

Self-test with no second PC: `scripts\start-worker.cmd` then `scripts\start-main.cmd 127.0.0.1`.

## Tuning knobs in `scripts\start-main.cmd`

- `-ts 3,1` — 75% of layers local GPU / 25% worker. `2,1` moves more to the worker (slower, more VRAM headroom); `5,1` keeps more on the GPU.
- `-c 16384` — context. Drop to `8192` if you run out of memory.
- `-fa on` — flash attention, already enabled.
- Worker `-t 12` in `scripts\start-worker.cmd` — raise to physical core count of that CPU.

## Expected performance reality

Only ~8 GB of the 17.3 GiB model fits in VRAM, so the rest streams from system RAM every token. That is why generation sits around 27–29 tok/s rather than GPU speed, and prompt processing is the weak spot. The second PC adds **capacity** (bigger model, longer context), not speed — its CPU layers are the slowest link, so keep `-ts` biased toward the local GPU.

If you want more speed rather than more capacity: `gpt-oss-20b` (MXFP4, ~12 GB) runs mostly on the 8 GB card and is noticeably faster than a 30B split across two CPUs.
