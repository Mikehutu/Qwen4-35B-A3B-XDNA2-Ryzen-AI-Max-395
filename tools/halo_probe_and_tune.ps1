# Silicon Probe & Auto-Tuner for AMD Ryzen AI Max+ 395 (Strix Halo · 128 GB · TriHelix v1.0.0)
# Zero Python / SDK / compiler install required!
#
# Usage:
#   Stage 1 (30 seconds, ZERO model download):
#     .\tools\halo_probe_and_tune.ps1
#
#   Stage 2 (Full Qwen4-35B-A3B TriHelix v1.0.0 auto-conversion + DFlash2 B=8 + thread/split + concurrency sweep):
#     .\tools\halo_probe_and_tune.ps1 -ModelPath "C:\models\Qwen4-35B-A3B-v2.xdna" -DflashPath "C:\models\Qwen4-DFlash2.xdna" -EngramPath "C:\models\Qwen4-35B-A3B-engram-Q8_0.gguf_file"

param(
    [string]$ModelPath = "",
    [string]$DflashPath = "",
    [string]$MtpOverlayPath = "",
    [string]$EngramPath = "none",
    [switch]$Enable3Way = $false,
    [switch]$TestVkDecode = $false,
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

# Locate binaries (works from repo root .\bin\ after .\start.ps1 or standalone $BinDir)
$RepoRoot = Split-Path -Parent $PSScriptRoot
$EngineExe = ""
foreach ($cand in @(
    (Join-Path $RepoRoot "bin\trihelix.exe"),
    (Join-Path $BinDir "trihelix.exe"),
    (Join-Path $BinDir "trihelix-bench.exe"),
    (Join-Path $BinDir "zig-xdna.exe")
)) {
    if (Test-Path $cand) { $EngineExe = $cand; break }
}
$ForgeExe = ""
foreach ($cand in @(
    (Join-Path $RepoRoot "bin\trihelix-forge.exe"),
    (Join-Path $BinDir "trihelix-forge.exe"),
    (Join-Path $BinDir "xdna-forge.exe")
)) {
    if (Test-Path $cand) { $ForgeExe = $cand; break }
}

$HrxDll = Join-Path $RepoRoot "bin\hrx.dll"
if (-not (Test-Path $HrxDll)) { $HrxDll = Join-Path $BinDir "hrx.dll" }
if (Test-Path $HrxDll) { $env:HRX_DLL = $HrxDll }

$B4Dir = Join-Path $RepoRoot "kernels\build-univ-b4"
if (-not (Test-Path $B4Dir)) { $B4Dir = Join-Path $BinDir "kernels\build-univ-b4" }
$B16Dir = Join-Path $RepoRoot "kernels\build-univ-b16"
if (-not (Test-Path $B16Dir)) { $B16Dir = Join-Path $BinDir "kernels\build-univ-b16" }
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
        Log-Section "2A. CONVERTING GGUF -> NATIVE .XDNA v2 (FP8+ DENSE/HEAD + WHT-128 GROUP-32 EXPERTS)"
        Run-Logged $ForgeExe @("quantize", $ModelPath, $XdnaCandidate)
        Run-Logged $ForgeExe @("inspect", $XdnaCandidate)
    }
    if (Test-Path $XdnaCandidate) { $RunModel = $XdnaCandidate }
}

$ModelDir = Split-Path -Parent $RunModel
$AutoDflash = Join-Path $ModelDir "Qwen4-DFlash2.xdna"
if ($DflashPath -and (Test-Path $DflashPath)) {
    if ((Get-Item $DflashPath).PSIsContainer -and (Test-Path $ForgeExe)) {
        if (-not (Test-Path $AutoDflash)) {
            Log-Section "2A-DF. CONVERTING RADIXARK DFLASH2 -> Qwen4-DFlash2.xdna (B=8 NPU DRAFTER)"
            Run-Logged $ForgeExe @("quantize-dflash", $DflashPath, $AutoDflash)
            Run-Logged $ForgeExe @("inspect", $AutoDflash)
        }
        if (Test-Path $AutoDflash) { $env:ZIG_XDNA_DFLASH = $AutoDflash }
    } else {
        $env:ZIG_XDNA_DFLASH = $DflashPath
    }
} elseif (Test-Path $AutoDflash) {
    $env:ZIG_XDNA_DFLASH = $AutoDflash
}

$AutoMtp = Join-Path $ModelDir "Qwen4-MTP-v1.xdna"
if ($MtpOverlayPath -and (Test-Path $MtpOverlayPath)) {
    if ($MtpOverlayPath.ToLower().EndsWith(".hgn") -and (Test-Path $ForgeExe)) {
        if (-not (Test-Path $AutoMtp)) {
            Log-Section "2A-MTP. CONVERTING HGN DRAFTER -> Qwen4-MTP-v1.xdna (8-BIT DUAL-IRON OVERLAY)"
            Run-Logged $ForgeExe @("quantize-hgn-drafter", $MtpOverlayPath, $AutoMtp)
            Run-Logged $ForgeExe @("inspect", $AutoMtp)
        }
        if (Test-Path $AutoMtp) { $env:ZIG_XDNA_MTP_OVERLAY = $AutoMtp }
    } else {
        $env:ZIG_XDNA_MTP_OVERLAY = $MtpOverlayPath
    }
} elseif (Test-Path $AutoMtp) {
    $env:ZIG_XDNA_MTP_OVERLAY = $AutoMtp
}

$env:ZIG_XDNA_DENSE_Q8 = "1"
$env:ZIG_XDNA_PIN_MOE = "1"
$env:ZIG_XDNA_DFLASH_LM_CHUNKS = "4"

$LongPrompt = ("You are a senior systems performance engineer reviewing a pure-Zig inference runtime on an AMD Ryzen AI Max+ 395 (16-core Zen 5 AVX-512 VNNI + 40-CU Radeon 8060S RDNA 3.5 WMMA + 32-core XDNA 2 AIE2P NPU over 256 GB/s LPDDR5X-8000 unified memory). " * 10) + "Write a concise Python helper that parses latency logs and prints median tok/s."
$CodePrompt = "Write a clean, thread-safe Python LRU cache class with get, put, and O(1) eviction."

Log-Section "2B. STRIX HALO AUTO-TUNER SWEEP (THREADS & 2-WAY vs 3-WAY 120W SPLITS)"
$env:ZIG_XDNA_CTX = "4096"
$env:ZIG_XDNA_HC_INT4 = "0"

$Configs = @(
    @{ Name="Strict-0%-GPU (T=24)"; VK="0"; VD="0"; T="24"; VQ="0";  VO="0";  VM="0";  NQ="55"; NO="35" },
    @{ Name="TriEngine-2Way (T=16, VK=88/88/80, 0%-GPU-Decode)"; VK="1"; VD="0"; T="16"; VQ="88"; VO="88"; VM="80"; NQ="0";  NO="0"  },
    @{ Name="TriEngine-2Way (T=24, VK=92/92/85, 0%-GPU-Decode)"; VK="1"; VD="0"; T="24"; VQ="92"; VO="92"; VM="85"; NQ="0";  NO="0"  },
    @{ Name="TriEngine-2Way (T=32, VK=92/92/88, 0%-GPU-Decode)"; VK="1"; VD="0"; T="32"; VQ="92"; VO="92"; VM="88"; NQ="0";  NO="0"  }
)
if ($TestVkDecode) {
    $Configs += @{ Name="Vulkan-Decode-8060S (VK_DECODE=1, T=16)"; VK="1"; VD="1"; T="16"; VQ="92"; VO="92"; VM="85"; NQ="0"; NO="0" }
}
if ($Enable3Way) {
    Write-Host "[WARN] -Enable3Way enabled: simultaneous GPU+NPU prefill can trigger Strix Halo dynamic fclk hangs (ROCm/TheRock#8709)." -ForegroundColor Yellow
    $Configs += @{ Name="TriEngine-3Way-120W (T=24, VK=80 + NPU=12 + CPU)"; VK="1"; VD="0"; T="24"; VQ="80"; VO="80"; VM="85"; NQ="12"; NO="12" }
}

foreach ($cfg in $Configs) {
    Write-Host "`n--- Testing $($cfg.Name) ---" -ForegroundColor Yellow
    Add-Content -Path $Report -Value "`n--- Testing $($cfg.Name) ---"
    $env:ZIG_XDNA_VK_PREFILL = $cfg.VK
    $env:ZIG_XDNA_VK_DECODE = $cfg.VD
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
$env:ZIG_XDNA_VK_DECODE = "0"
$env:ZIG_XDNA_THREADS = "24"
Run-Logged $EngineExe @("run-qwen4-mtp", $B4Dir, $RunModel, $EngramPath, $CodePrompt, "128")

Log-Section "2D. MULTI-CLIENT CONTINUOUS BATCHING SWEEP (c = 1, 2, 4, 8 OVER HTTP)"
$env:ZIG_XDNA_CTX = "16384"
$env:ZIG_XDNA_VK_PREFILL = "1"
$env:ZIG_XDNA_VK_DECODE = "0"
$env:ZIG_XDNA_THREADS = "24"
$env:ZIG_XDNA_VK_QKV_PCT = "92"
$env:ZIG_XDNA_VK_OUT_PCT = "92"
$env:ZIG_XDNA_VK_MOE_PCT = "85"
$env:ZIG_XDNA_PF_NPU_PCT = "0"
$env:ZIG_XDNA_PF_OUT_NPU_PCT = "0"

$BenchPort = "18088"
$BenchUrl = "http://127.0.0.1:$BenchPort"
$ConcPrompts = @(
    "Write a clean, thread-safe Python token-bucket rate limiter class with allow() and refill() methods.",
    "Explain how Raft leader election prevents split-brain writes using randomized election timeouts and term numbers.",
    "Implement an iterative binary search tree in-order traversal in Rust without recursion and explain space complexity.",
    "Explain how compiler SSA form and dominance frontiers simplify dead-code elimination and constant propagation.",
    "Write a SQL query using window functions (ROW_NUMBER and LAG) to detect consecutive status transitions per device.",
    "Explain how TCP BBR estimates bottleneck bandwidth and minimum round-trip propagation time vs CUBIC.",
    "Implement a compact Merkle tree root computation in Python using hashlib.sha256 and explain O(log N) proofs.",
    "Explain how Linux io_uring submission and completion ring buffers eliminate per-I/O system call overhead."
)

$SrvProc = $null
try {
    $SrvLog = Join-Path $PSScriptRoot "halo_serve_tmp.log"
    $SrvErr = Join-Path $PSScriptRoot "halo_serve_err.log"
    $SrvProc = Start-Process -FilePath $EngineExe -ArgumentList @("serve", $B4Dir, $RunModel, $EngramPath, $BenchPort, "127.0.0.1") -RedirectStandardOutput $SrvLog -RedirectStandardError $SrvErr -PassThru -WindowStyle Hidden

    $Ready = $false
    for ($w = 0; $w -lt 60; $w++) {
        Start-Sleep -Seconds 1
        try {
            $h = Invoke-RestMethod -Uri "$BenchUrl/health" -TimeoutSec 2
            if ($h.status -eq "ok") { $Ready = $true; break }
        } catch {}
    }

    if (-not $Ready) {
        $msg = "Server failed to become ready on $BenchUrl within 60s."
        Write-Host $msg -ForegroundColor Red
        Add-Content -Path $Report -Value $msg
    } else {
        # Warmup
        $warmBody = @{ model="qwen4-35b-a3b"; messages=@(@{role="user"; content="Warmup: reply OK."}); temperature=0.0; max_tokens=16; stream=$false } | ConvertTo-Json -Depth 5 -Compress
        $null = Invoke-RestMethod -Method Post -Uri "$BenchUrl/v1/chat/completions" -ContentType "application/json" -Body $warmBody -TimeoutSec 120

        $BaseAgg = 0.0
        foreach ($c in @(1, 2, 4, 8)) {
            $pool = [runspacefactory]::CreateRunspacePool(1, $c)
            $pool.Open()
            $jobs = @()
            $sw = [System.Diagnostics.Stopwatch]::StartNew()

            for ($i = 0; $i -lt $c; $i++) {
                $pText = "[Halo c=$c u=$i] " + $ConcPrompts[$i % $ConcPrompts.Count]
                $ps = [powershell]::Create()
                $ps.RunspacePool = $pool
                [void]$ps.AddScript({
                    param($u, $pt)
                    $body = @{ model="qwen4-35b-a3b"; messages=@(@{role="user"; content=$pt}); temperature=0.0; max_tokens=96; stream=$false } | ConvertTo-Json -Depth 5 -Compress
                    Invoke-RestMethod -Method Post -Uri "$u/v1/chat/completions" -ContentType "application/json" -Body $body -TimeoutSec 300
                }).AddArgument($BenchUrl).AddArgument($pText)
                $jobs += @{ PS=$ps; Handle=$ps.BeginInvoke() }
            }

            Start-Sleep -Milliseconds 600
            $hSw = [System.Diagnostics.Stopwatch]::StartNew()
            $hMid = Invoke-RestMethod -Uri "$BenchUrl/health" -TimeoutSec 5
            $hSw.Stop()

            $totTok = 0
            $sumStreamTps = 0.0
            $maxTtft = 0.0
            foreach ($jb in $jobs) {
                $res = $jb.PS.EndInvoke($jb.Handle)
                $jb.PS.Dispose()
                if ($res -and $res.usage) {
                    $totTok += [int]$res.usage.completion_tokens
                }
                if ($res -and $res.timings) {
                    $sumStreamTps += [double]$res.timings.predicted_per_second
                    if ([double]$res.timings.prompt_ms -gt $maxTtft) { $maxTtft = [double]$res.timings.prompt_ms }
                }
            }
            $sw.Stop()
            $pool.Close()
            $pool.Dispose()

            $wallS = [math]::Max($sw.Elapsed.TotalSeconds, 0.001)
            $aggTps = $totTok / $wallS
            if ($c -eq 1) { $BaseAgg = $aggTps }
            $scale = if ($BaseAgg -gt 0) { $aggTps / $BaseAgg } else { 1.0 }
            $meanUserTps = $sumStreamTps / $c
            $rowStr = ("  c={0} | total_tok={1} | wall={2:N2}s | agg={3:N2} tok/s ({4:N2}x) | per_user={5:N2} tok/s | max_TTFT={6:N0}ms | /health={7:N1}ms (act={8}/q={9})" -f $c, $totTok, $wallS, $aggTps, $scale, $meanUserTps, $maxTtft, $hSw.Elapsed.TotalMilliseconds, $hMid.active_requests, $hMid.queued_requests)
            Write-Host $rowStr -ForegroundColor Green
            Add-Content -Path $Report -Value $rowStr
        }
    }
} finally {
    if ($SrvProc -and -not $SrvProc.HasExited) {
        Stop-Process -Id $SrvProc.Id -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -Path (Join-Path $PSScriptRoot "halo_serve_tmp.log"), (Join-Path $PSScriptRoot "halo_serve_err.log") -Force -ErrorAction SilentlyContinue
}

Write-Host "`nALL DONE! Please send back this report file: $Report" -ForegroundColor Green
