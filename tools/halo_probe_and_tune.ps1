# Closed-Beta Silicon Probe & Auto-Tuner for AMD Ryzen AI Max+ 395 (Strix Halo · 128 GB)
# Zero Python / SDK / compiler install required!
#
# Usage:
#   Stage 1 (30 seconds, ZERO model download):
#     .\halo_probe_and_tune.ps1
#
#   Stage 2 (Full Qwen4-35B-A3B auto-conversion + thread/split sweep):
#     .\halo_probe_and_tune.ps1 -ModelPath "C:\models\Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf" -EngramPath "C:\models\Qwen4-35B-A3B-engram-Q8_0.gguf_file"

param(
    [string]$ModelPath = "",
    [string]$EngramPath = "none",
    [string]$BinDir = $PSScriptRoot
)

$ErrorActionPreference = "Continue"
$Report = Join-Path $PSScriptRoot ("halo_report_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt")

function Log-Section($title) {
    $line = "`n====================================================================`n  $title`n===================================================================="
    Write-Host $line -ForegroundColor Cyan
    Add-Content -Path $Report -Value $line
}

function Run-Logged($exe, $argList) {
    $cmdStr = "$exe " + ($argList -join " ")
    Write-Host ">> $cmdStr" -ForegroundColor DarkGray
    Add-Content -Path $Report -Value ">> $cmdStr"
    & $exe @argList 2>&1 | Tee-Object -FilePath $Report -Append
}

# Locate binaries (works both inside standalone beta zip and inside repo tools/)
$EngineExe = Join-Path $BinDir "triflow-bench.exe"
if (-not (Test-Path $EngineExe)) { $EngineExe = Join-Path $BinDir "zig-xdna.exe" }
$ForgeExe = Join-Path $BinDir "triflow-forge.exe"
if (-not (Test-Path $ForgeExe)) { $ForgeExe = Join-Path $BinDir "xdna-forge.exe" }

$HrxDll = Join-Path $BinDir "hrx.dll"
if (Test-Path $HrxDll) { $env:HRX_DLL = $HrxDll }

$B4Dir = Join-Path $BinDir "kernels\build-univ-b4"
$B16Dir = Join-Path $BinDir "kernels\build-univ-b16"
if (Test-Path $B16Dir) { $env:ZIG_XDNA_UNIV_B16_DIR = $B16Dir }

Log-Section "0. SYSTEM HARDWARE & WINDOWS ENVIRONMENT"
$cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1)
$ramGb = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
$gpus = (Get-CimInstance Win32_VideoController | ForEach-Object { "$($_.Name) (Driver $($_.DriverVersion))" }) -join " | "
$sysInfo = @(
    "Timestamp : $(Get-Date -Format o)",
    "CPU       : $($cpu.Name) ($($cpu.NumberOfCores) cores / $($cpu.NumberOfLogicalProcessors) threads)",
    "RAM       : $ramGb GB",
    "GPU(s)    : $gpus"
) -join "`n"
Write-Host $sysInfo
Add-Content -Path $Report -Value $sysInfo

Log-Section "1A. XDNA 2 NPU PROBE & LPDDR5X-8000 BANDWIDTH (ZERO MODEL DOWNLOAD)"
Run-Logged $EngineExe @("probe")
if (Test-Path $B4Dir)  { Run-Logged $EngineExe @("bench-b4", $B4Dir) }
if (Test-Path $B16Dir) { Run-Logged $EngineExe @("bench-b16", $B16Dir) }

Log-Section "1B. RADEON 8060S (40-CU RDNA 3.5) VULKAN WMMA & ZERO-COPY PROBE"
Run-Logged $EngineExe @("bench-vk")

if (-not $ModelPath -or -not (Test-Path $ModelPath)) {
    Log-Section "STAGE 1 COMPLETE! (Pass -ModelPath to run Stage 2 Qwen4-35B-A3B Auto-Tuner)"
    Write-Host "`nSaved full report to: $Report" -ForegroundColor Green
    exit 0
}

$RunModel = $ModelPath
if ($ModelPath.ToLower().EndsWith(".gguf") -and (Test-Path $ForgeExe)) {
    $XdnaCandidate = [System.IO.Path]::ChangeExtension($ModelPath, ".xdna")
    if (-not (Test-Path $XdnaCandidate)) {
        Log-Section "2A. CONVERTING GGUF -> NATIVE .XDNA v1 (MSE-CALIBRATED, LOCAL CPU)"
        Run-Logged $ForgeExe @("quantize", $ModelPath, $XdnaCandidate)
        Run-Logged $ForgeExe @("inspect", $XdnaCandidate)
    }
    if (Test-Path $XdnaCandidate) { $RunModel = $XdnaCandidate }
}

$LongPrompt = ("You are a senior systems performance engineer reviewing a pure-Zig inference runtime on an AMD Ryzen AI Max+ 395 (16-core Zen 5 AVX-512 VNNI + 40-CU Radeon 8060S RDNA 3.5 WMMA + 32-core XDNA 2 AIE2P NPU over 256 GB/s LPDDR5X-8000 unified memory). " * 10) + "Write a concise Python helper that parses latency logs and prints median tok/s."
$CodePrompt = "Write a clean, thread-safe Python LRU cache class with get, put, and O(1) eviction."

Log-Section "2B. STRIX HALO AUTO-TUNER SWEEP (THREADS & 2-WAY vs 3-WAY 120W SPLITS)"
$env:ZIG_XDNA_CTX = "4096"
$env:ZIG_XDNA_HC_INT4 = "0"

$Configs = @(
    @{ Name="Strict-0%-GPU (T=24)"; VK="0"; T="24"; VQ="0";  VO="0";  VM="0";  NQ="55"; NO="35" },
    @{ Name="TriEngine-2Way (T=16, VK=88/88/80)"; VK="1"; T="16"; VQ="88"; VO="88"; VM="80"; NQ="0";  NO="0"  },
    @{ Name="TriEngine-2Way (T=24, VK=92/92/85)"; VK="1"; T="24"; VQ="92"; VO="92"; VM="85"; NQ="0";  NO="0"  },
    @{ Name="TriEngine-2Way (T=32, VK=92/92/88)"; VK="1"; T="32"; VQ="92"; VO="92"; VM="88"; NQ="0";  NO="0"  },
    @{ Name="TriEngine-3Way-120W (T=24, VK=80 + NPU=12 + CPU)"; VK="1"; T="24"; VQ="80"; VO="80"; VM="85"; NQ="12"; NO="12" }
)

foreach ($cfg in $Configs) {
    Write-Host "`n--- Testing $($cfg.Name) ---" -ForegroundColor Yellow
    Add-Content -Path $Report -Value "`n--- Testing $($cfg.Name) ---"
    $env:ZIG_XDNA_VK_PREFILL = $cfg.VK
    $env:ZIG_XDNA_THREADS = $cfg.T
    $env:ZIG_XDNA_VK_QKV_PCT = $cfg.VQ
    $env:ZIG_XDNA_VK_OUT_PCT = $cfg.VO
    $env:ZIG_XDNA_VK_MOE_PCT = $cfg.VM
    $env:ZIG_XDNA_PF_NPU_PCT = $cfg.NQ
    $env:ZIG_XDNA_PF_OUT_NPU_PCT = $cfg.NO

    Run-Logged $EngineExe @("run-qwen4-mtp", $B4Dir, $RunModel, $EngramPath, $LongPrompt, "128")
}

Log-Section "2C. SHORT CODING PEAK DECODE CHECK (T=24, 0% GPU DURING DECODE)"
$env:ZIG_XDNA_VK_PREFILL = "1"
$env:ZIG_XDNA_THREADS = "24"
Run-Logged $EngineExe @("run-qwen4-mtp", $B4Dir, $RunModel, $EngramPath, $CodePrompt, "128")

Write-Host "`nALL DONE! Please send back this report file: $Report" -ForegroundColor Green
