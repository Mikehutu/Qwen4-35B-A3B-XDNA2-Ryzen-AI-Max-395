#!/usr/bin/env bash
# Native Linux Silicon Probe & Auto-Tuner for AMD Ryzen AI Max+ 395 (Strix Halo · 128 GB · TriHelix v1.0.3)
# Zero Python / SDK / compiler install required.
#
# Usage:
#   Stage 1 (30 seconds, ZERO model download — probes NPU, amdxdna/IOMMU, and Radeon 8060S Vulkan):
#     ./tools/halo_probe_and_tune.sh
#
#   Stage 2 (Full Qwen4-35B-A3B thread/split + HTTP concurrency sweep):
#     ./tools/halo_probe_and_tune.sh \
#       --model ./models/qwen4-35b-a3b/Qwen4-35B-A3B-v2.xdna \
#       --dflash ./models/qwen4-35b-a3b/Qwen4-DFlash2.xdna \
#       --engram ./models/qwen4-35b-a3b/Qwen4-35B-A3B-engram-Q8_0.gguf_file
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

MODEL_PATH=""
DFLASH_PATH=""
MTP_OVERLAY_PATH=""
ENGRAM_PATH="none"
ENABLE_3WAY=0
TEST_VK_DECODE=0
BIN_DIR="${REPO_ROOT}/bin"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --model) MODEL_PATH="$2"; shift 2 ;;
        --dflash) DFLASH_PATH="$2"; shift 2 ;;
        --mtp-overlay) MTP_OVERLAY_PATH="$2"; shift 2 ;;
        --engram) ENGRAM_PATH="$2"; shift 2 ;;
        --bin-dir) BIN_DIR="$2"; shift 2 ;;
        --enable-3way) ENABLE_3WAY=1; shift ;;
        --test-vk-decode) TEST_VK_DECODE=1; shift ;;
        -h|--help)
            sed -n '2,15p' "$0"
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

REPORT="${SCRIPT_DIR}/halo_report_linux_$(date +%Y%m%d_%H%M%S).txt"

log_section() {
    local title="$1"
    {
        echo ""
        echo "===================================================================="
        echo "  ${title}"
        echo "===================================================================="
    } | tee -a "$REPORT"
}

run_logged() {
    echo ">> $*" | tee -a "$REPORT"
    "$@" 2>&1 | tee -a "$REPORT" || true
}

# Locate or auto-download TriHelix Linux bundle
ENGINE_BIN=""
for cand in "${BIN_DIR}/trihelix" "${REPO_ROOT}/bin/trihelix" "$(command -v trihelix 2>/dev/null || true)"; do
    [[ -n "$cand" && -x "$cand" ]] && { ENGINE_BIN="$cand"; break; }
done

if [[ -z "$ENGINE_BIN" ]]; then
    URL="${TRIHELIX_RELEASE_URL:-https://github.com/Mikehutu/trihelix/releases/download/v1.0.3/trihelix-linux-x64.tar.gz}"
    echo "[probe] Downloading TriHelix v1.0.3 Linux bundle from ${URL}..."
    TMP_TGZ="/tmp/trihelix-linux-$$.tar.gz"
    curl -fL --progress-bar "$URL" -o "$TMP_TGZ"
    tar -xzf "$TMP_TGZ" -C "$REPO_ROOT"
    rm -f "$TMP_TGZ"
    ENGINE_BIN="${REPO_ROOT}/bin/trihelix"
fi

FORGE_BIN=""
for cand in "${BIN_DIR}/trihelix-forge" "${REPO_ROOT}/bin/trihelix-forge" "$(dirname "$ENGINE_BIN")/trihelix-forge"; do
    [[ -n "$cand" && -x "$cand" ]] && { FORGE_BIN="$cand"; break; }
done

if [[ -z "${HRX_LIB:-}" && -f "${REPO_ROOT}/lib/libhrx.so" ]]; then
    export HRX_LIB="${REPO_ROOT}/lib/libhrx.so"
fi

B4_DIR="${ZIG_XDNA_UNIV_B4_DIR:-${REPO_ROOT}/kernels/build-univ-b4}"
B16_DIR="${ZIG_XDNA_UNIV_B16_DIR:-${REPO_ROOT}/kernels/build-univ-b16}"
[[ -d "$B16_DIR" ]] && export ZIG_XDNA_UNIV_B16_DIR="$B16_DIR"

log_section "0. SYSTEM HARDWARE & LINUX ENVIRONMENT"
{
    echo "Timestamp : $(date -Iseconds)"
    echo "Kernel    : $(uname -a)"
    if [[ -f /etc/os-release ]]; then
        echo "Distro    : $(grep -E '^PRETTY_NAME=' /etc/os-release | cut -d= -f2- | tr -d '"')"
    fi
    if command -v lscpu >/dev/null 2>&1; then
        echo "CPU       : $(lscpu | awk -F: '/Model name/{gsub(/^[ \t]+/,"",$2); print $2; exit}') ($(nproc) logical threads)"
    fi
    echo "Memory    : $(free -h | awk '/Mem:/{print $2 " total, " $7 " available"}')"
    echo "ulimit -l : $(ulimit -l)"
    echo "Cmdline   : $(cat /proc/cmdline 2>/dev/null || echo unavailable)"
    if command -v lspci >/dev/null 2>&1; then
        echo "PCI GPU/NPU:"
        lspci -nn | grep -iE '17f0|vga|display|amd.*npu|ryzen' | sed 's/^/  /' || true
    fi
    if [[ -e /dev/accel/accel0 ]]; then
        echo "/dev/accel: $(ls -l /dev/accel/accel0)"
    else
        echo "/dev/accel: MISSING (/dev/accel/accel0 not found)"
        if grep -q 'amd_iommu=off' /proc/cmdline 2>/dev/null; then
            echo "WARNING   : Kernel cmdline has amd_iommu=off — Linux amdxdna requires IOMMU enabled (e.g. amd_iommu=pt)."
        fi
    fi
    if command -v vulkaninfo >/dev/null 2>&1; then
        echo "Vulkan    : $(vulkaninfo --summary 2>/dev/null | grep -E 'deviceName|driverInfo' | head -n 4 | tr '\n' ' ')"
    fi
    echo "Engine    : ${ENGINE_BIN} ($("${ENGINE_BIN}" --version 2>/dev/null || echo unknown))"
} | tee -a "$REPORT"

log_section "1A. XDNA 2 NPU PROBE & LPDDR5X-8000 BANDWIDTH (ZERO MODEL DOWNLOAD)"
run_logged "$ENGINE_BIN" probe
if [[ -e /dev/accel/accel0 ]]; then
    [[ -d "$B4_DIR" ]]  && run_logged "$ENGINE_BIN" bench-b4 "$B4_DIR"
    [[ -d "$B16_DIR" ]] && run_logged "$ENGINE_BIN" bench-b16 "$B16_DIR"
else
    echo "[probe] Skipping bench-b4/bench-b16 because /dev/accel/accel0 is not present." | tee -a "$REPORT"
fi

log_section "1B. RADEON 8060S (40-CU RDNA 3.5) VULKAN WMMA & FLASH-ATTENTION PROBE"
run_logged "$ENGINE_BIN" bench-vk
run_logged "$ENGINE_BIN" bench-vk-attn

if [[ -z "$MODEL_PATH" || ! -f "$MODEL_PATH" ]]; then
    log_section "STAGE 1 COMPLETE! (Pass --model <path.xdna> to run Stage 2 Qwen4-35B-A3B Auto-Tuner)"
    echo ""
    echo "Saved full report to: ${REPORT}"
    exit 0
fi

if [[ ! -e /dev/accel/accel0 ]]; then
    echo "ERROR: Stage 2 Qwen4 NPU sweep requires /dev/accel/accel0. Remove amd_iommu=off (use amd_iommu=pt), reboot, and re-run." | tee -a "$REPORT"
    exit 1
fi

RUN_MODEL="$MODEL_PATH"
if [[ "${MODEL_PATH,,}" == *.gguf && -n "$FORGE_BIN" ]]; then
    XDNA_CAND="${MODEL_PATH%.*}.xdna"
    if [[ ! -f "$XDNA_CAND" ]]; then
        log_section "2A. CONVERTING GGUF -> NATIVE .XDNA v2"
        run_logged "$FORGE_BIN" quantize "$MODEL_PATH" "$XDNA_CAND"
        run_logged "$FORGE_BIN" inspect "$XDNA_CAND"
    fi
    [[ -f "$XDNA_CAND" ]] && RUN_MODEL="$XDNA_CAND"
fi

MODEL_DIR="$(dirname "$RUN_MODEL")"
AUTO_DFLASH="${MODEL_DIR}/Qwen4-DFlash2.xdna"
if [[ -n "$DFLASH_PATH" && -e "$DFLASH_PATH" ]]; then
    if [[ -d "$DFLASH_PATH" && -n "$FORGE_BIN" ]]; then
        if [[ ! -f "$AUTO_DFLASH" ]]; then
            log_section "2A-DF. CONVERTING RADIXARK DFLASH2 -> Qwen4-DFlash2.xdna"
            run_logged "$FORGE_BIN" quantize-dflash "$DFLASH_PATH" "$AUTO_DFLASH"
            run_logged "$FORGE_BIN" inspect "$AUTO_DFLASH"
        fi
        [[ -f "$AUTO_DFLASH" ]] && export ZIG_XDNA_DFLASH="$AUTO_DFLASH"
    else
        export ZIG_XDNA_DFLASH="$DFLASH_PATH"
    fi
elif [[ -f "$AUTO_DFLASH" ]]; then
    export ZIG_XDNA_DFLASH="$AUTO_DFLASH"
fi

AUTO_MTP="${MODEL_DIR}/Qwen4-MTP-v1.xdna"
if [[ -n "$MTP_OVERLAY_PATH" && -f "$MTP_OVERLAY_PATH" ]]; then
    export ZIG_XDNA_MTP_OVERLAY="$MTP_OVERLAY_PATH"
elif [[ -f "$AUTO_MTP" ]]; then
    export ZIG_XDNA_MTP_OVERLAY="$AUTO_MTP"
fi

export ZIG_XDNA_DENSE_Q8=1
export ZIG_XDNA_PIN_MOE=1
export ZIG_XDNA_DFLASH_LM_CHUNKS=4
export ZIG_XDNA_CTX=4096
export ZIG_XDNA_HC_INT4=0

LONG_PROMPT="$(printf 'You are a senior systems performance engineer reviewing a pure-Zig inference runtime on an AMD Ryzen AI Max+ 395 (16-core Zen 5 AVX-512 VNNI + 40-CU Radeon 8060S RDNA 3.5 WMMA + 32-core XDNA 2 AIE2P NPU over 256 GB/s LPDDR5X-8000 unified memory). %.0s' {1..10})Write a concise Python helper that parses latency logs and prints median tok/s."
CODE_PROMPT="Write a clean, thread-safe Python LRU cache class with get, put, and O(1) eviction."

log_section "2B. STRIX HALO AUTO-TUNER SWEEP (THREADS & 0%-GPU vs VULKAN PREFILL SPLITS)"
run_cfg() {
    local name="$1" vk="$2" vd="$3" thr="$4" vq="$5" vo="$6" vm="$7" nq="$8" no="$9"
    echo "" | tee -a "$REPORT"
    echo "--- Testing ${name} ---" | tee -a "$REPORT"
    ZIG_XDNA_VK_PREFILL="$vk" ZIG_XDNA_VK_DECODE="$vd" ZIG_XDNA_THREADS="$thr" \
    ZIG_XDNA_VK_QKV_PCT="$vq" ZIG_XDNA_VK_OUT_PCT="$vo" ZIG_XDNA_VK_MOE_PCT="$vm" \
    ZIG_XDNA_PF_NPU_PCT="$nq" ZIG_XDNA_PF_OUT_NPU_PCT="$no" \
        run_logged "$ENGINE_BIN" run-qwen4-mtp "$B4_DIR" "$RUN_MODEL" "$ENGRAM_PATH" "$LONG_PROMPT" 128
}

run_cfg "Strict-0%-GPU (T=24)"                          0 0 24  0  0  0 55 35
run_cfg "TriEngine-2Way (T=16, VK=88/88/80, 0%-GPU-Dec)" 1 0 16 88 88 80  0  0
run_cfg "TriEngine-2Way (T=24, VK=92/92/85, 0%-GPU-Dec)" 1 0 24 92 92 85  0  0
run_cfg "TriEngine-2Way (T=32, VK=92/92/88, 0%-GPU-Dec)" 1 0 32 92 92 88  0  0
if [[ "$TEST_VK_DECODE" == "1" ]]; then
    run_cfg "Vulkan-Decode-8060S (VK_DECODE=1, T=16)"    1 1 16 92 92 85  0  0
fi
if [[ "$ENABLE_3WAY" == "1" ]]; then
    echo "[WARN] --enable-3way enabled: simultaneous GPU+NPU prefill can trigger Strix Halo dynamic fclk hangs (ROCm/TheRock#8709)." | tee -a "$REPORT"
    run_cfg "TriEngine-3Way-120W (T=24, VK=80+NPU=12+CPU)" 1 0 24 80 80 85 12 12
fi

log_section "2C. SHORT CODING PEAK DECODE CHECK (T=24, 0% GPU DURING DECODE)"
ZIG_XDNA_VK_PREFILL=1 ZIG_XDNA_VK_DECODE=0 ZIG_XDNA_THREADS=24 \
    run_logged "$ENGINE_BIN" run-qwen4-mtp "$B4_DIR" "$RUN_MODEL" "$ENGRAM_PATH" "$CODE_PROMPT" 128

log_section "ALL DONE! Saved report to ${REPORT}"
echo "Please attach ${REPORT} to https://github.com/Mikehutu/trihelix/issues/1"
