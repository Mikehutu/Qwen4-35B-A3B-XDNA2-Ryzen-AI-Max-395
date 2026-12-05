# Measurements & Roofline Analysis (`Qwen4-35B-A3B` on Ryzen AI Max+ 395 · 128 GB UMA)

## 1. Hardware Scaling: Strix Point (`HX 370`) vs Strix Halo (`Max+ 395`)

| Subsystem | Ryzen AI 9 HX 370 *(Measured Baseline)* | Ryzen AI Max+ 395 *(Strix Halo Target)* | Scaling Factor |
|---|---:|---:|---:|
| **Unified Memory Bus** | 128-bit DDR5-5600 (`89.6 GB/s`) | **256-bit LPDDR5X-8000 (`256.0 GB/s`)** | **`2.86×` BW** |
| **Max Capacity** | 96 GB | **128 GB** (`>80 GB` free for KV after 41.5 GB model+Engram) | `1.33×` RAM |
| **iGPU (RDNA 3.5 WMMA)** | 16 CUs (`Radeon 890M`) | **40 CUs (`Radeon 8060S`, `gfx1151`)** | **`2.50×` CUs** |
| **CPU (Zen 5 AVX-512 VNNI)** | 4 Zen 5 + 8 Zen 5c (`24 MB` L3) | **16 full Zen 5 cores / 32T (`64 MB` L3)** | **`>2.0×` VNNI + `2.67×` L3** |
| **NPU (XDNA 2 AIE2P)** | 32 cores (`4×8`, 50 TOPS) | **32 cores (`4×8`, 50+ TOPS)** on `256 GB/s` fabric | Shared UMA fabric |
| **Sustained Package Power** | `~54 – 65 W` | **`120 – 140 W`** (zero GPU clock throttle when NPU active) | **`~2.2×` Power** |

---

## 2. Validation Checklist (Populated by `tools/halo_probe_and_tune.ps1`)

- [ ] **Stage 1A — XDNA 2 NPU LPDDR5X-8000 Ceiling (`bench-b4` & `bench-b16`):** Record peak `GB/s` vs HX 370's `55.1 GB/s` (`B=1`) / `104.3 GB/s` eff (`B=4`) / `366.9 GB/s` eff (`B=16`).
- [ ] **Stage 1B — 40-CU Radeon 8060S WMMA (`bench-vk`):** Record `QKV` / `Out` / `MoE` `TFLOP/s` + `VK_EXT_external_memory_host` zero-copy verification on `gfx1151`.
- [ ] **Stage 2A — Thread Pool Scaling (`ZIG_XDNA_THREADS = 16 / 24 / 32`):** Lock optimal thread count across 2× 8-core Zen 5 CCDs (`64 MB` L3).
- [ ] **Stage 2B — 120W 2-Way (`GPU+CPU`) vs 3-Way (`GPU+NPU+CPU`) Prefill Shootout:** Verify whether Strix Halo's `120–140W` package unlocks additive 3-way prefill (`VK_QKV + PF_NPU_PCT + Zen 5`).
- [ ] **Stage 2C — `0%`-GPU Decode (`MTP K=1..3`):** Lock 3-rep median `pp859` / `pp1722` and `tg128` `tok/s`.
