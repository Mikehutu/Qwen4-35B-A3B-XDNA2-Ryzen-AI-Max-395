#!/usr/bin/env bash
# Check status, health endpoint, and recent logs for the Qwen4-35B-A3B XDNA 2 recipe.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_FILE="${REPO_ROOT}/recipe.conf"
LOG_FILE="${REPO_ROOT}/.serve.log"
PORT="8080"

if [[ -f "$CONF_FILE" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        [[ "$line" =~ ^(PORT|TRIHELIX_PORT|ZIG_XDNA_PORT)= ]] && PORT="${line#*=}"
    done < "$CONF_FILE"
fi

WIN_HOST=""
if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
    WIN_HOST="$(ip route show default 2>/dev/null | awk '{print $3; exit}' || true)"
fi
FOUND=0
for candidate in "127.0.0.1" "$WIN_HOST"; do
    [[ -z "$candidate" ]] && continue
    if HEALTH="$(curl -fsS -m 2 "http://${candidate}:${PORT}/health" 2>/dev/null)" && [[ "$HEALTH" == *'"trihelix"'* || "$HEALTH" == *'"zig-xdna"'* ]]; then
        echo "[recipe] RUNNING at http://${candidate}:${PORT}/v1"
        echo "[recipe] Health  : ${HEALTH}"
        FOUND=1
        break
    fi
done

if [[ "$FOUND" -eq 0 ]]; then
    echo "[recipe] STOPPED (no /health response on port ${PORT})"
fi

if [[ -f "$LOG_FILE" ]]; then
    echo "--- Recent log (${LOG_FILE}) ---"
    tail -n 15 "$LOG_FILE"
fi
