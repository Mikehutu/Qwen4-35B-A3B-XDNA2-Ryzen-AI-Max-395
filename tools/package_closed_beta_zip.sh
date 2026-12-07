#!/usr/bin/env bash
# Package a symbol-stripped, zero-source-code Closed-Beta `.zip` (~8 MB) for a Strix Halo tester.
# Contains ONLY stripped Windows `.exe` binaries, compiled `.xclbin`/`txn_*.bin` bitstreams, `hrx.dll`, and `halo_probe_and_tune.ps1`.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONF_FILE="${1:-${REPO_ROOT}/recipe.conf}"

if [[ -f "$CONF_FILE" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
        k="${line%%=*}" ; v="${line#*=}"
        [[ -n "$k" ]] && export "${k}=${v}"
    done < "$CONF_FILE"
fi

: "${ZIG_XDNA_EXE:?Set ZIG_XDNA_EXE (Windows or WSL path to stripped zig-xdna.exe)}"
: "${XD_FORGE_EXE:?Set XD_FORGE_EXE (Windows or WSL path to stripped xdna-forge.exe)}"
: "${HRX_DLL:?Set HRX_DLL (Windows or WSL path to hrx.dll)}"
: "${ZIG_XDNA_UNIV_B4_DIR:?Set ZIG_XDNA_UNIV_B4_DIR}"
: "${ZIG_XDNA_UNIV_B16_DIR:?Set ZIG_XDNA_UNIV_B16_DIR}"

to_u() {
    if [[ "$1" =~ ^[A-Za-z]:\\ ]]; then wslpath -u "$1"; else echo "$1"; fi
}

STAGE="${REPO_ROOT}/dist/trihelix-halo-beta"
ZIP_OUT="${REPO_ROOT}/dist/trihelix-halo-beta.zip"
rm -rf "$STAGE" "$ZIP_OUT"
mkdir -p "${STAGE}/kernels/build-univ-b4" "${STAGE}/kernels/build-univ-b16"

cp "$(to_u "$ZIG_XDNA_EXE")"  "${STAGE}/trihelix-bench.exe"
cp "$(to_u "$XD_FORGE_EXE")"  "${STAGE}/trihelix-forge.exe"
cp "$(to_u "$HRX_DLL")"       "${STAGE}/hrx.dll"

B4_U="$(to_u "$ZIG_XDNA_UNIV_B4_DIR")"
B16_U="$(to_u "$ZIG_XDNA_UNIV_B16_DIR")"
cp "${B4_U}/universal_int4_b4.xclbin" "${B4_U}"/txn_b4_*.bin "${STAGE}/kernels/build-univ-b4/"
cp "${B16_U}/universal_int4_b16.xclbin" "${B16_U}"/txn_b16_*.bin "${STAGE}/kernels/build-univ-b16/"
cp "${REPO_ROOT}/tools/halo_probe_and_tune.ps1" "${STAGE}/halo_probe_and_tune.ps1"
cp "${REPO_ROOT}/tools/eval_quality.py"         "${STAGE}/eval_quality.py"

python3 - "$STAGE" "$ZIP_OUT" <<'PY'
import os, sys, zipfile
stage, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
    for root, _, files in os.walk(stage):
        for f in sorted(files):
            full = os.path.join(root, f)
            zf.write(full, os.path.relpath(full, os.path.dirname(stage)))
print(f"Created {out} ({os.path.getsize(out) / (1024*1024):.2f} MB) — ZERO source files included!")
PY
