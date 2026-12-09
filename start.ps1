# Start the Qwen4-35B-A3B XDNA 2 NPU OpenAI server for AMD Ryzen AI Max+ 395 (Strix Halo · TriHelix v1.0.0).
# Zero-config: env vars override optional recipe.conf; auto-downloads TriHelix + kernels
# and missing .xdna weights from Hugging Face (no Python required).
# Usage: .\start.ps1 [-Foreground]

param([switch]$Foreground)

$ErrorActionPreference = "Stop"
$RepoRoot = $PSScriptRoot
$ConfFile = Join-Path $RepoRoot "recipe.conf"
$LogFile = Join-Path $RepoRoot ".serve.log"
$ErrFile = Join-Path $RepoRoot ".serve.err.log"
$PidFile = Join-Path $RepoRoot ".serve.pid"

# 1. Load optional recipe.conf ONLY for variables not already set in the caller's environment
if (Test-Path $ConfFile) {
    Get-Content $ConfFile | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#")) {
            $idx = $line.IndexOf("=")
            if ($idx -gt 0) {
                $k = $line.Substring(0, $idx).Trim()
                $v = $line.Substring($idx + 1).Trim().Trim('"').Trim("'")
                if (-not [System.Environment]::GetEnvironmentVariable($k, "Process")) {
                    [System.Environment]::SetEnvironmentVariable($k, $v, "Process")
                }
            }
        }
    }
}

function Get-Cfg($names, $default) {
    foreach ($n in $names) {
        $v = [System.Environment]::GetEnvironmentVariable($n, "Process")
        if ($v) { return $v }
    }
    return $default
}

$HostAddr = Get-Cfg @("HOST", "TRIHELIX_HOST", "ZIG_XDNA_HOST") "0.0.0.0"
$Port = Get-Cfg @("PORT", "TRIHELIX_PORT", "ZIG_XDNA_PORT") "8080"
$ModelDir = Get-Cfg @("MODEL_DIR") (Join-Path $RepoRoot "models\qwen4-35b-a3b")
$HfRepo = Get-Cfg @("HF_REPO") "hutubros-lab/Qwen4-35B-A3B-XDNA2"
$EngramHfRepo = Get-Cfg @("ENGRAM_HF_REPO") "unsloth/Qwen4-35B-A3B-GGUF"
$EngramHfFile = Get-Cfg @("ENGRAM_HF_FILE") "engram/Qwen4-35B-A3B-engram-Q8_0.gguf_file"
$AutoDownload = Get-Cfg @("AUTO_DOWNLOAD") "1"
$ReleaseUrl = Get-Cfg @("TRIHELIX_RELEASE_URL") "https://github.com/Mikehutu/trihelix/releases/download/v1.0.0/trihelix-win-x64.zip"
$UseEngram = Get-Cfg @("ENGRAM") "1"
$UseDflash = Get-Cfg @("DFLASH") "1"

# Strix Halo 128 GB UMA defaults (16c/32t Zen 5 + 40-CU Radeon 8060S + 32c XDNA 2)
$defaults = @{
    "ZIG_XDNA_THREADS" = (Get-Cfg @("THREADS", "TRIHELIX_THREADS", "ZIG_XDNA_THREADS") "24")
    "ZIG_XDNA_DENSE_Q8" = "1"
    "ZIG_XDNA_PIN_MOE" = "1"
    "ZIG_XDNA_DFLASH_LM_CHUNKS" = "4"
    "ZIG_XDNA_MTP_K" = "1"
    "ZIG_XDNA_MTP_LM_CHUNKS" = "8"
    "ZIG_XDNA_LM_NPU_CHUNKS" = "10"
    "ZIG_XDNA_QKV_MODE" = "2"
    "ZIG_XDNA_HC_INT4" = "0"
    "ZIG_XDNA_VK_PREFILL" = (Get-Cfg @("VK_PREFILL", "TRIHELIX_VK_PREFILL", "ZIG_XDNA_VK_PREFILL") "1")
    "ZIG_XDNA_VK_QKV_PCT" = "92"
    "ZIG_XDNA_VK_OUT_PCT" = "92"
    "ZIG_XDNA_VK_MOE_PCT" = "85"
    "ZIG_XDNA_GATHER_EARLY" = (Get-Cfg @("GATHER_EARLY", "TRIHELIX_GATHER_EARLY", "ZIG_XDNA_GATHER_EARLY") "1")
    "ZIG_XDNA_CTX" = (Get-Cfg @("CTX", "TRIHELIX_CTX", "ZIG_XDNA_CTX") "131072")
    "ZIG_XDNA_MAX_TOKENS" = "32768"
    "ZIG_XDNA_THINK" = (Get-Cfg @("THINK", "TRIHELIX_THINK", "ZIG_XDNA_THINK") "0")
    "ZIG_XDNA_THINK_AS_CONTENT" = "1"
    "ZIG_XDNA_LIVE_LOG" = "1"
    "ZIG_XDNA_SUFFIX_DRAFT" = "1"
}
foreach ($kv in $defaults.GetEnumerator()) {
    if (-not [System.Environment]::GetEnvironmentVariable($kv.Key, "Process")) {
        [System.Environment]::SetEnvironmentVariable($kv.Key, $kv.Value, "Process")
    }
}

# 2. Check if already running on this specific PORT
try {
    $resp = Invoke-RestMethod -Uri "http://127.0.0.1:${Port}/health" -TimeoutSec 1
    if ($resp.engine -eq "trihelix" -or $resp.engine -eq "zig-xdna") {
        Write-Host "[recipe] Already running at http://127.0.0.1:${Port} -> $($resp | ConvertTo-Json -Compress)"
        exit 0
    }
} catch {}

# 3. Check Microsoft Visual C++ 2015-2022 Redistributable (required by hrx.dll)
$VcDll = Join-Path $env:SystemRoot "System32\vcruntime140_1.dll"
if (-not (Test-Path $VcDll)) {
    Write-Warning "Missing Microsoft Visual C++ 2015-2022 Redistributable (x64): $VcDll"
    if ((Get-Command winget -ErrorAction SilentlyContinue) -and ($env:AUTO_INSTALL_VCREDIST -eq "1")) {
        Write-Host "[recipe] Installing Microsoft.VCRedist.2015+.x64 via winget..."
        & winget install -e --id Microsoft.VCRedist.2015+.x64 --accept-package-agreements --accept-source-agreements
    } else {
        Write-Error "Install it with: winget install -e --id Microsoft.VCRedist.2015+.x64 (or set AUTO_INSTALL_VCREDIST=1) and re-run .\start.ps1"
        exit 1
    }
}

# 4. Auto-discover or auto-download TriHelix engine binary, hrx.dll, and XDNA 2 kernels
$Exe = Get-Cfg @("TRIHELIX_BIN", "ZIG_XDNA_EXE") ""
if (-not $Exe) {
    $cands = @(
        (Join-Path $RepoRoot "bin\trihelix.exe"),
        (Join-Path $RepoRoot "bin\zig-xdna.exe")
    )
    if ($env:TRIHELIX_HOME) {
        $cands += (Join-Path $env:TRIHELIX_HOME "bin\trihelix.exe")
    }
    foreach ($cand in $cands) {
        if ($cand -and (Test-Path $cand)) { $Exe = $cand; break }
    }
}

$B4Dir = Get-Cfg @("TRIHELIX_UNIV_B4_DIR", "ZIG_XDNA_UNIV_B4_DIR") ""
$LocalB4 = Join-Path $RepoRoot "kernels\build-univ-b4"
if (-not $B4Dir -and (Test-Path (Join-Path $LocalB4 "universal_int4_b4.xclbin"))) {
    $B4Dir = $LocalB4
}

if ((-not $Exe -or -not $B4Dir) -and $AutoDownload -eq "1") {
    Write-Host "[recipe] Downloading TriHelix v1.0.0 runtime + XDNA 2 kernels from $ReleaseUrl..."
    $TmpZip = Join-Path $env:TEMP "trihelix-win-x64-$([guid]::NewGuid().ToString('N')).zip"
    try {
        $ghTok = Get-Cfg @("GH_TOKEN", "GITHUB_TOKEN") ""
        if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
            if ($ghTok) {
                & curl.exe -fL --progress-bar -H "Authorization: Bearer $ghTok" "$ReleaseUrl" -o "$TmpZip"
            } else {
                & curl.exe -fL --progress-bar "$ReleaseUrl" -o "$TmpZip"
            }
            if ($LASTEXITCODE -ne 0) { throw "curl.exe failed with exit code $LASTEXITCODE" }
        } else {
            $headers = @{}
            if ($ghTok) { $headers["Authorization"] = "Bearer $ghTok" }
            Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $ReleaseUrl -OutFile $TmpZip
        }
        Expand-Archive -Path $TmpZip -DestinationPath $RepoRoot -Force
    } finally {
        Remove-Item -Force -ErrorAction SilentlyContinue $TmpZip
    }
    if (-not $Exe -and (Test-Path (Join-Path $RepoRoot "bin\trihelix.exe"))) {
        $Exe = Join-Path $RepoRoot "bin\trihelix.exe"
    }
    if (-not $B4Dir -and (Test-Path (Join-Path $LocalB4 "universal_int4_b4.xclbin"))) {
        $B4Dir = $LocalB4
    }
}

if (-not $Exe) {
    Write-Error "Engine binary not found. Set TRIHELIX_BIN or re-run with AUTO_DOWNLOAD=1."
    exit 1
}

if (-not $env:HRX_DLL -and (Test-Path (Join-Path $RepoRoot "bin\hrx.dll"))) {
    $env:HRX_DLL = Join-Path $RepoRoot "bin\hrx.dll"
}
if ($B4Dir) {
    $env:ZIG_XDNA_UNIV_B4_DIR = $B4Dir
}
$B16Dir = Get-Cfg @("TRIHELIX_UNIV_B16_DIR", "ZIG_XDNA_UNIV_B16_DIR") ""
if (-not $B16Dir -and (Test-Path (Join-Path $RepoRoot "kernels\build-univ-b16\universal_int4_b16.xclbin"))) {
    $B16Dir = Join-Path $RepoRoot "kernels\build-univ-b16"
}
if ($B16Dir) {
    $env:ZIG_XDNA_UNIV_B16_DIR = $B16Dir
}

function Fetch-HfFile($repo, $remotePath, $localName) {
    New-Item -ItemType Directory -Force -Path $ModelDir | Out-Null
    $dest = Join-Path $ModelDir $localName
    $dlPath = Join-Path $ModelDir ($remotePath -replace '/', '\')
    Write-Host "[recipe] Downloading $remotePath from $repo -> $dest..."
    if (Get-Command hf -ErrorAction SilentlyContinue) {
        & hf download $repo $remotePath --local-dir $ModelDir
        if ($LASTEXITCODE -eq 0 -and (Test-Path $dlPath)) {
            if ($dlPath -ne $dest) {
                Move-Item -Force "$dlPath" "$dest"
                $parent = Split-Path $dlPath -Parent
                if ((Test-Path $parent) -and -not (Get-ChildItem -Force $parent)) { Remove-Item -Force $parent }
            }
            return
        }
    } elseif (Get-Command huggingface-cli -ErrorAction SilentlyContinue) {
        & huggingface-cli download $repo $remotePath --local-dir $ModelDir
        if ($LASTEXITCODE -eq 0 -and (Test-Path $dlPath)) {
            if ($dlPath -ne $dest) {
                Move-Item -Force "$dlPath" "$dest"
                $parent = Split-Path $dlPath -Parent
                if ((Test-Path $parent) -and -not (Get-ChildItem -Force $parent)) { Remove-Item -Force $parent }
            }
            return
        }
    }

    $url = "https://huggingface.co/$repo/resolve/main/$remotePath"
    $part = "$dest.part"
    if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
        if ($env:HF_TOKEN) {
            & curl.exe -fL -C - --progress-bar -H "Authorization: Bearer $($env:HF_TOKEN)" "$url" -o "$part"
        } else {
            & curl.exe -fL -C - --progress-bar "$url" -o "$part"
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Error "Failed to download $remotePath from $url (exit $LASTEXITCODE)"
            exit 1
        }
        Move-Item -Force "$part" "$dest"
    } else {
        $headers = @{}
        if ($env:HF_TOKEN) { $headers["Authorization"] = "Bearer $($env:HF_TOKEN)" }
        Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $url -OutFile $part
        Move-Item -Force "$part" "$dest"
    }
}

# 5. Auto-discover, auto-forge, or auto-download models
$ModelFile = Get-Cfg @("QWEN4_MODEL") (Join-Path $ModelDir "Qwen4-35B-A3B-v2.xdna")
if (-not (Test-Path $ModelFile)) {
    if ($env:QWEN4_GGUF -and (Test-Path $env:QWEN4_GGUF)) {
        $ForgeExe = Join-Path (Split-Path $Exe -Parent) "trihelix-forge.exe"
        if (-not (Test-Path $ForgeExe)) { $ForgeExe = Join-Path (Split-Path $Exe -Parent) "xdna-forge.exe" }
        if (Test-Path $ForgeExe) {
            New-Item -ItemType Directory -Force -Path (Split-Path $ModelFile -Parent) | Out-Null
            Write-Host "[recipe] Auto-forging $ModelFile from $($env:QWEN4_GGUF)..."
            & $ForgeExe quantize $env:QWEN4_GGUF $ModelFile
        }
    }
    if (-not (Test-Path $ModelFile)) {
        if ($AutoDownload -eq "1") {
            Write-Host "[recipe] First-time setup: downloading Qwen4-35B-A3B .xdna weights (~21.5 GB, plus ~20.3 GB Engram from upstream)..."
            Fetch-HfFile $HfRepo "Qwen4-35B-A3B-v2.xdna" "Qwen4-35B-A3B-v2.xdna"
        } else {
            Write-Error "Missing model $ModelFile"
            exit 1
        }
    }
}

if ($UseDflash -eq "1") {
    $DflashFile = Get-Cfg @("TRIHELIX_DFLASH", "ZIG_XDNA_DFLASH") (Join-Path $ModelDir "Qwen4-DFlash2.xdna")
    if (-not (Test-Path $DflashFile) -and $AutoDownload -eq "1") { Fetch-HfFile $HfRepo "Qwen4-DFlash2.xdna" "Qwen4-DFlash2.xdna" }
    if (Test-Path $DflashFile) { $env:ZIG_XDNA_DFLASH = $DflashFile }
}

if ($UseEngram -eq "1") {
    $Engram = Get-Cfg @("QWEN4_ENGRAM_GGUF") (Join-Path $ModelDir "Qwen4-35B-A3B-engram-Q8_0.gguf_file")
    if (-not (Test-Path $Engram) -and $AutoDownload -eq "1") { Fetch-HfFile $EngramHfRepo $EngramHfFile "Qwen4-35B-A3B-engram-Q8_0.gguf_file" }
} else {
    $Engram = "none"
}

if (-not $env:ZIG_XDNA_UNIV_B4_DIR) {
    Write-Error "XDNA 2 B4 kernel directory not found. Set TRIHELIX_UNIV_B4_DIR or re-run with AUTO_DOWNLOAD=1."
    exit 1
}
if ($Foreground) {
    & $Exe serve $env:ZIG_XDNA_UNIV_B4_DIR $ModelFile $Engram $Port $HostAddr
    exit $LASTEXITCODE
}

Write-Host "[recipe] Starting Qwen4-35B-A3B (Strix Halo / TriHelix v1.0.0) on ${HostAddr}:${Port} (log: $LogFile)..."
$proc = Start-Process -FilePath $Exe `
    -ArgumentList "serve", "`"$($env:ZIG_XDNA_UNIV_B4_DIR)`"", "`"$ModelFile`"", "`"$Engram`"", $Port, $HostAddr `
    -WindowStyle Hidden `
    -PassThru `
    -RedirectStandardOutput $LogFile `
    -RedirectStandardError $ErrFile
$proc.Id | Out-File -FilePath $PidFile -Encoding ascii

for ($i = 0; $i -lt 45; $i++) {
    try {
        $resp = Invoke-RestMethod -Uri "http://127.0.0.1:${Port}/health" -TimeoutSec 1
        Write-Host "[recipe] READY at http://127.0.0.1:${Port}/v1 -> $($resp | ConvertTo-Json -Compress)"
        Write-Host "[recipe] Stop anytime with: .\stop.ps1"
        exit 0
    } catch {
        Start-Sleep -Seconds 1
    }
}

Write-Error "[recipe] Timed out waiting for /health on port ${Port}. Check $LogFile"
exit 1
