#!/usr/bin/env python3
"""Reproducible 3-rep OpenAI SSE benchmark for Qwen4-35B-A3B on zig-xdna.

Uses only Python stdlib. Measures uncached TTFT (prefill tok/s) and streaming
decode throughput (tok/s) over /v1/chat/completions with unique salt per run.
"""

import argparse
import json
import statistics
import time
import urllib.request

PROMPT_BODY = (
    "In modern unified-memory heterogeneous computing architectures such as AMD Ryzen AI 300 "
    "(Strix Point with Zen 5 AVX-512 VNNI cores and a 32-core XDNA 2 AIE2P NPU sharing a 128-bit "
    "DDR5-5600 memory bus at 89.6 GB/s), sparse Mixture-of-Experts language models activate only "
    "a small fraction of parameters per token while keeping huge knowledge tables such as per-layer "
    "n-gram engram embeddings resident in host DDR5 RAM. "
) * 14


def stream_chat(base_url: str, model: str, prompt: str, max_tokens: int) -> dict:
    payload = json.dumps({
        "model": model,
        "messages": [{"role": "user", "content": prompt}],
        "temperature": 0.0,
        "max_tokens": max_tokens,
        "stream": True,
    }).encode("utf-8")
    req = urllib.request.Request(
        f"{base_url.rstrip('/')}/v1/chat/completions",
        data=payload,
        headers={"Content-Type": "application/json"},
    )

    t0 = time.perf_counter()
    t_first = None
    chunks = 0
    usage = {}

    with urllib.request.urlopen(req, timeout=300) as resp:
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
        "prompt_tokens": prompt_tokens,
        "completion_tokens": completion_tokens,
        "ttft_s": ttft_s,
        "gen_s": gen_s,
        "pp_tps": (prompt_tokens / ttft_s) if prompt_tokens > 0 else 0.0,
        "tg_tps": (completion_tokens / gen_s) if completion_tokens > 0 else 0.0,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Benchmark Qwen4-35B-A3B zig-xdna OpenAI server.")
    ap.add_argument("--url", default="http://127.0.0.1:8080", help="zig-xdna base URL")
    ap.add_argument("--model", default="qwen4-35b-a3b", help="Model ID")
    ap.add_argument("--reps", type=int, default=3, help="Number of timed repetitions")
    ap.add_argument("--tokens", type=int, default=128, help="max_tokens per repetition")
    args = ap.parse_args()

    print(f"Target: {args.url} | model={args.model} | reps={args.reps} | max_tokens={args.tokens}", flush=True)
    print("Warmup...", flush=True)
    _ = stream_chat(args.url, args.model, "Warmup: reply OK.", 16)

    pp_vals, tg_vals, ttft_vals = [], [], []
    for rep in range(1, args.reps + 1):
        prompt = (
            f"[Run {rep} salt={9001 + rep * 73}] {PROMPT_BODY}\n"
            "Summarize the memory-bandwidth trade-off in three concise bullet points."
        )
        r = stream_chat(args.url, args.model, prompt, args.tokens)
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
