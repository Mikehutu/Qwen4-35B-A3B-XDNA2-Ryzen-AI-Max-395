<h1 align="center">Qwen4-35B-A3B on AMD Ryzen AI Max+ 395 (Strix Halo · 128 GB UMA · TriHelix v2)</h1>

<p align="center">
  <sub>Full 8-Bit / FP8+ Dense & LM Head (<code>2.61×</code> Lower KLD) · <code>RadixArk DFlash2 B=8</code> XDNA 2 NPU Decode · <code>0%</code> GPU Decode · <code>128K</code> Context</sub>
</p>

> **Status: Closed-Beta / TriHelix v2 Validation Ready** — Powered by [`zig-xdna`](https://github.com/Mikehutu/zig-xdna) (`v0.13.2+`, `.xdna` v2 FP8+ Grade `Hi4+Lo4` dense + exact `F32` router + `Planar Q8_BF16` shared/248K LM head + `WHT-128` Group-32 MSE routed experts + `RadixArk/Qwen4-35B-A3B-Dflash2` `B=8` NPU drafter + `4 × K=1` `B=8` multi-slot continuous batching) and [`xdna-forge`](https://github.com/Mikehutu/xdna-forge). Run [`tools/halo_probe_and_tune.ps1`](tools/halo_probe_and_tune.ps1) on any Ryzen AI Max+ 395 (128 GB) system to capture measured Strix Halo numbers.

---

### Why TriHelix v2 Unlocks Strix Halo (128 GB UMA) — Quality AND Speed

GPU-only Strix Halo stacks (`llama.cpp`, `ROCm`, `gufo` `I4R128`) leave the **50+ TOPS 32-core XDNA 2 NPU at `0%`**, monopolize the 40-CU Radeon 8060S during generation, and (in pure 4-bit `I4R128` setups) quantize dense attention/GDN projections, shared experts, and LM head down to 4 bits.

**TriHelix v2** unites **all 3 processors** over Strix Halo's `256 GB/s` LPDDR5X-8000 bus while preserving **full 8-bit / FP8+ quality**:

| Capability | GPU-Only `I4R128` (`gufo`) | **TriHelix v2 (`.xdna` v2 + `DFlash2 B=8`)** |
|---|---|---|
| **Dense `QKV` & `Out` (40L)** | 4-bit `I4R128` (per-128 scale) | **8-Bit Two-Term Residual IRON (`Hi4 + Lo4`, `cos = 0.999984` > FP8 E4M3)** |
| **MoE Routers (40L)** | Quantized | **Exact `F32` (zero expert-routing flips)** |
| **Shared Experts, `HC` & `248K` LM Head** | 4-bit / mixed | **Lossless `Planar Q8_BF16` (`Q8_BF16 × FP32` exact Top-64 rescoring)** |
| **256 Routed Experts / Layer** | 4-bit `I4R128` (1 scale / 128 weights) | **`WHT-128` + Rademacher `±1` + Group-32 MSE `IRON INT4` (`4×` finer scales)** |
| **Measured Logit KLD (`eval-kl`, 130M logits)** | ~4-bit baseline | **`0.0319` nats (`2.61×` lower KLD vs 4-bit, `-0.73%` better PPL than GGUF FP32)** |
| **`DFlash2 B=8` Speculative Drafter** | 40-CU Radeon 8060S (`100%` GPU) | **32-Core XDNA 2 NPU + 16c Zen 5 VNNI (`0%` GPU, `511/511` bit-exact lossless)** |
| **40-CU Radeon 8060S During Decode** | Busy (`100%` occupied) | **`100%` FREE** (run ComfyUI / Flux / LTX-Video / parallel prefill simultaneously) |
| **Multi-Agent Concurrency (`c = 4, 8`)** | Single-stream focus | **`4 × K=1` `B=8` Lockstep Continuous Batching (`0%` GPU, `< 3.5 ms` `/health`)** |

---

## Hardware Baseline (`HX 370`, Measured) vs Strix Halo (`Max+ 395`, Roofline Target)

| Platform | Unified Memory | Quality Gate (`eval-kl` / `eval_quality.py`) | Prefill (`2×` 8-bit Dense) | Solo `DFlash2 B=8` (`c=1`, `0%` GPU) | 4-Agent Batch (`c=4`, `0%` GPU) |
|---|---|---|---:|---:|---:|
| **Ryzen AI 9 HX 370** *(Measured — [`HX370 Recipe`](https://github.com/Mikehutu/Qwen4-35B-A3B-XDNA2-Ryzen-AI-HX370))* | 96 GB DDR5-5600 (`89.6 GB/s`) | **`0.0319` nats KLD · `6/6` Math · `2/2` Code · `511/511` AR Parity** | **`224.5 tok/s`** (`280.1` v1) | **`24.9–40.0 tok/s`** (`30.6` bench med) | **`36.58 tok/s`** (`4 × 9.88 tok/s`) |
| **Ryzen AI Max+ 395** *(Strix Halo 128 GB — Target, Pending `halo_probe_and_tune.ps1`)* | **128 GB LPDDR5X-8000 (`256 GB/s`, `2.86×`)** | **Identical `.xdna` v2 FP8+ Grade (`0.0319` nats KLD)** | *`~600–850 tok/s`* | *`~75–105 tok/s`* | *`~95–115 tok/s` (`4 × 24–29 tok/s`)* |

---

## Closed-Beta Tester Workflow (Zero Source Code Needed)

To package a standalone **~5 MB stripped binary `.zip`** for a Strix Halo tester (no GitHub repo access, no compiler/SDK install required on the tester's machine):

```bash
# On your build machine (creates dist/trihelix-halo-beta.zip with stripped .exe + binary .xclbin + hrx.dll):
./tools/package_closed_beta_zip.sh
```

On the **Ryzen AI Max+ 395 (Windows 11)** machine, unzip and run:

```powershell
# Stage 1 (30 seconds, ZERO model download): measures Strix Halo XDNA 2 GB/s & 40-CU 8060S WMMA TFLOP/s!
.\halo_probe_and_tune.ps1

# Stage 2 (Full TriHelix v2.2 auto-conversion from Q8_0 + DFlash2 B=8 + 16/24/32 threads + 2-way/3-way splits + c=1,2,4,8 sweep!):
.\halo_probe_and_tune.ps1 `
  -ModelPath "C:\path\to\Qwen4-35B-A3B-Q8_0-00001-of-00002.gguf" `
  -DflashPath "C:\path\to\Qwen4-35B-A3B-Dflash2" `
  -EngramPath "C:\path\to\Qwen4-35B-A3B-engram-Q8_0.gguf_file"
```

The script writes a self-contained **`halo_report_*.txt`** ready to paste into [`docs/measurements.md`](docs/measurements.md). Optional objective quality check: `python eval_quality.py --url http://127.0.0.1:8080`.

---

## Quick Start (Full OpenAI HTTP/SSE Server)

**Option A (Pre-built `.xdna v2`, private beta):**
```bash
hf download hutubros-lab/Qwen4-35B-A3B-XDNA2 --local-dir ./models/qwen4-35b-a3b
```

**Option B (1-step local forge from `Q8_0` GGUF — zero `Q4_K_M` double-quantization):**
```powershell
# Produces 21.07 GB Qwen4-35B-A3B-v2.xdna (with built-in 8-bit blk.40 MTP) + 742 MB Qwen4-DFlash2.xdna:
xdna-forge.exe quantize Qwen4-35B-A3B-Q8_0-00001-of-00002.gguf Qwen4-35B-A3B-v2.xdna
xdna-forge.exe quantize-dflash C:\path\to\Qwen4-35B-A3B-Dflash2 Qwen4-DFlash2.xdna
```

```bash
cp recipe.conf.example recipe.conf
# Edit recipe.conf with your local paths

./start.sh       # Background start + waits for /health (or .\start.ps1 on PowerShell)
./status.sh      # Health + recent logs
./stop.sh        # Clean stop — 0% residual RAM/CPU (or .\stop.ps1)

# Objective quality + live Python + 4K needle + C4 parity gate:
python3 tools/eval_quality.py --url http://127.0.0.1:8080

# Single-stream & multi-client (c = 1, 2, 4, 8) OpenAI SSE benchmarks:
python3 tools/bench.py --concurrency 1,2,4,8 --tokens 128 --reps 2
```

## License & Credits

Recipe scripts and docs are MIT — see [LICENSE](LICENSE). Base model weights (`Qwen/Qwen4-35B-A3B`) and drafter weights (`RadixArk/Qwen4-35B-A3B-Dflash2`) are Apache-2.0.

---

## Format & Converter FAQ (`xdna-forge` & Engram)

- **Why is the Engram file still `.gguf_file`?**
  The `20.27 GB` `Qwen4-35B-A3B-engram-Q8_0.gguf_file` is a host-RAM `mmap` dictionary, not an NPU matrix weight. For each token, `zig-xdna` hashes the last 2–3 tokens and gathers 16 rows (`~2.2 KB` total) via `ZIG_XDNA_GATHER_EARLY=1` async `PrefetchVirtualMemory`. Keeping it in `Q8_0` GGUF avoids duplicating 20 GB and lets users reuse the upstream file untouched.
- **How does `xdna-forge` convert weights?**
  `xdna-forge` streams one layer at a time (`~1 GB` peak RAM) into a `4096B`-aligned `.xdna v2` file with embedded tokenizer and `FNV-1a` checksum: VIP Dense QKV/Out & `blk.40` MTP become 8-bit `Dual8` (`Hi4+Lo4`), the Router stays `F32`, Shared Expert & 248K LM Head stay `Planar Q8`, and the 256 routed experts are `WHT-128` rotated + MSE-optimal 4-bit IRON packed.
- **Supported input formats:**
  - `xdna-forge quantize`: GGUF (`F32`, `F16`, `BF16`, `Q8_0`, `Q4_K`, `Q5_K`, `Q6_K`, `IQ4_NL`, `IQ4_XS`). We use 1-step `Q8_0` GGUF (`35.6 GB` shard 1) because `Q8_0` has higher mantissa precision than FP8 E4M3 and half the download size of `BF16`.
  - `xdna-forge quantize-dflash`: HF `BF16` `.safetensors` directory.
  - `xdna-forge quantize-hgn-drafter`: `HGN1` v2 `.hgn` drafter.
