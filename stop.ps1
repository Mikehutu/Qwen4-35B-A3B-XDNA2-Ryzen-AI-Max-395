# Cleanly stop trihelix.exe (or legacy zig-xdna.exe) and release all RAM/CPU.

$RepoRoot = $PSScriptRoot
$PidFile = Join-Path $RepoRoot ".serve.pid"

if (Test-Path $PidFile) {
    $srvPid = (Get-Content $PidFile -ErrorAction SilentlyContinue | Select-Object -First 1).Trim()
    if ($srvPid -match '^\d+$') {
        $p = Get-Process -Id ([int]$srvPid) -ErrorAction SilentlyContinue
        if ($p) {
            Stop-Process -Id $p.Id -Force
            Write-Host "[recipe] Stopped $($p.ProcessName).exe (PID: $($p.Id))."
            Remove-Item -Force -ErrorAction SilentlyContinue $PidFile
            exit 0
        }
    }
    Remove-Item -Force -ErrorAction SilentlyContinue $PidFile
}

$procs = Get-Process -Name "trihelix", "zig-xdna" -ErrorAction SilentlyContinue
if ($procs) {
    $procs | Stop-Process -Force
    Write-Host "[recipe] Stopped engine process(es) (PID: $($procs.Id -join ', '))."
} else {
    Write-Host "[recipe] trihelix.exe is not running."
}
