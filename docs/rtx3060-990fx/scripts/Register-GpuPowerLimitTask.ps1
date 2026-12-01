# SPDX-License-Identifier: GPL-2.0-only
<#
.SYNOPSIS
    Create a scheduled task that applies Set-GpuPowerLimit.ps1 at every startup, then run it once.

.DESCRIPTION
    Run once from an elevated PowerShell. The task runs as SYSTEM, one minute
    after startup, so the NVIDIA driver is loaded first.
    Remove it with:  schtasks /Delete /TN <TaskName> /F
    (after the next reboot the card is back to its default limit).

.EXAMPLE
    .\Register-GpuPowerLimitTask.ps1 -BusId 06:00.0 -Watts 270
#>
#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)] [string]$BusId,
    [Parameter(Mandatory)] [double]$Watts,
    [string]$TaskName = 'GpuPowerLimit',
    # Where the task finds the setter. Default: next to this file.
    [string]$ScriptPath = (Join-Path $PSScriptRoot 'Set-GpuPowerLimit.ps1')
)

if (-not (Test-Path $ScriptPath)) { throw "Missing $ScriptPath" }
$ScriptPath = (Resolve-Path $ScriptPath).Path

$action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`" -BusId $BusId -Watts $Watts"
$trigger   = New-ScheduledTaskTrigger -AtStartup
$trigger.Delay = 'PT1M'
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName
Start-Sleep -Seconds 15
Get-ScheduledTask -TaskName $TaskName | Get-ScheduledTaskInfo | Select-Object TaskName, LastRunTime, LastTaskResult, NextRunTime
