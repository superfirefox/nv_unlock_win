# SPDX-License-Identifier: GPL-2.0-only
<#
.SYNOPSIS
    Restart a PCI device with pnputil and log the state before and after.

.DESCRIPTION
    Generic helper for GPU-unlock testing. It finds the first present device
    whose instance ID starts with -PciId (or uses -InstanceId), restarts it
    with `pnputil /restart-device`, waits, and logs the status plus the
    nvidia-smi summary. Run it from an elevated PowerShell. It does not
    delete files, change drivers, or write to the EFI system partition.

.PARAMETER PciId
    PCI instance ID prefix. The default is the RTX 3060 12 GB LHR
    (10DE:2504). Change it for another card.

.PARAMETER InstanceId
    Exact device instance ID. Overrides -PciId.

.PARAMETER LogPath
    Log file. Default: gpu_restart_<timestamp>.log next to this script.

.PARAMETER WaitSeconds
    Seconds to wait after the restart before reading the state again.

.EXAMPLE
    .\gpu_restart.ps1

.EXAMPLE
    .\gpu_restart.ps1 -PciId 'PCI\VEN_10DE&DEV_2504' -WaitSeconds 20

.NOTES
    A device restart is not an unlock. It only power-cycles the PCI function
    so the driver binds again; use it when the GPU is stuck after a test.
#>
[CmdletBinding()]
param(
    [string]$PciId = 'PCI\VEN_10DE&DEV_2504',
    [string]$InstanceId,
    [string]$LogPath = (Join-Path $PSScriptRoot ("gpu_restart_{0}.log" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))),
    [int]$WaitSeconds = 15
)

$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script from an elevated PowerShell.'
}

function Write-Log([string]$Message) {
    $line = '{0} {1}' -f (Get-Date -Format 's'), $Message
    $line | Add-Content -LiteralPath $LogPath -Encoding utf8
    Write-Host $line
}

if ($InstanceId) {
    $device = Get-PnpDevice -InstanceId $InstanceId -ErrorAction SilentlyContinue
} else {
    $device = Get-PnpDevice -PresentOnly |
        Where-Object { $_.InstanceId -like "$PciId*" } |
        Select-Object -First 1
}

if (-not $device) {
    Write-Host "Device not found (PciId=$PciId, InstanceId=$InstanceId)."
    exit 2
}

Write-Log ("before: {0} status={1} problem={2} id={3}" -f $device.FriendlyName, $device.Status, $device.Problem, $device.InstanceId)

try {
    $restart = & pnputil /restart-device "$($device.InstanceId)" 2>&1 | Out-String
    Write-Log ("pnputil: {0}" -f $restart.Trim())
} catch {
    Write-Log ("pnputil failed: {0}" -f $_.Exception.Message)
}

Start-Sleep -Seconds $WaitSeconds

$after = Get-PnpDevice -InstanceId $device.InstanceId -ErrorAction SilentlyContinue
if ($after) {
    Write-Log ("after: status={0} problem={1}" -f $after.Status, $after.Problem)
} else {
    Write-Log 'after: device not present'
}

try {
    $smi = & nvidia-smi --query-gpu=name,temperature.gpu,power.draw,pstate --format=csv,noheader 2>&1 | Out-String
    Write-Log ("nvidia-smi: {0}" -f $smi.Trim())
} catch {
    Write-Log ("nvidia-smi not available: {0}" -f $_.Exception.Message)
}
