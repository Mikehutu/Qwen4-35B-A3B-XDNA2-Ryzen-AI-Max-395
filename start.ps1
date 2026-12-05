# Start the Qwen4-35B-A3B XDNA 2 NPU serving recipe in the background on Windows PowerShell.
# Stop cleanly anytime with .\stop.ps1

$ErrorActionPreference = "Stop"
$RepoRoot = $PSScriptRoot
$ConfFile = Join-Path $RepoRoot "recipe.conf"
$LogFile = Join-Path $RepoRoot ".serve.log"
$ErrFile = Join-Path $RepoRoot ".serve.err.log"

if (-not (Test-Path $ConfFile)) {
    Write-Error "Missing $ConfFile — copy recipe.conf.example to recipe.conf and set your local paths."
    exit 1
}

$existing = Get-Process -Name "zig-xdna" -ErrorAction SilentlyContinue
if ($existing) {
    Write-Host "[recipe] zig-xdna.exe already running (PID: $($existing.Id -join ', ')). Use .\stop.ps1 to stop it."
    exit 0
}

Get-Content $ConfFile | ForEach-Object {
    $line = $_.Trim()
    if ($line -and -not $line.StartsWith("#")) {
        $idx = $line.IndexOf("=")
        if ($idx -gt 0) {
            $k = $line.Substring(0, $idx).Trim()
            $v = $line.Substring($idx + 1).Trim().Trim('"').Trim("'")
            [System.Environment]::SetEnvironmentVariable($k, $v, "Process")
        }
    }
}

$Exe = $env:ZIG_XDNA_EXE
$ModelFile = if ($env:QWEN4_MODEL) { $env:QWEN4_MODEL } else { $env:QWEN4_GGUF }
$Engram = if ($env:QWEN4_ENGRAM_GGUF) { $env:QWEN4_ENGRAM_GGUF } else { "none" }
$Port = if ($env:ZIG_XDNA_PORT) { $env:ZIG_XDNA_PORT } else { "8080" }
$HostAddr = if ($env:ZIG_XDNA_HOST) { $env:ZIG_XDNA_HOST } else { "0.0.0.0" }

Write-Host "[recipe] Starting Qwen4-35B-A3B (.xdna / XDNA 2 NPU) recipe (log: $LogFile)..."
Start-Process -FilePath $Exe `
    -ArgumentList "serve", "`"$($env:ZIG_XDNA_UNIV_B4_DIR)`"", "`"$ModelFile`"", "`"$Engram`"", $Port, $HostAddr `
    -WindowStyle Hidden `
    -RedirectStandardOutput $LogFile `
    -RedirectStandardError $ErrFile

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
