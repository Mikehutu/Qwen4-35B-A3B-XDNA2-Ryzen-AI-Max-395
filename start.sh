#!/usr/bin/env bash
# Start the Qwen4-35B-A3B XDNA 2 NPU serving recipe in the background (WSL2 -> Windows zig-xdna.exe).
# Stop cleanly anytime with ./stop.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_FILE="${REPO_ROOT}/recipe.conf"
LOG_FILE="${REPO_ROOT}/.serve.log"
PID_FILE="${REPO_ROOT}/.serve.pid"

if [[ ! -f "$CONF_FILE" ]]; then
    echo "Missing ${CONF_FILE} — copy recipe.conf.example to recipe.conf and set your local paths." >&2
    exit 1
fi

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

PORT="${ZIG_XDNA_PORT:-8080}"
HOST="${ZIG_XDNA_HOST:-0.0.0.0}"
MODEL_FILE="${QWEN4_MODEL:-${QWEN4_GGUF:-}}"
ENGRAM="${QWEN4_ENGRAM_GGUF:-none}"

WIN_HOST="$(ip route show default | awk '{print $3; exit}')"
for candidate in "127.0.0.1" "$WIN_HOST"; do
    [[ -z "$candidate" ]] && continue
    if HEALTH="$(curl -fsS -m 1 "http://${candidate}:${PORT}/health" 2>/dev/null)" && [[ "$HEALTH" == *'"zig-xdna"'* ]]; then
        echo "[recipe] Already running at http://${candidate}:${PORT} -> ${HEALTH}"
        echo "[recipe] Stop with ./stop.sh or inspect with ./status.sh"
        exit 0
    fi
done

if [[ "$ZIG_XDNA_EXE" =~ ^[A-Za-z]:\\ ]]; then
    EXE_LINUX="$(wslpath -u "$ZIG_XDNA_EXE")"
else
    EXE_LINUX="$ZIG_XDNA_EXE"
fi

export WSLENV="HRX_DLL:ZIG_XDNA_THREADS:ZIG_XDNA_DFLASH:ZIG_XDNA_DENSE_Q8:ZIG_XDNA_PIN_MOE:ZIG_XDNA_DFLASH_LM_CHUNKS:ZIG_XDNA_MTP_K:ZIG_XDNA_MTP_LM_CHUNKS:ZIG_XDNA_LM_NPU_CHUNKS:ZIG_XDNA_QKV_MODE:ZIG_XDNA_HC_INT4:ZIG_XDNA_MTP_MOE_NPU:ZIG_XDNA_CTX:ZIG_XDNA_MAX_TOKENS:ZIG_XDNA_THINK:ZIG_XDNA_THINK_AS_CONTENT:ZIG_XDNA_LIVE_LOG:ZIG_XDNA_TEMP:ZIG_XDNA_TOP_P:ZIG_XDNA_MIN_P:ZIG_XDNA_REPEAT_PENALTY:ZIG_XDNA_SUFFIX_DRAFT:ZIG_XDNA_DRAFT_TAIL:ZIG_XDNA_CONC_MTP:ZIG_XDNA_PACK_CACHE:ZIG_XDNA_UNIV_B16_DIR:ZIG_XDNA_PF_NPU_PCT:ZIG_XDNA_PF_OUT_NPU_PCT:ZIG_XDNA_VK_PREFILL:ZIG_XDNA_VK_QKV_PCT:ZIG_XDNA_VK_OUT_PCT:ZIG_XDNA_VK_MOE_PCT:ZIG_XDNA_BATCH_WAIT_MS:ZIG_XDNA_MTP_OVERLAY:ZIG_XDNA_MTP_DENSE_ONLY:ZIG_XDNA_MTP_GATE:ZIG_XDNA_SPEC_ADAPT:ZIG_XDNA_SNAP3:ZIG_XDNA_CACHE_EVICT:ZIG_XDNA_EOS_GUARD:ZIG_XDNA_THINK_ROOM:ZIG_XDNA_VK_DECODE:ZIG_XDNA_GATHER_EARLY"

echo "[recipe] Starting Qwen4-35B-A3B (.xdna / XDNA 2 NPU) recipe (log: ${LOG_FILE})..."
nohup "$EXE_LINUX" serve "$ZIG_XDNA_UNIV_B4_DIR" "$MODEL_FILE" "$ENGRAM" "$PORT" "$HOST" > "${LOG_FILE}" 2>&1 < /dev/null &
echo $! > "${PID_FILE}"

echo -n "[recipe] Waiting for /health on port ${PORT}"
for _ in $(seq 1 45); do
    for candidate in "127.0.0.1" "$WIN_HOST"; do
        [[ -z "$candidate" ]] && continue
        if HEALTH="$(curl -fsS -m 1 "http://${candidate}:${PORT}/health" 2>/dev/null)" && [[ "$HEALTH" == *'"zig-xdna"'* ]]; then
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
