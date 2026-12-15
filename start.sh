#!/usr/bin/env bash
# Start the Qwen4-35B-A3B XDNA 2 NPU OpenAI server for AMD Ryzen AI Max+ 395 (Strix Halo · TriHelix v1.0.3).
# Supports both native Linux x86_64 (`amdxdna` + `libhrx.so`) and WSL2 (`trihelix.exe` + `hrx.dll`).
# Zero-config: env vars override optional recipe.conf; auto-downloads TriHelix + kernels
# and missing .xdna weights from Hugging Face (no Python required).
# Usage: ./start.sh [--fg] | PORT=8080 THINK=0 ./start.sh
set -euo pipefail

IS_WSL=0
if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null && command -v wslpath >/dev/null 2>&1; then
    IS_WSL=1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_FILE="${REPO_ROOT}/recipe.conf"
LOG_FILE="${REPO_ROOT}/.serve.log"
PID_FILE="${REPO_ROOT}/.serve.pid"

FG_MODE=0
[[ "${1:-}" == "--fg" ]] && FG_MODE=1

_ENV_HOST="${HOST:-${TRIHELIX_HOST:-${ZIG_XDNA_HOST:-}}}"
_ENV_PORT="${PORT:-${TRIHELIX_PORT:-${ZIG_XDNA_PORT:-}}}"
_ENV_MODEL_DIR="${MODEL_DIR:-}"
_ENV_HF_REPO="${HF_REPO:-}"
_ENV_ENGRAM_HF_REPO="${ENGRAM_HF_REPO:-}"
_ENV_ENGRAM_HF_FILE="${ENGRAM_HF_FILE:-}"
_ENV_AUTO_DL="${AUTO_DOWNLOAD:-}"
_ENV_ENGRAM="${ENGRAM:-}"
_ENV_DFLASH="${DFLASH:-}"
_ENV_VK_PREFILL="${VK_PREFILL:-${TRIHELIX_VK_PREFILL:-${ZIG_XDNA_VK_PREFILL:-}}}"
_ENV_GATHER_EARLY="${GATHER_EARLY:-${TRIHELIX_GATHER_EARLY:-${ZIG_XDNA_GATHER_EARLY:-}}}"
_ENV_THINK="${THINK:-${TRIHELIX_THINK:-${ZIG_XDNA_THINK:-}}}"
_ENV_CTX="${CTX:-${TRIHELIX_CTX:-${ZIG_XDNA_CTX:-}}}"
_ENV_THREADS="${THREADS:-${TRIHELIX_THREADS:-${ZIG_XDNA_THREADS:-}}}"
_ENV_EXE="${TRIHELIX_BIN:-${ZIG_XDNA_EXE:-}}"
_ENV_MODEL="${QWEN4_MODEL:-${QWEN4_GGUF:-}}"
_ENV_ENGRAM_FILE="${QWEN4_ENGRAM_GGUF:-}"
_ENV_DFLASH_FILE="${TRIHELIX_DFLASH:-${ZIG_XDNA_DFLASH:-}}"

if [[ -f "$CONF_FILE" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
        key="${line%%=*}"
        val="${line#*=}"
        key="$(echo "$key" | xargs)"
        val="${val#\"}" ; val="${val%\"}"
        val="${val#\'}" ; val="${val%\'}"
        [[ -n "$key" ]] && export "${key}=${val}"
    done < "$CONF_FILE"
fi

[[ -n "$_ENV_HOST" ]] && HOST="$_ENV_HOST"
[[ -n "$_ENV_PORT" ]] && PORT="$_ENV_PORT"
[[ -n "$_ENV_MODEL_DIR" ]] && MODEL_DIR="$_ENV_MODEL_DIR"
[[ -n "$_ENV_HF_REPO" ]] && HF_REPO="$_ENV_HF_REPO"
[[ -n "$_ENV_ENGRAM_HF_REPO" ]] && ENGRAM_HF_REPO="$_ENV_ENGRAM_HF_REPO"
[[ -n "$_ENV_ENGRAM_HF_FILE" ]] && ENGRAM_HF_FILE="$_ENV_ENGRAM_HF_FILE"
[[ -n "$_ENV_AUTO_DL" ]] && AUTO_DOWNLOAD="$_ENV_AUTO_DL"
[[ -n "$_ENV_ENGRAM" ]] && ENGRAM="$_ENV_ENGRAM"
[[ -n "$_ENV_DFLASH" ]] && DFLASH="$_ENV_DFLASH"
[[ -n "$_ENV_VK_PREFILL" ]] && ZIG_XDNA_VK_PREFILL="$_ENV_VK_PREFILL"
[[ -n "$_ENV_GATHER_EARLY" ]] && ZIG_XDNA_GATHER_EARLY="$_ENV_GATHER_EARLY"
[[ -n "$_ENV_THINK" ]] && ZIG_XDNA_THINK="$_ENV_THINK"
[[ -n "$_ENV_CTX" ]] && ZIG_XDNA_CTX="$_ENV_CTX"
[[ -n "$_ENV_THREADS" ]] && ZIG_XDNA_THREADS="$_ENV_THREADS"
[[ -n "$_ENV_EXE" ]] && ZIG_XDNA_EXE="$_ENV_EXE"
[[ -n "$_ENV_MODEL" ]] && QWEN4_MODEL="$_ENV_MODEL"
[[ -n "$_ENV_ENGRAM_FILE" ]] && QWEN4_ENGRAM_GGUF="$_ENV_ENGRAM_FILE"
[[ -n "$_ENV_DFLASH_FILE" ]] && ZIG_XDNA_DFLASH="$_ENV_DFLASH_FILE"

HOST="${HOST:-0.0.0.0}"
PORT="${PORT:-8080}"
MODEL_DIR="${MODEL_DIR:-${REPO_ROOT}/models/qwen4-35b-a3b}"
HF_REPO="${HF_REPO:-hutubros-lab/Qwen4-35B-A3B-XDNA2}"
ENGRAM_HF_REPO="${ENGRAM_HF_REPO:-unsloth/Qwen4-35B-A3B-GGUF}"
ENGRAM_HF_FILE="${ENGRAM_HF_FILE:-engram/Qwen4-35B-A3B-engram-Q8_0.gguf_file}"
AUTO_DOWNLOAD="${AUTO_DOWNLOAD:-1}"
ENGRAM="${ENGRAM:-1}"
DFLASH="${DFLASH:-1}"

export ZIG_XDNA_HOST="$HOST"
export ZIG_XDNA_PORT="$PORT"
export ZIG_XDNA_THREADS="${ZIG_XDNA_THREADS:-24}"
export ZIG_XDNA_DENSE_Q8="${ZIG_XDNA_DENSE_Q8:-1}"
export ZIG_XDNA_PIN_MOE="${ZIG_XDNA_PIN_MOE:-1}"
export ZIG_XDNA_DFLASH_LM_CHUNKS="${ZIG_XDNA_DFLASH_LM_CHUNKS:-4}"
export ZIG_XDNA_MTP_K="${ZIG_XDNA_MTP_K:-1}"
export ZIG_XDNA_MTP_LM_CHUNKS="${ZIG_XDNA_MTP_LM_CHUNKS:-8}"
export ZIG_XDNA_LM_NPU_CHUNKS="${ZIG_XDNA_LM_NPU_CHUNKS:-10}"
export ZIG_XDNA_QKV_MODE="${ZIG_XDNA_QKV_MODE:-2}"
export ZIG_XDNA_HC_INT4="${ZIG_XDNA_HC_INT4:-0}"
export ZIG_XDNA_VK_PREFILL="${ZIG_XDNA_VK_PREFILL:-1}"
export ZIG_XDNA_VK_QKV_PCT="${ZIG_XDNA_VK_QKV_PCT:-92}"
export ZIG_XDNA_VK_OUT_PCT="${ZIG_XDNA_VK_OUT_PCT:-92}"
export ZIG_XDNA_VK_MOE_PCT="${ZIG_XDNA_VK_MOE_PCT:-85}"
export ZIG_XDNA_GATHER_EARLY="${ZIG_XDNA_GATHER_EARLY:-1}"
export ZIG_XDNA_CTX="${ZIG_XDNA_CTX:-131072}"
export ZIG_XDNA_MAX_TOKENS="${ZIG_XDNA_MAX_TOKENS:-32768}"
export ZIG_XDNA_THINK="${ZIG_XDNA_THINK:-0}"
export ZIG_XDNA_THINK_AS_CONTENT="${ZIG_XDNA_THINK_AS_CONTENT:-1}"
export ZIG_XDNA_LIVE_LOG="${ZIG_XDNA_LIVE_LOG:-1}"
export ZIG_XDNA_SUFFIX_DRAFT="${ZIG_XDNA_SUFFIX_DRAFT:-1}"

if [[ "$IS_WSL" == "1" ]]; then
    if [[ -d "/mnt/c/Windows/System32" && ! -f "/mnt/c/Windows/System32/vcruntime140_1.dll" ]]; then
        echo "[recipe] WARNING: Missing C:\\Windows\\System32\\vcruntime140_1.dll (required by hrx.dll)." >&2
        echo "[recipe] Install with: powershell.exe -Command \"winget install -e --id Microsoft.VCRedist.2015+.x64\"" >&2
    fi
else
    if [[ ! -e /dev/accel/accel0 ]]; then
        echo "[recipe] WARNING: /dev/accel/accel0 not found (Linux amdxdna NPU device missing)." >&2
        if grep -q 'amd_iommu=off' /proc/cmdline 2>/dev/null; then
            echo "[recipe] CAUSE  : Kernel cmdline contains amd_iommu=off. Linux amdxdna requires IOMMU enabled (e.g., amd_iommu=pt)." >&2
        fi
    fi
    ulimit -l unlimited 2>/dev/null || true
fi

WIN_HOST=""
if [[ "$IS_WSL" == "1" ]]; then
    WIN_HOST="$(ip route show default 2>/dev/null | awk '{print $3; exit}')"
fi
for candidate in "127.0.0.1" "$WIN_HOST"; do
    [[ -z "$candidate" ]] && continue
    if HEALTH="$(curl -fsS -m 1 "http://${candidate}:${PORT}/health" 2>/dev/null)" && [[ "$HEALTH" == *'"trihelix"'* || "$HEALTH" == *'"zig-xdna"'* ]]; then
        echo "[recipe] Already running at http://${candidate}:${PORT} -> ${HEALTH}"
        echo "[recipe] Stop with ./stop.sh or inspect with ./status.sh"
        exit 0
    fi
done

to_win() {
    local p="$1"
    if [[ "$IS_WSL" != "1" || "$p" == "none" ]]; then
        echo "$p"
    elif [[ "$p" =~ ^[A-Za-z]:\\ ]]; then
        echo "$p"
    else
        wslpath -w "$p"
    fi
}

to_unix() {
    local p="$1"
    if [[ "$IS_WSL" == "1" && "$p" =~ ^[A-Za-z]:\\ ]]; then
        wslpath -u "$p"
    else
        echo "$p"
    fi
}

if [[ "$IS_WSL" == "1" ]]; then
    TRIHELIX_RELEASE_URL="${TRIHELIX_RELEASE_URL:-https://github.com/Mikehutu/trihelix/releases/download/v1.0.3/trihelix-win-x64.zip}"
    if [[ -z "${ZIG_XDNA_EXE:-}" ]]; then
        for cand in "${REPO_ROOT}/bin/trihelix.exe" "${REPO_ROOT}/bin/zig-xdna.exe" "${TRIHELIX_HOME:-}/bin/trihelix.exe" "${TRIHELIX_HOME:-}/bin/zig-xdna.exe"; do
            [[ -n "$cand" && -f "$cand" ]] && { ZIG_XDNA_EXE="$cand"; break; }
        done
    fi
else
    TRIHELIX_RELEASE_URL="${TRIHELIX_RELEASE_URL:-https://github.com/Mikehutu/trihelix/releases/download/v1.0.3/trihelix-linux-x64.tar.gz}"
    if [[ -z "${ZIG_XDNA_EXE:-}" ]]; then
        for cand in "${REPO_ROOT}/bin/trihelix" "${TRIHELIX_HOME:-}/bin/trihelix"; do
            [[ -n "$cand" && -x "$cand" ]] && { ZIG_XDNA_EXE="$cand"; break; }
        done
    fi
fi
NEED_BUNDLE=0
[[ -z "${ZIG_XDNA_EXE:-}" ]] && NEED_BUNDLE=1
[[ -z "${ZIG_XDNA_UNIV_B4_DIR:-}" && ! -f "${REPO_ROOT}/kernels/build-univ-b4/universal_int4_b4.xclbin" ]] && NEED_BUNDLE=1

if [[ "$NEED_BUNDLE" == "1" && "$AUTO_DOWNLOAD" == "1" ]]; then
    echo "[recipe] Downloading TriHelix v1.0.3 runtime + XDNA 2 kernels from ${TRIHELIX_RELEASE_URL}..."
    mkdir -p "${REPO_ROOT}/bin" "${REPO_ROOT}/kernels"
    if [[ "$IS_WSL" == "1" ]]; then
        TMP_ZIP="/tmp/trihelix-bundle-$$.zip"
        if [[ -n "${GH_TOKEN:-${GITHUB_TOKEN:-}}" ]]; then
            curl -fL --progress-bar -H "Authorization: Bearer ${GH_TOKEN:-${GITHUB_TOKEN}}" "$TRIHELIX_RELEASE_URL" -o "$TMP_ZIP"
        else
            curl -fL --progress-bar "$TRIHELIX_RELEASE_URL" -o "$TMP_ZIP"
        fi
        if command -v unzip >/dev/null 2>&1; then
            unzip -qo "$TMP_ZIP" -d "${REPO_ROOT}"
        else
            python3 -m zipfile -e "$TMP_ZIP" "${REPO_ROOT}"
        fi
        rm -f "$TMP_ZIP"
        for cand in "${REPO_ROOT}/bin/trihelix.exe" "${REPO_ROOT}/bin/zig-xdna.exe"; do
            [[ -f "$cand" ]] && { ZIG_XDNA_EXE="$cand"; break; }
        done
    else
        TMP_TGZ="/tmp/trihelix-bundle-$$.tar.gz"
        if [[ -n "${GH_TOKEN:-${GITHUB_TOKEN:-}}" ]]; then
            curl -fL --progress-bar -H "Authorization: Bearer ${GH_TOKEN:-${GITHUB_TOKEN}}" "$TRIHELIX_RELEASE_URL" -o "$TMP_TGZ"
        else
            curl -fL --progress-bar "$TRIHELIX_RELEASE_URL" -o "$TMP_TGZ"
        fi
        tar -xzf "$TMP_TGZ" -C "${REPO_ROOT}"
        rm -f "$TMP_TGZ"
        [[ -x "${REPO_ROOT}/bin/trihelix" ]] && ZIG_XDNA_EXE="${REPO_ROOT}/bin/trihelix"
    fi
fi
if [[ -z "${ZIG_XDNA_EXE:-}" ]]; then
    echo "ERROR: Engine binary not found. Set TRIHELIX_BIN or re-run with AUTO_DOWNLOAD=1." >&2
    exit 1
fi
EXE_LINUX="$(to_unix "$ZIG_XDNA_EXE")"

if [[ "$IS_WSL" == "1" ]]; then
    if [[ -z "${HRX_DLL:-}" && -f "${REPO_ROOT}/bin/hrx.dll" ]]; then
        export HRX_DLL="$(to_win "${REPO_ROOT}/bin/hrx.dll")"
    fi
else
    if [[ -z "${HRX_LIB:-}" && -f "${REPO_ROOT}/lib/libhrx.so" ]]; then
        export HRX_LIB="${REPO_ROOT}/lib/libhrx.so"
    fi
fi
if [[ -z "${ZIG_XDNA_UNIV_B4_DIR:-}" && -d "${REPO_ROOT}/kernels/build-univ-b4" ]]; then
    export ZIG_XDNA_UNIV_B4_DIR="$(to_win "${REPO_ROOT}/kernels/build-univ-b4")"
fi
if [[ -z "${ZIG_XDNA_UNIV_B16_DIR:-}" && -d "${REPO_ROOT}/kernels/build-univ-b16" ]]; then
    export ZIG_XDNA_UNIV_B16_DIR="$(to_win "${REPO_ROOT}/kernels/build-univ-b16")"
fi

MODEL_FILE="${QWEN4_MODEL:-${MODEL_DIR}/Qwen4-35B-A3B-v2.xdna}"
MODEL_UNIX="$(to_unix "$MODEL_FILE")"

if [[ ! -f "$MODEL_UNIX" && -n "${QWEN4_GGUF:-}" ]]; then
    GGUF_UNIX="$(to_unix "$QWEN4_GGUF")"
    FORGE_BIN=""
    if [[ "$IS_WSL" == "1" ]]; then
        for fc in "${REPO_ROOT}/bin/trihelix-forge.exe" "${REPO_ROOT}/bin/xdna-forge.exe" "$(dirname "$EXE_LINUX")/trihelix-forge.exe"; do
            [[ -f "$fc" ]] && { FORGE_BIN="$fc"; break; }
        done
    else
        for fc in "${REPO_ROOT}/bin/trihelix-forge" "$(dirname "$EXE_LINUX")/trihelix-forge"; do
            [[ -x "$fc" ]] && { FORGE_BIN="$fc"; break; }
        done
    fi
    if [[ -f "$GGUF_UNIX" && -n "$FORGE_BIN" ]]; then
        mkdir -p "$(dirname "$MODEL_UNIX")"
        echo "[recipe] Auto-forging ${MODEL_UNIX} from ${GGUF_UNIX}..."
        "$FORGE_BIN" quantize "$(to_win "$GGUF_UNIX")" "$(to_win "$MODEL_UNIX")" < /dev/null
    fi
fi

hf_fetch() {
    local repo="$1"
    local remote_path="$2"
    local local_name="$3"
    local dest="${MODEL_DIR}/${local_name}"
    local dl_path="${MODEL_DIR}/${remote_path}"
    local part="${dest}.part"
    local url="https://huggingface.co/${repo}/resolve/main/${remote_path}"
    mkdir -p "$MODEL_DIR"
    echo "[recipe] Downloading ${remote_path} from ${repo} -> ${dest}..."
    if command -v hf >/dev/null 2>&1; then
        if hf download "$repo" "$remote_path" --local-dir "$MODEL_DIR" && [[ -f "$dl_path" ]]; then
            if [[ "$dl_path" != "$dest" ]]; then
                mv -f "$dl_path" "$dest"
                rmdir "$(dirname "$dl_path")" 2>/dev/null || true
            fi
            return 0
        fi
    elif command -v huggingface-cli >/dev/null 2>&1; then
        if huggingface-cli download "$repo" "$remote_path" --local-dir "$MODEL_DIR" && [[ -f "$dl_path" ]]; then
            if [[ "$dl_path" != "$dest" ]]; then
                mv -f "$dl_path" "$dest"
                rmdir "$(dirname "$dl_path")" 2>/dev/null || true
            fi
            return 0
        fi
    elif python3 -c "import huggingface_hub" >/dev/null 2>&1; then
        if python3 - "$repo" "$remote_path" "$MODEL_DIR" <<'PY' && [[ -f "$dl_path" ]]; then
import sys
from huggingface_hub import hf_hub_download
hf_hub_download(repo_id=sys.argv[1], filename=sys.argv[2], local_dir=sys.argv[3])
PY
            if [[ "$dl_path" != "$dest" ]]; then
                mv -f "$dl_path" "$dest"
                rmdir "$(dirname "$dl_path")" 2>/dev/null || true
            fi
            return 0
        fi
    fi
    if [[ -n "${HF_TOKEN:-}" ]]; then
        curl -fL -C - --progress-bar -H "Authorization: Bearer ${HF_TOKEN}" "$url" -o "$part"
    else
        curl -fL -C - --progress-bar "$url" -o "$part"
    fi
    mv -f "$part" "$dest"
}

if [[ ! -f "$MODEL_UNIX" ]]; then
    if [[ "$AUTO_DOWNLOAD" == "1" ]]; then
        hf_fetch "$HF_REPO" "Qwen4-35B-A3B-v2.xdna" "Qwen4-35B-A3B-v2.xdna"
    else
        echo "ERROR: Missing model ${MODEL_UNIX} (set AUTO_DOWNLOAD=1 or QWEN4_MODEL)." >&2
        exit 1
    fi
fi
MODEL_WIN="$(to_win "$MODEL_UNIX")"

if [[ "$DFLASH" == "1" ]]; then
    DFLASH_FILE="${ZIG_XDNA_DFLASH:-${MODEL_DIR}/Qwen4-DFlash2.xdna}"
    DFLASH_UNIX="$(to_unix "$DFLASH_FILE")"
    if [[ ! -f "$DFLASH_UNIX" && "$AUTO_DOWNLOAD" == "1" ]]; then
        hf_fetch "$HF_REPO" "Qwen4-DFlash2.xdna" "Qwen4-DFlash2.xdna"
    fi
    [[ -f "$DFLASH_UNIX" ]] && export ZIG_XDNA_DFLASH="$(to_win "$DFLASH_UNIX")"
else
    unset ZIG_XDNA_DFLASH ZIG_XDNA_DFLASH_XDNA || true
fi

if [[ "$ENGRAM" == "1" ]]; then
    ENGRAM_FILE="${QWEN4_ENGRAM_GGUF:-${MODEL_DIR}/Qwen4-35B-A3B-engram-Q8_0.gguf_file}"
    ENGRAM_UNIX="$(to_unix "$ENGRAM_FILE")"
    if [[ ! -f "$ENGRAM_UNIX" && "$AUTO_DOWNLOAD" == "1" ]]; then
        hf_fetch "$ENGRAM_HF_REPO" "$ENGRAM_HF_FILE" "Qwen4-35B-A3B-engram-Q8_0.gguf_file"
    fi
    ENGRAM_WIN="$(to_win "$ENGRAM_UNIX")"
else
    ENGRAM_WIN="none"
fi

export WSLENV="TRIHELIX_KV_QUANT:TRIHELIX_SPIN_ITERS:HRX_DLL:ZIG_XDNA_THREADS:ZIG_XDNA_DFLASH:ZIG_XDNA_DFLASH_XDNA:ZIG_XDNA_DENSE_Q8:ZIG_XDNA_PIN_MOE:ZIG_XDNA_DFLASH_LM_CHUNKS:ZIG_XDNA_MTP_K:ZIG_XDNA_MTP_LM_CHUNKS:ZIG_XDNA_LM_NPU_CHUNKS:ZIG_XDNA_QKV_MODE:ZIG_XDNA_HC_INT4:ZIG_XDNA_MTP_MOE_NPU:ZIG_XDNA_CTX:ZIG_XDNA_MAX_TOKENS:ZIG_XDNA_THINK:ZIG_XDNA_THINK_AS_CONTENT:ZIG_XDNA_LIVE_LOG:ZIG_XDNA_TEMP:ZIG_XDNA_TOP_P:ZIG_XDNA_MIN_P:ZIG_XDNA_REPEAT_PENALTY:ZIG_XDNA_SUFFIX_DRAFT:ZIG_XDNA_DRAFT_TAIL:ZIG_XDNA_CONC_MTP:ZIG_XDNA_PACK_CACHE:ZIG_XDNA_UNIV_B16_DIR:ZIG_XDNA_PF_NPU_PCT:ZIG_XDNA_PF_OUT_NPU_PCT:ZIG_XDNA_VK_PREFILL:ZIG_XDNA_VK_QKV_PCT:ZIG_XDNA_VK_OUT_PCT:ZIG_XDNA_VK_MOE_PCT:ZIG_XDNA_BATCH_WAIT_MS:ZIG_XDNA_MTP_OVERLAY:ZIG_XDNA_MTP_DENSE_ONLY:ZIG_XDNA_MTP_GATE:ZIG_XDNA_SPEC_ADAPT:ZIG_XDNA_SNAP3:ZIG_XDNA_CACHE_EVICT:ZIG_XDNA_EOS_GUARD:ZIG_XDNA_THINK_ROOM:ZIG_XDNA_VK_DECODE:ZIG_XDNA_GATHER_EARLY"

UNIV_B4_ARG="${ZIG_XDNA_UNIV_B4_DIR:-}"
if [[ -z "$UNIV_B4_ARG" ]]; then
    echo "ERROR: XDNA 2 B4 kernel directory not found. Set TRIHELIX_UNIV_B4_DIR or re-run with AUTO_DOWNLOAD=1." >&2
    exit 1
fi
if [[ "$FG_MODE" == "1" ]]; then
    exec "$EXE_LINUX" serve "$UNIV_B4_ARG" "$MODEL_WIN" "$ENGRAM_WIN" "$PORT" "$HOST"
fi

echo "[recipe] Starting Qwen4-35B-A3B (Strix Halo / TriHelix v1.0.3) on ${HOST}:${PORT} (log: ${LOG_FILE})..."
nohup "$EXE_LINUX" serve "$UNIV_B4_ARG" "$MODEL_WIN" "$ENGRAM_WIN" "$PORT" "$HOST" > "${LOG_FILE}" 2>&1 < /dev/null &
echo $! > "${PID_FILE}"

echo -n "[recipe] Waiting for /health on port ${PORT}"
for _ in $(seq 1 45); do
    for candidate in "127.0.0.1" "$WIN_HOST"; do
        [[ -z "$candidate" ]] && continue
        if HEALTH="$(curl -fsS -m 1 "http://${candidate}:${PORT}/health" 2>/dev/null)" && [[ "$HEALTH" == *'"trihelix"'* || "$HEALTH" == *'"zig-xdna"'* ]]; then
            echo ""
            echo "[recipe] READY at http://${candidate}:${PORT}/v1"
            echo "[recipe] Health : ${HEALTH}"
            echo "[recipe] Logs   : tail -f ${LOG_FILE}"
            echo "[recipe] Stop   : ${REPO_ROOT}/stop.sh"
            exit 0
        fi
    done
    echo -n "."
    sleep 1
done

echo ""
echo "[recipe] Timed out waiting for /health. Last 20 log lines:" >&2
tail -n 20 "${LOG_FILE}" >&2 || true
exit 1
