# Measurements, Quality Gates & Roofline Analysis (`Qwen4-35B-A3B` on Ryzen AI Max+ 395 · 128 GB UMA)

## 1. Hardware Scaling: Strix Point (`HX 370`) vs Strix Halo (`Max+ 395`)

| Subsystem | Ryzen AI 9 HX 370 *(Measured Baseline)* | Ryzen AI Max+ 395 *(Strix Halo Target)* | Scaling Factor |
|---|---:|---:|---:|
| **Unified Memory Bus** | 128-bit DDR5-5600 (`89.6 GB/s`) | **256-bit LPDDR5X-8000 (`256.0 GB/s`)** | **`2.86×` BW** |
| **Max Capacity** | 96 GB | **128 GB** (`~85 GB` free for KV after `21.05 + 0.41 + 21.76 GB`) | `1.33×` RAM |
| **iGPU (RDNA 3.5 WMMA)** | 16 CUs (`Radeon 890M`) | **40 CUs (`Radeon 8060S`, `gfx1151`)** | **`2.50×` CUs** |
| **CPU (Zen 5 AVX-512 VNNI)** | 4 Zen 5 + 8 Zen 5c (`24 MB` L3) | **16 full Zen 5 cores / 32T (`64 MB` L3)** | **`>2.0×` VNNI + `2.67×` L3** |
| **NPU (XDNA 2 AIE2P)** | 32 cores (`4×8`, 50 TOPS) | **32 cores (`4×8`, 50+ TOPS)** on `256 GB/s` fabric | Shared UMA fabric |
| **Sustained Package Power** | `~54 – 65 W` | **`120 – 140 W`** (zero GPU clock throttle when NPU active) | **`~2.2×` Power** |

---

## 2. Proven TriHelix v2 Quality Baseline (`.xdna` v2 FP8+ Grade + `RadixArk DFlash2 B=8`)

Because `.xdna` v2 (`q8_dense_wht128_v2`, `21.05 GB`) and `Qwen4-DFlash2.xdna` (`411 MB`) execute deterministic integer/BF16 arithmetic across XDNA 2 AIE2P + Zen 5 AVX-512 VNNI, **the exact same verified logit fidelity holds on both HX 370 and Max+ 395**:

| Checkpoint & Path (`zig-xdna eval-kl`, `130.12M` Logits) | Perplexity (`PPL`) | `ΔPPL` vs GGUF FP32 | Mean `KL(P\|\|Q)` (nats) | Median `KL` (nats) | Top-1 Agree | Top-5 Overlap |
|---|---:|---:|---:|---:|---:|---:|
| **Untouched `UD-Q4_K_M` GGUF (`FP32` Reference)** | **`3.927152`** | `0.000%` | `0.000000` | `0.000000` | `100.00%` | `100.00%` |
| Legacy `.xdna` v1 (`19.71 GB`, 4-bit Dense/MoE/LM) | `3.948574` | `+0.545%` | `0.083256` | `0.014693` | `89.50%` | `83.24%` |
| **TriHelix v2 `.xdna` v2 (`21.05 GB`, Decode/Verify `B=4..8`)** | **`3.916272`** | **`-0.277%` (better)** | **`0.033912` (`2.46×` lower)** | **`0.004662` (`3.15×` lower)** | **`92.75%`** (`99.62%` exact shortlist) | **`88.93%` (`+5.69 pp`)** |
| **TriHelix v2 `.xdna` v2 (`21.05 GB`, Tri-Engine Prefill)** | **`3.898635`** | **`-0.726%` (better)** | **`0.031865` (`2.61×` lower)** | **`0.004413` (`3.33×` lower)** | **`93.51%`** | **`89.08%` (`+5.84 pp`)** |

- **`tools/eval_quality.py` (`temperature=0`):** **`6/6` (`100%`) multi-step math**, **`2/2` (`100%`) live-executed Python**, **`4K` needle (`100%`)**, **`C=1` vs `C=4` bit-exact SHA-256 (`4/4`)**, and **`511/511` (`100%`) bit-exact lossless greedy parity** between `DFlash2 B=8` and pure `B=1` AR.

---

## 3. Validation Checklist (Populated by `tools/halo_probe_and_tune.ps1`)

- [ ] **Stage 1A — XDNA 2 NPU LPDDR5X-8000 Ceiling (`bench-b4` & `bench-b16`):** Record peak `GB/s` vs HX 370's `55.1 GB/s` (`B=1`) / `104.3 GB/s` eff (`B=4`) / `366.9 GB/s` eff (`B=16`).
- [ ] **Stage 1B — 40-CU Radeon 8060S WMMA (`bench-vk`):** Record `QKV` / `Out` / `MoE` `TFLOP/s` + `VK_EXT_external_memory_host` zero-copy verification on `gfx1151`.
- [ ] **Stage 2A — `.xdna` v2 + `DFlash2` Auto-Conversion (`trihelix-forge.exe`):** Verify `Qwen4-35B-A3B-v2.xdna` (`21.05 GB`) + `Qwen4-DFlash2.xdna` (`411 MB`) FNV-1a integrity.
- [ ] **Stage 2B — Thread Pool (`T = 16 / 24 / 32`) & 120W 2-Way vs 3-Way Prefill Shootout:** Lock optimal split across 2× 8-core Zen 5 CCDs (`64 MB` L3) + 40-CU 8060S + 32c XDNA 2.
- [ ] **Stage 2C — `0%`-GPU `DFlash2 B=8` Solo Decode:** Lock 3-rep median `pp1635` and `tg128` `tok/s` across code, math, and prose.
- [ ] **Stage 2D — Multi-Client Continuous Batching (`c = 1, 2, 4, 8` over HTTP):** Automated PowerShell `RunspacePool` sweep measuring `4 × K=1` `B=8` aggregate `tok/s`, per-stream `tok/s`, TTFT, and live `/health` latency.

---

## 4. Measured `HX 370` Baseline vs Strix Halo (`256 GB/s`) Roofline Projection

| Concurrency / Workload | HX 370 (`89.6 GB/s` DDR5-5600, *Measured TriHelix v2*) | Strix Halo (`256 GB/s` LPDDR5X-8000, *Projected TriHelix v2*) | GPU Usage |
|---|---:|---:|---:|
| **Solo `DFlash2 B=8` (`c = 1`, Tables / Math / Code)** | **`28.7 – 40.0 tok/s`** (`30.64` bench med, `71–83%` block acc) | *`~80 – 105 tok/s`* | **`0%` decode** |
| **Solo `DFlash2 B=8` (`c = 1`, Analytical Prose)** | **`22.11 tok/s`** (`59–62%` block acc) | *`~62 – 75 tok/s`* | **`0%` decode** |
| **`c = 2`** *(`2 × K=1` `B=4` Multi-Slot MTP)* | `24.81 tok/s` (`2 × 13.15 tok/s`, `3.1 ms` `/health`) | *`~70 – 85 tok/s` (`2 × ~39 tok/s`)* | **`0%`** |
| **`c = 4`** *(`4 × K=1` `B=8` Multi-Slot MTP)* | **`36.58 tok/s`** (`35.16` E2E, `4 × 9.88 tok/s`, `3.3 ms` `/health`) | *`~95 – 115 tok/s` (`4 × 24–29 tok/s`)* | **`0%`** |
| **`c = 8`** *(`4 × K=1` `B=8` + Async FIFO)* | **`36.56 tok/s`** (`35.75` E2E, `3.4 ms` `/health`) | *`~95 – 115 tok/s` (continuous refill)* | **`0%`** |

---

## `TriHelix v2.2` (`zig-xdna v0.13.4` · 1-Step `Q8_0 -> .xdna v2` + Built-In 8-bit MTP + `GATHER_EARLY=1`)

- **1-Step `Q8_0` Source:** Eliminates `UD-Q4_K_M` double-quantization (`21.07 GB`, `950/950` tensors `4096B`-aligned, `FNV-1a` verified).
- **Exact `eval-kl` vs `Q8_0` FP32 Reference (`524` preds × `248,320` vocab):** `Mean KL = 0.027559 nats` (`-23.0%` vs `Q4_K_M`-sourced `0.035766`), `Max KL = 0.676174` (`-38.6%`), `Top-1 = 500/524 (95.42%)`.
- **`eval_quality.py`:** `100% PASS` (`math=6/6`, `code=2/2`, `needle4k=True`, `c4_parity=True`).
- **`hard_quality_eval.py`:** **`17/21`** (up from `14/21` on `UD-Q4_K_M`-sourced).
- **HX 370 `bench.py` (`TriHelix v2.2` · `c = 1, 2, 4`, 128 tokens):** `c=1` **`28.35 tok/s` decode** (`31.92 tok/s` peak, `24.41 tok/s` E2E), `c=2` **`26.46 tok/s` E2E**, `c=4 rep=1` **`37.21 tok/s` E2E / `38.47 tok/s` decode**.
