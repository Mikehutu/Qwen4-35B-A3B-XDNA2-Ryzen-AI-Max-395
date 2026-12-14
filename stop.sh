#!/usr/bin/env bash
# Cleanly stop trihelix (Linux) or trihelix.exe (WSL2/Windows) and release all RAM/CPU (0% residual usage).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PID_FILE="${REPO_ROOT}/.serve.pid"

if [[ -f "$PID_FILE" ]]; then
    PID="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
        kill "$PID" 2>/dev/null || true
        echo "[recipe] Stopped trihelix (PID ${PID})."
    fi
    rm -f "$PID_FILE"
fi

if command -v taskkill.exe >/dev/null 2>&1; then
    for exe in trihelix.exe zig-xdna.exe; do
        if tasklist.exe /FI "IMAGENAME eq ${exe}" 2>/dev/null | grep -qi "${exe}"; then
            taskkill.exe /F /IM "${exe}" </dev/null >/dev/null 2>&1 || true
            echo "[recipe] Stopped ${exe}."
            exit 0
        fi
    done
    echo "[recipe] trihelix.exe is not running."
fi
