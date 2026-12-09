#!/usr/bin/env python3
"""Reproducible OpenAI SSE & Multi-Client Concurrency Benchmark for Qwen4-35B-A3B on TriHelix.

Uses only Python stdlib. Supports:
  1. Single-stream 3-rep long-prompt TTFT + decode benchmark (default):
       python3 tools/bench.py
  2. Multi-client heterogeneous concurrency sweep (c = 1, 2, 4, 8) + live /health probe:
       python3 tools/bench.py --concurrency 1,2,4,8 --tokens 128
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
import statistics
import subprocess
import threading
import time
import urllib.error
import urllib.request
from urllib.parse import urlparse, urlunparse

PROMPT_BODY = (
    "In modern unified-memory heterogeneous computing architectures such as AMD Ryzen AI Max+ 395 "
    "(Strix Halo with 16 Zen 5 AVX-512 VNNI cores, a 40-CU Radeon 8060S RDNA 3.5 GPU, and a 32-core "
    "XDNA 2 AIE2P NPU sharing a 256-bit LPDDR5X-8000 memory bus at 256 GB/s), sparse Mixture-of-Experts "
    "language models activate only a small fraction of parameters per token while keeping huge knowledge "
    "tables such as per-layer n-gram engram embeddings resident in unified RAM. "
) * 14

CONC_PROMPTS = [
    "Write a clean, thread-safe Python token-bucket rate limiter class with allow() and refill() methods, followed by a brief complexity note.",
    "Explain how Raft leader election prevents split-brain writes using randomized election timeouts and term numbers in clear technical prose.",
    "Implement an iterative binary search tree in-order traversal in Rust without recursion and explain why its auxiliary space is O(h).",
    "Explain how compiler SSA form and dominance frontiers simplify dead-code elimination and constant propagation in modern optimizing compilers.",
    "Write a SQL query using window functions (ROW_NUMBER and LAG) to detect consecutive status transitions per device, and explain each clause.",
    "Explain how TCP BBR estimates bottleneck bandwidth and minimum round-trip propagation time compared with loss-based CUBIC congestion control.",
    "Implement a compact Merkle tree root computation in Python using hashlib.sha256 and explain how O(log N) inclusion proofs are verified.",
    "Explain how Linux io_uring submission and completion ring buffers eliminate per-I/O system call overhead for high-concurrency network servers.",
]


def resolve_url(url: str) -> str:
    """Auto-fallback from 127.0.0.1 to the WSL2 Windows host gateway when running inside NAT WSL2."""
    try:
        with urllib.request.urlopen(f"{url.rstrip('/')}/health", timeout=1.5) as r:
            if r.status == 200:
                info = json.loads(r.read().decode("utf-8", errors="replace"))
                if info.get("engine") in ("trihelix", "zig-xdna"):
                    return url.rstrip("/")
    except Exception:
        pass

    parsed = urlparse(url)
    if parsed.hostname in ("127.0.0.1", "localhost") and os.path.exists("/proc/sys/fs/binfmt_misc/WSLInterop"):
        try:
            out = subprocess.check_output(["ip", "route", "show", "default"], text=True, timeout=2)
            parts = out.split()
            if "via" in parts:
                gw = parts[parts.index("via") + 1]
                port = parsed.port or 8080
                alt = urlunparse((parsed.scheme or "http", f"{gw}:{port}", parsed.path, "", "", "")).rstrip("/")
                with urllib.request.urlopen(f"{alt}/health", timeout=1.5) as r:
                    if r.status == 200:
                        info = json.loads(r.read().decode("utf-8", errors="replace"))
                        if info.get("engine") in ("trihelix", "zig-xdna"):
                            return alt
        except Exception:
            pass
    return url.rstrip("/")


def probe_health(base_url: str) -> tuple[float, dict]:
    t0 = time.perf_counter()
    with urllib.request.urlopen(f"{base_url}/health", timeout=10) as resp:
        data = json.loads(resp.read().decode("utf-8", errors="replace"))
    return (time.perf_counter() - t0) * 1000.0, data


def stream_chat(base_url: str, model: str, prompt: str, max_tokens: int, start_barrier: threading.Barrier | None = None) -> dict:
    payload = json.dumps({
        "model": model,
        "messages": [{"role": "user", "content": prompt}],
        "temperature": 0.0,
        "max_tokens": max_tokens,
        "stream": True,
    }).encode("utf-8")
    req = urllib.request.Request(
        f"{base_url}/v1/chat/completions",
        data=payload,
        headers={"Content-Type": "application/json"},
    )

    if start_barrier is not None:
        start_barrier.wait(timeout=30)

    t0 = time.perf_counter()
    t_first = None
    chunks = 0
    usage = {}

    with urllib.request.urlopen(req, timeout=600) as resp:
        for raw_line in resp:
            line = raw_line.decode("utf-8", errors="replace").strip()
            if not line.startswith("data:"):
                continue
            data_str = line[5:].strip()
            if data_str == "[DONE]":
                break
            obj = json.loads(data_str)
            if "usage" in obj and obj["usage"]:
                usage = obj["usage"]
            choices = obj.get("choices") or []
            if choices:
                delta = choices[0].get("delta") or {}
                if delta.get("content") or delta.get("reasoning_content"):
                    if t_first is None:
                        t_first = time.perf_counter()
                    chunks += 1

    t_end = time.perf_counter()
    if t_first is None:
        t_first = t_end

    prompt_tokens = int(usage.get("prompt_tokens", 0))
    completion_tokens = int(usage.get("completion_tokens", chunks))
    ttft_s = max(t_first - t0, 1e-6)
    gen_s = max(t_end - t_first, 1e-6)
    return {
        "t0": t0,
        "t_first": t_first,
        "t_end": t_end,
        "prompt_tokens": prompt_tokens,
        "completion_tokens": completion_tokens,
        "ttft_s": ttft_s,
        "gen_s": gen_s,
        "pp_tps": (prompt_tokens / ttft_s) if prompt_tokens > 0 else 0.0,
        "tg_tps": (completion_tokens / gen_s) if completion_tokens > 0 else 0.0,
    }


def run_concurrency_sweep(base_url: str, model: str, levels: list[int], max_tokens: int, reps: int) -> int:
    hms, hinfo = probe_health(base_url)
    print(
        f"Target: {base_url} | engine={hinfo.get('engine')} v{hinfo.get('version')} | "
        f"slots={hinfo.get('max_batch_slots', '?')} | max_tokens={max_tokens} | reps={reps}",
        flush=True,
    )
    print("Warmup...", flush=True)
    _ = stream_chat(base_url, model, "Warmup: reply OK.", 16)

    rows = []
    base_agg_tps = None

    for c in levels:
        rep_agg, rep_dec_agg, rep_stream, rep_ttft_med, rep_ttft_p95, rep_wall, rep_hms = [], [], [], [], [], [], []
        last_hstate = ""

        for rep in range(1, reps + 1):
            barrier = threading.Barrier(c)
            health_box: dict = {}

            def health_watcher() -> None:
                time.sleep(0.8)
                try:
                    ms, data = probe_health(base_url)
                    health_box["ms"] = ms
                    health_box["active"] = data.get("active_requests", 0)
                    health_box["queued"] = data.get("queued_requests", 0)
                except Exception as exc:
                    health_box["err"] = str(exc)

            hw = threading.Thread(target=health_watcher, daemon=True)
            hw.start()

            prompts = [
                f"[Req c={c} r={rep} u={i} salt={7000 + rep * 97 + i * 31}] {CONC_PROMPTS[i % len(CONC_PROMPTS)]}"
                for i in range(c)
            ]

            with ThreadPoolExecutor(max_workers=c) as ex:
                futs = [ex.submit(stream_chat, base_url, model, prompts[i], max_tokens, barrier) for i in range(c)]
                results = [f.result() for f in futs]
            hw.join(timeout=2.0)

            t_min0 = min(r["t0"] for r in results)
            t_min_first = min(r["t_first"] for r in results)
            t_max_end = max(r["t_end"] for r in results)
            wall_s = max(t_max_end - t_min0, 1e-6)
            dec_span_s = max(t_max_end - t_min_first, 1e-6)
            tot_comp = sum(r["completion_tokens"] for r in results)

            e2e_agg_tps = tot_comp / wall_s
            dec_agg_tps = tot_comp / dec_span_s
            mean_stream_tps = statistics.mean(r["tg_tps"] for r in results)
            ttfts_ms = sorted(r["ttft_s"] * 1000.0 for r in results)
            ttft_med = statistics.median(ttfts_ms)
            ttft_p95 = ttfts_ms[min(len(ttfts_ms) - 1, int(round(0.95 * (len(ttfts_ms) - 1))))]
            h_lat = health_box.get("ms", 0.0)
            last_hstate = f"{health_box.get('active', '?')}/{health_box.get('queued', '?')}"

            rep_agg.append(e2e_agg_tps)
            rep_dec_agg.append(dec_agg_tps)
            rep_stream.append(mean_stream_tps)
            rep_ttft_med.append(ttft_med)
            rep_ttft_p95.append(ttft_p95)
            rep_wall.append(wall_s)
            rep_hms.append(h_lat)

            print(
                f"  [c={c} rep={rep}] total_tok={tot_comp} | wall={wall_s:.2f}s | "
                f"agg_e2e={e2e_agg_tps:.2f} tok/s (agg_dec={dec_agg_tps:.2f} tok/s) | "
                f"per_user={mean_stream_tps:.2f} tok/s | TTFT_med={ttft_med:.0f}ms (p95={ttft_p95:.0f}ms) | "
                f"/health={h_lat:.1f}ms (act/q={last_hstate})",
                flush=True,
            )

        med_e2e = statistics.median(rep_agg)
        med_dec = statistics.median(rep_dec_agg)
        med_str = statistics.median(rep_stream)
        med_ttft = statistics.median(rep_ttft_med)
        med_p95 = statistics.median(rep_ttft_p95)
        med_wall = statistics.median(rep_wall)
        med_hl = statistics.median(rep_hms)
        if base_agg_tps is None:
            base_agg_tps = med_e2e
        scale = (med_e2e / base_agg_tps) if base_agg_tps and base_agg_tps > 0 else 1.0
        rows.append((c, med_e2e, med_dec, scale, med_str, med_ttft, med_p95, med_wall, med_hl, last_hstate))

    print("\n=== CONCURRENCY SUMMARY (MEDIAN) ===")
    print("| Concurrency (`c`) | Aggregate E2E (`tok/s`) | Aggregate Decode (`tok/s`) | Scaling vs `c=1` | Per-User Stream (`tok/s`) | Median / p95 TTFT (`ms`) | Wall Time (`s`) | Live `/health` (`ms`, act/q) |")
    print("|---:|---:|---:|---:|---:|---:|---:|---:|")
    for c, e2e, dec, sc, st, tm, tp, wl, hl, hs in rows:
        print(
            f"| `{c}` | **{e2e:.2f}** | {dec:.2f} | **{sc:.2f}x** | {st:.2f} | "
            f"{tm:.0f} / {tp:.0f} | {wl:.2f} | {hl:.1f} ms (`{hs}`) |"
        )
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description="Benchmark Qwen4-35B-A3B TriHelix OpenAI server.")
    ap.add_argument("--url", default="http://127.0.0.1:8080", help="TriHelix base URL")
    ap.add_argument("--model", default="qwen4-35b-a3b", help="Model ID")
    ap.add_argument("--reps", type=int, default=3, help="Number of timed repetitions")
    ap.add_argument("--tokens", type=int, default=128, help="max_tokens per request")
    ap.add_argument(
        "--concurrency",
        default="",
        help="Comma-separated concurrency levels to sweep (e.g. '1,2,4,8'); empty = single-stream 859-tok prefill + decode bench",
    )
    args = ap.parse_args()

    base_url = resolve_url(args.url)

    if args.concurrency.strip():
        levels = [int(x.strip()) for x in args.concurrency.split(",") if x.strip()]
        return run_concurrency_sweep(base_url, args.model, levels, args.tokens, args.reps)

    print(f"Target: {base_url} | model={args.model} | reps={args.reps} | max_tokens={args.tokens}", flush=True)
    print("Warmup...", flush=True)
    _ = stream_chat(base_url, args.model, "Warmup: reply OK.", 16)

    pp_vals, tg_vals, ttft_vals = [], [], []
    for rep in range(1, args.reps + 1):
        prompt = (
            f"[Run {rep} salt={9001 + rep * 73}] {PROMPT_BODY}\n"
            "Summarize the memory-bandwidth trade-off in three concise bullet points."
        )
        r = stream_chat(base_url, args.model, prompt, args.tokens)
        pp_vals.append(r["pp_tps"])
        tg_vals.append(r["tg_tps"])
        ttft_vals.append(r["ttft_s"])
        print(
            f"  Rep {rep}: pp({r['prompt_tokens']})={r['pp_tps']:.2f} tok/s "
            f"(TTFT={r['ttft_s']:.2f}s) | tg({r['completion_tokens']})={r['tg_tps']:.2f} tok/s",
            flush=True,
        )

    print(
        f"\nMEDIAN ({args.reps} reps): "
        f"prefill={statistics.median(pp_vals):.2f} tok/s (TTFT={statistics.median(ttft_vals):.2f}s) | "
        f"decode={statistics.median(tg_vals):.2f} tok/s"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
