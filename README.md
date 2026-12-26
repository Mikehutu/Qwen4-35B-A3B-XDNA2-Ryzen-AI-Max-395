# Moved to TriHelix

> **This standalone Strix Halo recipe repository has been consolidated into [`Mikehutu/trihelix`](https://github.com/Mikehutu/trihelix) and archived.**

Install **TriHelix** once to download, verify, and run **Qwen4-35B-A3B** on **AMD Ryzen AI Max+ 395 (Strix Halo, 128 GB UMA)**:

1. Download **TriHelix** from [`Mikehutu/trihelix`](https://github.com/Mikehutu/trihelix).
2. Pull the `.xdna` checkpoint:
   ```bash
   trihelix pull qwen4-35b-a3b
   ```
3. Launch with Strix Halo defaults (`TRIHELIX_THREADS=24`, `TRIHELIX_CTX=131072`).

- **Strix Halo NPU hardware reports:** [`Mikehutu/trihelix#1`](https://github.com/Mikehutu/trihelix/issues/1)
- **Prebuilt `.xdna` weights:** [`hutubros-lab/Qwen4-35B-A3B-XDNA2`](https://huggingface.co/hutubros-lab/Qwen4-35B-A3B-XDNA2)
- **Full model catalog & docs:** [`Mikehutu/trihelix/docs/MODELS.md`](https://github.com/Mikehutu/trihelix/blob/main/docs/MODELS.md)
