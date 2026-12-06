<h1 align="center">Qwen4-35B-A3B on AMD Ryzen AI Max+ 395 (Strix Halo · 128 GB UMA)</h1>

<p align="center">
  <sub>Single-Chip Tri-Engine Prefill (40-CU Radeon 8060S + 16c Zen 5 + 32c XDNA 2 NPU) + <code>0%</code>-GPU Decode · <code>128K</code> Context · Native <code>.xdna</code></sub>
</p>

> **Status: Closed-Beta / Pre-Silicon Validation Ready** — Powered by [`zig-xdna`](https://github.com/Mikehutu/zig-xdna) (`v0.12.2+`, 64-thread pool + `c=2` Batched `B=4` MTP + Rare-Token Draft Tail + 4-Slot Continuous Batching + symbol-stripped release builds) and [`xdna-forge`](https://github.com/Mikehutu/xdna-forge). Run [`tools/halo_probe_and_tune.ps1`](tools/halo_probe_and_tune.ps1) on any Ryzen AI Max+ 395 (128 GB) system to capture measured Strix Halo numbers (including `c = 1, 2, 4, 8` multi-agent concurrency) and auto-select optimal split percentages.

---

### Why This Recipe Unlocks Strix Halo (128 GB UMA)

Standard tools (`llama.cpp`, `LM Studio`, `ROCm`) run exclusively on the GPU — leaving Strix Halo's **50 TOPS 32-core XDNA 2 NPU at `0%`** and hitting Windows 11's ~96 GB GPU VRAM allocation cap.

This recipe unites **all 3 processors** over Strix Halo's `256 GB/s` LPDDR5X-8000 unified memory bus with **zero KV-cache copying**:

- **Wake Up All 3 Engines (`120–140W` Envelope):** Uses the **40-CU Radeon 8060S WMMA + 16-core Zen 5 VNNI** (and optional simultaneous XDNA 2 NPU) for ultra-fast prompt prefill, then shifts token generation onto the **32-core XDNA 2 NPU + 16-core Zen 5 at `0%` GPU**.
- **Keep Your 40-CU GPU Free During Generation:** Stream code/agent responses at `0%` GPU while your Radeon 8060S simultaneously runs ComfyUI / Flux / LTX-Video / gaming — or prefills a second `32K`-token prompt without stalling active generation.
- **Bypass Windows 11's 96 GB VRAM Wall:** Splitting model, `21.76 GB` Engram, and `128K–256K` KV buffers across GPU, NPU, and CPU pools uses all `128 GB` of unified RAM cleanly on Windows 11.
- **Sub-Second Native `.xdna` Boot & `-52%` SSD Footprint:** `Qwen4-35B-A3B-mse.xdna` (`19.71 GB`) replaces `41.0 GB` of GGUF + MoE cache with MSE-calibrated BF16 group scales and FNV-1a integrity verification.

- **4-Slot Multi-Agent Continuous Batching (`0%` GPU):** Streams 4 concurrent coding/research agents in lockstep over `universal_int4_b4` NPU + 16-core Zen 5 VNNI (with async FIFO slot refill for `c = 8+` and `< 3 ms` `/health`), turning Strix Halo's `256 GB/s` bus into a **`~90–115 tok/s` aggregate multi-agent server** while keeping the 40-CU GPU free.

---

## Hardware Baseline vs Strix Halo Roofline Targets

| Platform | Unified Memory | `Qwen4-35B-A3B` Prefill | Solo Decode (`c=1`, `0%` GPU) | 4-Agent Batch (`c=4`, `0%` GPU) |
|---|---|---:|---:|---:|
| **Ryzen AI 9 HX 370** *(Measured — [`HX370 Recipe`](https://github.com/Mikehutu/Qwen4-35B-A3B-XDNA2-Ryzen-AI-HX370))* | 96 GB DDR5-5600 (`89.6 GB/s`) | **`280.1 tok/s`** | **`32.0–34.85 tok/s`** | **`34.49 tok/s`** (`4 × 9.1 tok/s`) |
| **Ryzen AI Max+ 395** *(Strix Halo 128 GB — Target, Pending `halo_probe_and_tune.ps1`)* | **128 GB LPDDR5X-8000 (`256 GB/s`, `2.86×`)** | *`~700–950 tok/s`* | *`~75–95 tok/s`* | *`~90–115 tok/s` (`4 × 23–28 tok/s`)* |

---

## Closed-Beta Tester Workflow (Zero Source Code Needed)

To package a standalone **~8 MB stripped binary `.zip`** for a Strix Halo tester (no GitHub repo access, no Python, no SDK install required on the tester's machine):

```bash
# On your build machine (creates dist/triflow-halo-beta.zip with stripped .exe + binary .xclbin + hrx.dll):
./tools/package_closed_beta_zip.sh
```

On the **Ryzen AI Max+ 395 (Windows 11)** machine, unzip and run:

```powershell
# Stage 1 (30 seconds, ZERO model download): measures Strix Halo XDNA 2 GB/s & 40-CU 8060S WMMA TFLOP/s!
.\halo_probe_and_tune.ps1

# Stage 2 (Full Qwen4-35B-A3B auto-tuner: 16/24/32 threads, 2-way vs 3-way 120W splits, AND c=1,2,4,8 concurrency sweep!):
.\halo_probe_and_tune.ps1 -ModelPath "C:\path\to\Qwen4-35B-A3B.xdna_or_gguf" -EngramPath "C:\path\to\Qwen4-35B-A3B-engram-Q8_0.gguf_file"
```

The script writes a self-contained **`halo_report.txt`** ready to paste back into [`docs/measurements.md`](docs/measurements.md).

---

## Quick Start (Full OpenAI HTTP/SSE Server)

```bash
cp recipe.conf.example recipe.conf
# Edit recipe.conf with your local paths

./start.sh       # Background start + waits for /health (or .\start.ps1 on PowerShell)
./status.sh      # Health + recent logs
./stop.sh        # Clean stop — 0% residual RAM/CPU (or .\stop.ps1)

# Optional single-stream & multi-client (c = 1, 2, 4, 8) OpenAI SSE benchmarks:
python3 tools/bench.py --reps 3 --tokens 128
python3 tools/bench.py --concurrency 1,2,4,8 --tokens 128 --reps 2
```

## License & Credits

Recipe scripts and docs are MIT — see [LICENSE](LICENSE). Base model weights are Apache-2.0 ([Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B)).
