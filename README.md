# Local MoE across two Windows PCs

Status: **working.** Qwen3-30B-A3B runs across both machines, and the fastest way to run it
(vs. the cluster way) is measured and wired into the launcher. The USB-C link between the two
PCs is still not negotiating — see "Blocker" — so the cluster runs over Wi-Fi today.

| Machine | Hardware | Role |
|---|---|---|
| A (main) | 64 GB RAM, RTX 3000 Ada Laptop 8 GB (`192.168.5.9`) | server, GPU attention, most experts |
| B (worker) | 32 GB RAM, no GPU (`192.168.5.27`) | extra RAM over RPC, port 50052 |

## What is actually installed (there is no project code; this is a runtime setup)

| Thing | Value |
|---|---|
| Folder | `D:\local_ai` |
| llama.cpp | build **b12835** (win CUDA 12.4) in `main/` |
| Worker build | same **b12835** (win CPU) in `worker/` — RPC breaks across builds, keep them identical |
| Model | `models\Qwen3-30B-A3B-Instruct-2507-Q4_K_M.gguf` (17.28 GiB, MoE 30.5B total / 3B active, 48 layers) |
| GPU | RTX 3000 Ada **Laptop, 8 GB** (8187 MiB) |
| RPC server | `ggml-rpc-server.exe`, protocol v10.0.2, port 50052 |

## The split, and why the naive split is slow

The model is 17.28 GiB, so it cannot be one blob in 8 GB of VRAM. Two different things can be
placed separately:

- **attention / dense weights** — small, hit by *every* token. Belongs in VRAM.
- **MoE expert weights** — ~90% of the model, but only ~3B params activate per token. Works fine
  from system RAM, and only the 8 routed experts of each layer get read.

Measured, same model, same machine, 128-token prompt / 32-token generation (`llama-bench`):

| Config | Prompt tok/s | Gen tok/s |
|---|---|---|
| GPU offload only, no MoE split (`-ngl 99`) — overflows VRAM, thrashes | 32.97 | **8.52** |
| CPU only (`-ngl 0`) | 27.92 | 15.33 |
| All experts in RAM, attention on GPU (`-ngl 99 -ncmoe 48`) | 68.75 | 24.51 |
| **16 layers of experts in VRAM (`-ngl 99 -ncmoe 32`)** | **94.55** | **35.73** |
| `-ncmoe 30` | 99.52 | 34.24 |
| `-ncmoe 28` / `26` — past the VRAM edge, falls off a cliff | 33.52 / 34.78 | 35.81 / 30.68 |
| Cluster, 12 whole layers on the worker (`--rpc … -ngl 99 -ts 3,1`) | 64.29 | **12.10** |
| Cluster, only 8 whole layers on the worker (`--rpc … -ngl 99 -ts 5,1`) | 64.96 | **12.21** |
| Cluster, 8 layers' expert tensors on the worker (`-ncmoe 48 -ot …=RPC0`) | 27.82 | **2.24** |

(The `-ncmoe 32` row reads 35.7–36.5 tok/s while other work is running on the machine and
**40.1 tok/s with it idle**; re-measured on a quiet box, `-ncmoe 34` gives 38.8 and `-ncmoe 36`
gives 37.2, so 32 is still the right setting.)

Two hard lessons from that table:

1. **`-ngl 99` alone is the worst option** — llama.cpp crams what it can into 8 GB and streams the
   rest over PCIe every token. Always pair it with `-ncmoe`.
2. **Never put MoE expert tensors on the RPC worker.** Expert routing sends many small slices per
   token, so a Wi-Fi round trip per slice collapses to 2.2 tok/s. Only whole layers survive the
   network, and even those are 3x slower than just using this PC.

So the second PC adds **capacity** (it can hold a model bigger than 64 GB), not speed.

### Why the pool cannot be faster, in numbers

Three measurements pin this down:

| Measurement | Result | What it rules out |
|---|---|---|
| 12 layers on the worker vs 8 layers (`-ts 3,1` → `-ts 5,1`) | 12.10 → 12.21 tok/s | **B's CPU is not the limit** — cutting its work by a third changed nothing |
| Round trip to the router vs to the worker | 1 ms vs 5 ms | it is ~4 ms per exchange on the worker's hop, not bandwidth (link is 6 GHz, RSSI −31, 2402 Mbps) |
| Prompt vs generation on the cluster | 64 tok/s vs 12 tok/s | one round trip serves a whole 128-token batch, but every single *token* pays the round trips again |

Generation costs ~83 ms/token on the cluster against ~25 ms/token locally, and the worker's own
compute accounts for almost none of that gap — it is round-trip overhead. Even on a zero-latency
link the cluster would run A's 36 layers (~19 ms) plus B's 8–12 layers (~10–20 ms) *serially*, which
at best ties doing all 48 layers here in 25 ms. **A serial pipeline cannot beat its fastest member**,
so pooling pays only when the model does not fit in one machine.

To shrink the loss anyway, run `scripts\tune-wifi-latency.cmd` on **both** PCs. It turns off Wi-Fi
power saving (the worker's hop costs 4 ms more than the router's) and prints the round trip before
and after. Every 1 ms removed is worth roughly 10 ms per token; `-Restore` puts the defaults back.

## Run it

Fastest (one PC, no worker): `scripts\start-main.cmd`
→ GPU attention + 64 GB RAM experts. Real server, 16k context: **~36 tok/s generation**,
~95 tok/s prompt, ~6 s load, 7.8 GB VRAM used.

Cluster (both PCs):

1. Copy `worker-bundle.zip` to the other PC (32 GB, no GPU), extract so `worker\` and `scripts\`
   sit together. Start `scripts\start-worker.cmd`, leave the window open.
2. On the worker, allow the port once (Admin PowerShell):
   `New-NetFirewallRule -DisplayName "llama RPC" -Direction Inbound -Protocol TCP -LocalPort 50052 -Action Allow`
3. On this PC: `scripts\start-main.cmd 192.168.5.27`
   (adds `--rpc` and waits ~3 min while ~4 GB of layers cross the network)

Before benchmarking the cluster, run `scripts\tune-wifi-latency.cmd` on both PCs — see
"Why the pool cannot be faster" for why latency, not CPU, is what you are fighting.

Either way, open `http://127.0.0.1:8080` — chat UI, OpenAI-compatible API at `/v1`.

Self-test with no second PC: `scripts\start-worker.cmd` then `scripts\start-main.cmd 127.0.0.1`.

## Blocker: the two PCs are not linked by USB-C

`scripts\check-link.ps1` shows only the **USB4 Host Router** — no USB4 *Device Router* / peer, and
no Thunderbolt Networking adapter. Windows sees a USB4-capable port with nothing negotiated on it.

Fix in this order:

1. **Cable.** Needs a USB4 / Thunderbolt 3/4 **40 Gbps data** cable. Most USB-C cables are USB 2.0
   (480 Mbps) and cannot carry the link.
2. **Both ports must be USB4/TB.** Plug in, then check `Thunderbolt Control Center` — approve the
   device, set "Always connect".
3. Install/repair **Intel Thunderbolt / USB4 drivers** on both PCs, reboot.
4. Re-run `scripts\check-link.ps1`. You want a new adapter at 10–40 Gbps, then static IPs:
   - Main: `169.254.10.1 / 255.255.255.0`
   - Worker: `169.254.10.2 / 255.255.255.0`
   - no gateway

## Tuning knobs

- `-ncmoe 32` — how many of the 48 layers keep their experts in system RAM. **Lower = more experts
  in VRAM = faster, until VRAM overflows** (28 was already past the edge). Raise it if you get
  out-of-memory; lower it only after confirming VRAM headroom with `nvidia-smi`.
- `-c 16384` — context. At 16k the KV cache is ~1.6 GB; drop to `8192` to free ~0.8 GB for experts.
- `--load-mode none` — loads weights into RAM instead of mmap. Worth it here: faster generation
  (~27.7 vs ~17.1 tok/s at 1700-token depth), slightly slower prompt (~83 vs ~95 tok/s).
- `-fa on` — flash attention, on.
- Worker `-t 12` in `scripts\start-worker.cmd` — raise to that CPU's physical core count.

## Reality check

~8 GB of VRAM caps how much expert traffic the GPU can take; the rest is read from 64 GB of RAM,
so ~36 tok/s is close to this machine's ceiling for a 30B-A3B Q4. For more speed rather than more
capacity, `gpt-oss-20b` (MXFP4, ~12 GB) fits mostly in VRAM and is noticeably faster.
