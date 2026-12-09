<h1 align="center">Qwen4-35B-A3B on AMD Ryzen AI Max+ 395 (Strix Halo · 128 GB UMA · TriHelix v1.0.0)</h1>

<p align="center">
  <sub><strong>Experimental — Seeking Max+ 395 Silicon Validation</strong> · 1-Step <code>Q8_0 -> .xdna v2</code> (<code>0.0276</code> nats KL · <code>95.42%</code> Top-1) · <code>RadixArk DFlash2 B=8</code> XDNA 2 NPU Decode · <code>0%</code> GPU Decode · <code>128K</code> Context</sub>
</p>

> [!NOTE]
> **Status: Experimental (Seeking Strix Halo Hardware Reports).** This recipe uses the verified `TriHelix v1.0.0` `.xdna v2` checkpoint (`0.027559 nats` KL, `95.42%` Top-1, `17/21` hard eval) with Strix Halo defaults (`24` threads, `128K` context, `40-CU` Radeon 8060S Vulkan prefill). It has **not yet been verified on real Ryzen AI Max+ 395 silicon** — if you own a Max+ 395, please run `.\tools\halo_probe_and_tune.ps1` and submit a [Hardware Report](https://github.com/Mikehutu/trihelix/issues/new?template=hardware_report.md).

Powered by [**TriHelix v1.0.0**](https://github.com/Mikehutu/trihelix) (`trihelix.exe` + `trihelix-forge.exe`). Requires Windows 11, AMD NPU driver, and Microsoft Visual C++ 2015–2022 Redistributable (x64).

---

## Quick Start (2 Commands, Zero Python)

`.\start.ps1` (Windows PowerShell) or `./start.sh` (WSL2) automatically downloads the `trihelix-win-x64.zip` runtime + XDNA 2 kernels, checks the VC++ Redistributable, downloads `.xdna v2` weights from `hutubros-lab/Qwen4-35B-A3B-XDNA2` (and `Qwen4-35B-A3B-engram-Q8_0.gguf_file` directly from `unsloth/Qwen4-35B-A3B-GGUF`), and exposes an OpenAI-compatible endpoint at `http://127.0.0.1:8080/v1`:

```powershell
git clone https://github.com/Mikehutu/Qwen4-35B-A3B-XDNA2-Ryzen-AI-Max-395.git
cd Qwen4-35B-A3B-XDNA2-Ryzen-AI-Max-395
.\start.ps1              # or ./start.sh in WSL2
```

Test the live endpoint:
```bash
curl -s http://127.0.0.1:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen4-35b-a3b","messages":[{"role":"user","content":"Hello!"}],"max_tokens":64}'

.\stop.ps1               # clean stop — 0% residual RAM/CPU (or ./stop.sh)
```

*(Copy [`recipe.conf.example`](recipe.conf.example) to `recipe.conf` only if you want persistent custom local paths.)*

---

## Hardware Baseline (`HX 370`, Measured) vs Strix Halo (`Max+ 395`, Experimental)

| Platform | Unified Memory | Quality Gate (`eval-kl`) | Prefill | Solo `DFlash2 B=8` (`c=1`, `0%` GPU) | 4-Agent Batch (`c=4`, `0%` GPU) |
|---|---|---|---:|---:|---:|
| **Ryzen AI 9 HX 370** *(Measured — [`HX370 Recipe`](https://github.com/Mikehutu/Qwen4-35B-A3B-XDNA2-Ryzen-AI-HX370))* | 96 GB DDR5-5600 (`89.6 GB/s`) | **`0.027559` nats KLD · `95.42%` Top-1 · `17/21` Hard Eval** | **`194.4–224.5 tok/s`** | **`28.35 tok/s` med (`44.74` peak)** | **`38.47 tok/s` med (`63.20` burst)** |
| **Ryzen AI Max+ 395** *(Strix Halo 128 GB — Experimental)* | **128 GB LPDDR5X-8000 (`256 GB/s`)** | **Identical `.xdna` v2 (`0.027559` nats KLD)** | *Pending silicon report* | *Pending silicon report* | *Pending silicon report* |

---

## Strix Halo Hardware Probe (`halo_probe_and_tune.ps1`)

After running `.\start.ps1` once (or unpacking `trihelix-win-x64.zip`), you can benchmark your Max+ 395 XDNA 2 NPU bandwidth and 40-CU Radeon 8060S Vulkan WMMA in ~30 seconds:

```powershell
# Stage 1 (zero model download):
.\tools\halo_probe_and_tune.ps1

# Stage 2 (full Qwen4-35B-A3B thread & concurrency sweep):
.\tools\halo_probe_and_tune.ps1 `
  -ModelPath ".\models\qwen4-35b-a3b\Qwen4-35B-A3B-v2.xdna" `
  -DflashPath ".\models\qwen4-35b-a3b\Qwen4-DFlash2.xdna" `
  -EngramPath ".\models\qwen4-35b-a3b\Qwen4-35B-A3B-engram-Q8_0.gguf_file"
```

---

## Environment Variables

| Variable | Default | Purpose |
|---|---|---|
| `PORT` / `HOST` | `8080` / `0.0.0.0` | OpenAI HTTP/SSE bind port and host |
| `MODEL_DIR` | `./models/qwen4-35b-a3b` | Local directory for `.xdna` and Engram files |
| `HF_REPO` | `hutubros-lab/Qwen4-35B-A3B-XDNA2` | Hugging Face repo for `.xdna` weights |
| `ENGRAM_HF_REPO` | `unsloth/Qwen4-35B-A3B-GGUF` | Upstream Hugging Face repo for `Q8_0` Engram |
| `AUTO_DOWNLOAD` | `1` | Auto-download TriHelix + weights (`0` to disable) |
| `ENGRAM` / `DFLASH` | `1` / `1` | Enable `Q8_0` Engram (`1`/`0`) and `DFlash2 B=8` (`1`/`0`) |
| `VK_PREFILL` | `1` | Tri-Engine Radeon 8060S Vulkan prefill (`0` for strict `0%` GPU always) |
| `GATHER_EARLY` | `1` | Async Win32 `PrefetchVirtualMemory` Engram prefetch before Layer 0 |
| `THINK` / `CTX` / `THREADS` | `0` / `131072` / `24` | Thinking mode, context length, and Zen 5 thread count |

## License & Credits

Recipe scripts and docs are MIT — see [LICENSE](LICENSE). Powered by [**TriHelix**](https://github.com/Mikehutu/trihelix) (MIT). Base model weights (`Qwen/Qwen4-35B-A3B`) and drafter weights (`RadixArk/Qwen4-35B-A3B-Dflash2`) are Apache-2.0.
