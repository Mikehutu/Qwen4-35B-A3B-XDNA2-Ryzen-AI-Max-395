#!/usr/bin/env bash
# Cleanly stop zig-xdna.exe and release all RAM/CPU (0% residual usage).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PID_FILE="${REPO_ROOT}/.serve.pid"

if [[ -f "$PID_FILE" ]]; then
    PID="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
        kill "$PID" 2>/dev/null || true
    fi
    rm -f "$PID_FILE"
fi

if command -v taskkill.exe >/dev/null 2>&1; then
    if tasklist.exe /FI "IMAGENAME eq zig-xdna.exe" 2>/dev/null | grep -qi "zig-xdna.exe"; then
        taskkill.exe /F /IM zig-xdna.exe </dev/null >/dev/null 2>&1 || true
        echo "[recipe] Stopped zig-xdna.exe."
    else
        echo "[recipe] zig-xdna.exe is not running."
    fi
fi
