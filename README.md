<h1 align="center">Qwen4-35B-A3B on AMD Ryzen AI Max+ 395 (Strix Halo · 128 GB UMA · TriHelix v1.0.0)</h1>

<p align="center">
  <sub><strong>Experimental — Seeking Max+ 395 Silicon Validation</strong> · 1-Step <code>Q8_0 -> .xdna v2</code> (<code>0.0276</code> nats KL · <code>95.42%</code> Top-1) · <code>RadixArk DFlash2 B=8</code> XDNA 2 NPU Decode · <code>0%</code> GPU Decode · <code>128K</code> Context</sub>
</p>

> [!NOTE]
> **Status: Experimental (Seeking Strix Halo Hardware Reports).** This recipe uses the verified `TriHelix v1.0.0` `.xdna v2` checkpoint (`0.027559 nats` KL, `95.42%` Top-1, `17/21` hard eval) with Strix Halo defaults (`24` threads, `128K` context, `40-CU` Radeon 8060S Vulkan prefill). It has **not yet been verified on real Ryzen AI Max+ 395 silicon** — if you own a Max+ 395, please run `.\tools\halo_probe_and_tune.ps1` and submit a [Hardware Report](https://github.com/Mikehutu/trihelix/issues/new?template=hardware_report.md).

Powered by [**TriHelix v1.0.0**](https://github.com/Mikehutu/trihelix) (`trihelix.exe` + `trihelix-forge.exe`).

---

## Quick Start (2 Commands, Zero Python)

1. Clone this recipe and start the server:
   ```powershell
   git clone https://github.com/Mikehutu/Qwen4-35B-A3B-XDNA2-Ryzen-AI-Max-395.git
   cd Qwen4-35B-A3B-XDNA2-Ryzen-AI-Max-395
   .\start.ps1              # or ./start.sh in WSL2
   ```
   The script checks the VC++ Redistributable, downloads `trihelix-win-x64.zip` + XDNA 2 kernels, pulls `.xdna v2` weights from `hutubros-lab/Qwen4-35B-A3B-XDNA2` and `Qwen4-35B-A3B-engram-Q8_0.gguf_file` from `unsloth/Qwen4-35B-A3B-GGUF`, and opens `http://127.0.0.1:8080/v1`.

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

**Who this recipe is for:** Developers and local-AI builders on **AMD Ryzen AI Max+ 395 (Strix Halo, `128 GB` LPDDR5X-8000, Windows 11)** who want `128K` context windows, `~85 GB` of free RAM, and `0%`-GPU decode so the 40-CU Radeon 8060S stays free for graphics, games, or parallel workloads.

Strix Halo (`128 GB` LPDDR5X-8000, `256 GB/s`) gives you both huge memory headroom and `2.86×` the memory bandwidth of HX 370. After loading the `21.07 GB` `.xdna v2` model, `411 MB` `DFlash2` drafter, and `20.27 GB` `Q8_0` Engram, you still have **~85 GB** free — enough for a `128K` context window while keeping the `40-CU` Radeon 8060S at **`0%` GPU** during token generation.

- **1-Step `Q8_0 -> .xdna v2` (Halves Size, Keeps Quality):** Shrinks `~37 GB` `Q8_0` to **`21.07 GB`** in one pass (`Mean KL = 0.027559 nats`, `95.42%` Top-1) using four precision tiers: exact `F32` MoE routers, 8-bit `Dual8` (`Hi4+Lo4`, `cos = 0.999984`) dense `QKV`/`Out`/MTP, `Planar Q8_BF16` shared experts & `248K` LM head, and `WHT-128` rotated Group-32 MSE `IRON INT4` routed experts.
- **Vulkan Flash-Attention + Hybrid Prefill (`8060S` + `Zen 5`):** Long prompts run packed `f16vec4` causal flash-attention on the iGPU (`ZIG_XDNA_VK_ATTN_PCT=80`) while Zen 5 AVX-512 computes the remaining 20% of tokens in parallel. On the 16-CU HX 370 sibling, this boosted 16K prefill from `116.3 tok/s` (CPU) to **`208.6 tok/s`** (`+79.4%`, `3.35×` faster `GDN+Attn`) and 24.5K prefill to **`120.2 tok/s`** — Strix Halo's 40-CU Radeon 8060S + `256 GB/s` bus is expected to scale much higher once verified on silicon.

| Platform | Unified Memory | Quality Gate (`eval-kl`) | Prefill (`pp1635` / `16K` / `24.5K`) | Solo `DFlash2 B=8` (`c=1`, `0%` GPU) | 4-Agent Batch (`c=4`, `0%` GPU) |
|---|---|---|---:|---:|---:|
| **Ryzen AI 9 HX 370** *(Measured — [`HX370 Recipe`](https://github.com/Mikehutu/Qwen4-35B-A3B-XDNA2-Ryzen-AI-HX370))* | 96 GB DDR5-5600 (`89.6 GB/s`) | **`0.027559` nats KLD · `95.42%` Top-1 · `17/21` Hard Eval** | **`224.5` / `208.6` / `120.2 tok/s`** | **`28.35 tok/s` med (`44.74` peak)** | **`38.47 tok/s` med (`63.20` burst)** |
| **Ryzen AI Max+ 395** *(Strix Halo 128 GB — Experimental)* | **128 GB LPDDR5X-8000 (`256 GB/s`)** | **Identical `.xdna` v2 (`0.027559` nats KLD)** | *Pending silicon report* | *Pending silicon report* | *Pending silicon report* |

---

## 30-Second Hardware Probe (`halo_probe_and_tune.ps1`)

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

Requires **Windows 11**, **AMD NPU (MCDM) driver**, and **Microsoft Visual C++ 2015–2022 Redistributable (x64)**.

| Variable | Default | Purpose |
|---|---|---|
| `PORT` / `HOST` | `8080` / `0.0.0.0` | OpenAI HTTP/SSE bind port and host |
| `MODEL_DIR` | `./models/qwen4-35b-a3b` | Local directory for `.xdna` and Engram files |
| `HF_REPO` | `hutubros-lab/Qwen4-35B-A3B-XDNA2` | Hugging Face repo for `.xdna` weights |
| `ENGRAM_HF_REPO` | `unsloth/Qwen4-35B-A3B-GGUF` | Upstream Hugging Face repo for `Q8_0` Engram |
| `AUTO_DOWNLOAD` | `1` | Auto-download TriHelix + weights (`0` to disable) |
| `ENGRAM` / `DFLASH` | `1` / `1` | Enable `Q8_0` Engram (`1`/`0`) and `DFlash2 B=8` (`1`/`0`) |
| `VK_PREFILL` | `1` | Radeon 8060S Vulkan prefill (`0` for strict `0%` GPU always) |
| `ZIG_XDNA_VK_ATTN` / `ZIG_XDNA_VK_ATTN_PCT` | `1` / `80` | Vulkan flash-attention mode (`0`=off, `1`=auto) and GPU token share (`%`, remainder overlaps on Zen 5) |
| `GATHER_EARLY` | `1` | Async Win32 `PrefetchVirtualMemory` Engram prefetch before Layer 0 |
| `THINK` / `CTX` / `THREADS` | `0` / `131072` / `24` | Thinking mode, context length, and Zen 5 thread count |

## License & Credits

Recipe scripts and docs are MIT — see [LICENSE](LICENSE). Powered by [**TriHelix v1.0.0**](https://github.com/Mikehutu/trihelix) (MIT). Base model weights (`Qwen/Qwen4-35B-A3B`) and drafter weights (`RadixArk/Qwen4-35B-A3B-Dflash2`) are Apache-2.0.
