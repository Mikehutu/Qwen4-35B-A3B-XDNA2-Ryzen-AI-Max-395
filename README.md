<h1 align="center">Qwen4-35B-A3B on AMD Ryzen AI Max+ 395 (Strix Halo · 128 GB UMA · TriHelix v1.0.5)</h1>

<p align="center">
  <sub><strong>Experimental — Seeking Max+ 395 NPU Silicon Validation</strong> · Windows 11 &amp; Native Linux x64 · 1-Step <code>Q8_0 -> .xdna v2</code> (<code>0.0276</code> nats KL · <code>95.42%</code> Top-1) · <code>RadixArk DFlash2 B=8</code> XDNA 2 NPU Decode · <code>0%</code> GPU Decode · <code>128K</code> Context</sub>
</p>

> [!NOTE]
> **Status: Experimental (Seeking Strix Halo NPU Hardware Reports).** This recipe uses the verified `TriHelix v1.0.5` `.xdna v2` checkpoint (`0.027559 nats` KL, `95.42%` Top-1, `17/21` hard eval) with Strix Halo defaults (`24` threads, `128K` context, `40-CU` Radeon 8060S Vulkan prefill). XDNA 2 NPU decode has **not yet been verified on real Ryzen AI Max+ 395 silicon** — if you own a Max+ 395, run `.\tools\halo_probe_and_tune.ps1` (Windows) or `./tools/halo_probe_and_tune.sh` (native Linux) and share your report in [Issue #1](https://github.com/Mikehutu/trihelix/issues/1) or a new [Hardware Report](https://github.com/Mikehutu/trihelix/issues/new?template=hardware_report.md).

Powered by [**TriHelix v1.0.5**](https://github.com/Mikehutu/trihelix) (`trihelix` + `trihelix-forge`, Windows 11 & Linux x64).

---

## Quick Start (2 Commands, Zero Python)

1. Clone this recipe and start the server:
   ```bash
   git clone https://github.com/Mikehutu/Qwen4-35B-A3B-XDNA2-Ryzen-AI-Max-395.git
   cd Qwen4-35B-A3B-XDNA2-Ryzen-AI-Max-395
   ./start.sh               # native Linux x64 or WSL2 (use .\start.ps1 on Windows PowerShell)
   ```
   The script detects your OS, downloads the right `TriHelix v1.0.5` bundle (`trihelix-linux-x64.tar.gz` on native Linux or `trihelix-win-x64.zip` on Windows/WSL2) plus XDNA 2 kernels, pulls `.xdna v2` weights from `hutubros-lab/Qwen4-35B-A3B-XDNA2` and `Qwen4-35B-A3B-engram-Q8_0.gguf_file` from `unsloth/Qwen4-35B-A3B-GGUF`, and opens `http://127.0.0.1:8080/v1`.

2. Test the live endpoint:
   ```bash
   curl -s http://127.0.0.1:8080/v1/chat/completions \
     -H "Content-Type: application/json" \
     -d '{"model":"qwen4-35b-a3b","messages":[{"role":"user","content":"Hello!"}],"max_tokens":64}'
   ```

3. Stop the server cleanly anytime:
   ```powershell
   .\stop.ps1               # clean stop — 0% residual RAM/CPU (or ./stop.sh)
   ```

*(Copy [`recipe.conf.example`](recipe.conf.example) to `recipe.conf` only if you want persistent custom local paths.)*

---

## Why Strix Halo Matters (Plain English + Technicals)

**Who this recipe is for:** Developers and local-AI builders on **AMD Ryzen AI Max+ 395 (Strix Halo, `128 GB` LPDDR5X-8000, Windows 11 or Linux x64)** who want `128K` context windows, `~85 GB` of free RAM, and `0%`-GPU decode so the 40-CU Radeon 8060S stays free for graphics, displays, games, or parallel ROCm/Vulkan workloads.

> [!IMPORTANT]
> **GPU vs. NPU Trade-off on Strix Halo:** If you want **maximum raw tok/s** and do not mind dedicating the 40-CU Radeon 8060S GPU to inference, ROCm GPU serving is much faster than NPU decode (see the measured Linux ROCm 10.0 baseline below). TriHelix's value on Strix Halo is **`0%`-GPU decode** — keeping the 40-CU GPU completely free (and lowering power draw during long agent loops) while still serving 35B MoE at `128K` context.

Strix Halo (`128 GB` LPDDR5X-8000, `256 GB/s`) gives you both huge memory headroom and `2.86×` the memory bandwidth of HX 370. After loading the `21.07 GB` `.xdna v2` model, `411 MB` `DFlash2` drafter, and `20.27 GB` `Q8_0` Engram, you still have **~85 GB** free — enough for a `128K` context window while keeping the `40-CU` Radeon 8060S at **`0%` GPU** during token generation.

- **1-Step `Q8_0 -> .xdna v2` (Halves Size, Keeps Quality):** Shrinks `~37 GB` `Q8_0` to **`21.07 GB`** in one pass (`Mean KL = 0.027559 nats`, `95.42%` Top-1) using four precision tiers: exact `F32` MoE routers, 8-bit `Dual8` (`Hi4+Lo4`, `cos = 0.999984`) dense `QKV`/`Out`/MTP, `Planar Q8_BF16` shared experts & `248K` LM head, and `WHT-128` rotated Group-32 MSE `IRON INT4` routed experts.
- **Vulkan Flash-Attention + Hybrid Prefill (`8060S` + `Zen 5`):** Long prompts run packed `f16vec4` causal flash-attention on the iGPU (`TRIHELIX_VK_ATTN_PCT=80`) while Zen 5 AVX-512 computes the remaining 20% of tokens in parallel. On the 16-CU HX 370 sibling, this boosted 16K prefill from `116.3 tok/s` (CPU) to **`208.6 tok/s`** (`+79.4%`, `3.35×` faster `GDN+Attn`) and 24.5K prefill to **`120.2 tok/s`** — Strix Halo's 40-CU Radeon 8060S + `256 GB/s` bus is expected to scale much higher once verified on silicon.

| Platform / Runtime | Hardware & Backend | Quality / Quant | Prefill | Solo Decode (`c=1`) | Multi-Client (`c=2..4`) | GPU During Decode |
|---|---|---|---:|---:|---:|---:|
| **Ryzen AI 9 HX 370** *(Measured — [`HX370 Recipe`](https://github.com/Mikehutu/Qwen4-35B-A3B-XDNA2-Ryzen-AI-HX370))* | 96 GB DDR5-5600 · TriHelix NPU+CPU | `.xdna v2` (`0.0276` KL · `95.42%` Top-1) | `224.5` / `208.6` / `120.2` (`1.6K`/`16K`/`24.5K`) | **`28.35 tok/s`** (`44.74` peak) | **`38.47 tok/s`** (`c=4`) | **`0%`** |
| **Ryzen AI Max+ 395** *(Community ROCm GPU Baseline — [Issue #1](https://github.com/Mikehutu/trihelix/issues/1))* | 128 GB LPDDR5X · `strix-llama` ROCm 10.0 `gfx1151` | `Q4_K_M` + `Q8_0` KV + MTP (`n_max=2`, `256K` ctx) | **`1,804–1,966 tok/s`** (`2K–64K`) | **`80.1 tok/s`** | **`98.1 tok/s`** (`c=2` agg) | **100% GPU** |
| **Ryzen AI Max+ 395** *(TriHelix NPU — Experimental)* | 128 GB LPDDR5X · TriHelix NPU+CPU (`v1.0.5`) | `.xdna v2` (`0.0276` KL · `95.42%` Top-1) | *Pending silicon report* | *Pending silicon report* | *Pending silicon report* | **`0%`** |

---

## 30-Second Hardware Probe (`halo_probe_and_tune`)

### Linux x86_64 (Fedora 43 / Ubuntu 25.04+)
1. Run Stage 1 (zero model download — auto-downloads `trihelix-linux-x64.tar.gz`, checks `/dev/accel/accel0` and `amd_iommu`, benchmarks NPU if bound, and benchmarks 40-CU Radeon 8060S Vulkan WMMA + flash-attention):
   ```bash
   ./tools/halo_probe_and_tune.sh
   ```
2. Optional Stage 2 (full Qwen4-35B-A3B thread and split sweep, requires `/dev/accel/accel0`):
   ```bash
   ./tools/halo_probe_and_tune.sh \
     --model ./models/qwen4-35b-a3b/Qwen4-35B-A3B-v2.xdna \
     --dflash ./models/qwen4-35b-a3b/Qwen4-DFlash2.xdna \
     --engram ./models/qwen4-35b-a3b/Qwen4-35B-A3B-engram-Q8_0.gguf_file
   ```

### Windows 11 (PowerShell)
1. Run `.\start.ps1` once (or unpack `trihelix-win-x64.zip`).
2. Run Stage 1 (zero model download) to measure XDNA 2 NPU bandwidth and 40-CU Radeon 8060S Vulkan WMMA:
   ```powershell
   .\tools\halo_probe_and_tune.ps1
   ```
3. Optional Stage 2 (full Qwen4-35B-A3B thread & concurrency sweep):
   ```powershell
   .\tools\halo_probe_and_tune.ps1 `
     -ModelPath ".\models\qwen4-35b-a3b\Qwen4-35B-A3B-v2.xdna" `
     -DflashPath ".\models\qwen4-35b-a3b\Qwen4-DFlash2.xdna" `
     -EngramPath ".\models\qwen4-35b-a3b\Qwen4-35B-A3B-engram-Q8_0.gguf_file"
   ```

---

## Prerequisites & Environment Variables

- **Windows 11:** **AMD NPU (MCDM) driver** + **Microsoft Visual C++ 2015–2022 Redistributable (x64)**.
- **Linux x86_64:** Linux kernel `>= 6.14` with the `amdxdna` driver and current `linux-firmware`, **`amd_iommu=pt` or default IOMMU enabled** (do **not** set `amd_iommu=off` — `amdxdna` refuses to bind with `aie2_init: Running without IOMMU not supported`), and `ulimit -l unlimited`. Note: GPU-only ROCm servers often set `amd_iommu=off` for +5–12% GPU speed; switching to `amd_iommu=pt` is required for `/dev/accel/accel0` to appear.

| Variable | Default | Purpose |
|---|---|---|
| `PORT` / `HOST` | `8080` / `0.0.0.0` | OpenAI HTTP/SSE bind port and host |
| `MODEL_DIR` | `./models/qwen4-35b-a3b` | Local directory for `.xdna` and Engram files |
| `HF_REPO` | `hutubros-lab/Qwen4-35B-A3B-XDNA2` | Hugging Face repo for `.xdna` weights |
| `ENGRAM_HF_REPO` | `unsloth/Qwen4-35B-A3B-GGUF` | Upstream Hugging Face repo for `Q8_0` Engram |
| `AUTO_DOWNLOAD` | `1` | Auto-download TriHelix + weights (`0` to disable) |
| `ENGRAM` / `DFLASH` | `1` / `1` | Enable `Q8_0` Engram (`1`/`0`) and `DFlash2 B=8` (`1`/`0`) |
| `VK_PREFILL` | `1` | Radeon 8060S Vulkan prefill (`0` for strict `0%` GPU always) |
| `TRIHELIX_VK_ATTN` / `TRIHELIX_VK_ATTN_PCT` | `1` / `80` | Vulkan flash-attention mode (`0`=off, `1`=auto) and GPU token share (`%`, remainder overlaps on Zen 5) |
| `TRIHELIX_KV_QUANT` | `f16` | KV cache format: `f16` keeps exact baseline KL parity; `q8` enables block-32 `Q8_32` compression (~47% smaller KV cache) |
| `GATHER_EARLY` | `1` | Async `PrefetchVirtualMemory` (Windows) / `madvise` (Linux) Engram prefetch before Layer 0 |
| `THINK` / `CTX` / `THREADS` | `0` / `131072` / `24` | Thinking mode, context length, and Zen 5 thread count |

## License & Credits

Recipe scripts and docs are MIT — see [LICENSE](LICENSE). Powered by [**TriHelix v1.0.5**](https://github.com/Mikehutu/trihelix) (MIT). Base model weights (`Qwen/Qwen4-35B-A3B`) and drafter weights (`RadixArk/Qwen4-35B-A3B-Dflash2`) are Apache-2.0.
