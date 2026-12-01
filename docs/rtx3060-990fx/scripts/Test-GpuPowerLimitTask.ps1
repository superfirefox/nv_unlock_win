# SPDX-License-Identifier: GPL-2.0-only
<#
.SYNOPSIS
    Check that the power-limit task exists, ran, and that the card has the wanted limit.

.DESCRIPTION
    Run from an elevated PowerShell: a normal user cannot see tasks that run as
    SYSTEM. Prints the task definition, its last result (0 = success), the
    current limits from nvidia-smi and the last lines of the log.
    Optionally writes the same report to -OutFile.

.EXAMPLE
    .\Test-GpuPowerLimitTask.ps1
#>
#Requires -RunAsAdministrator
param(
    [string]$TaskName = 'GpuPowerLimit',
    [string]$LogPath = (Join-Path $env:ProgramData 'GpuPowerLimit\power_limit.log'),
    [string]$OutFile
)

$report = & {
    "=== $(Get-Date -Format s) task $TaskName ==="
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    if (-not $task) {
        "NOT FOUND: the task is not registered."
    } else {
        $info = $task | Get-ScheduledTaskInfo
        "State          : $($task.State)"
        "Runs as        : $($task.Principal.UserId) ($($task.Principal.RunLevel))"
        "Trigger        : $(($task.Triggers | ForEach-Object { $_.CimClass.CimClassName + ' delay ' + $_.Delay }) -join '; ')"
        "Command        : $($task.Actions.Execute) $($task.Actions.Arguments)"
        "Last run       : $($info.LastRunTime)"
        "Last result    : $($info.LastTaskResult)  (0 = success)"
        "Last boot      : $((Get-CimInstance Win32_OperatingSystem).LastBootUpTime)"
    }
    "=== nvidia-smi ==="
    & (Join-Path $env:SystemRoot 'System32\nvidia-smi.exe') --query-gpu=index,name,pci.bus_id,power.limit,power.default_limit,power.max_limit --format=csv
    "=== log (last 6 lines) ==="
    if (Test-Path $LogPath) { Get-Content $LogPath -Tail 6 } else { "no log at $LogPath" }
}
$report
if ($OutFile) { $report | Set-Content -Path $OutFile -Encoding utf8 }
