# Cleanly stop zig-xdna.exe and release all RAM/CPU.

$procs = Get-Process -Name "zig-xdna" -ErrorAction SilentlyContinue
if ($procs) {
    $procs | Stop-Process -Force
    Write-Host "[recipe] Stopped zig-xdna.exe (PID: $($procs.Id -join ', '))."
} else {
    Write-Host "[recipe] zig-xdna.exe is not running."
}
