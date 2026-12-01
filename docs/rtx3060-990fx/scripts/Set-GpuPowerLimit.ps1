# SPDX-License-Identifier: GPL-2.0-only
<#
.SYNOPSIS
    Set the power limit of one NVIDIA GPU, selected by PCI bus id, with nvidia-smi.

.DESCRIPTION
    Software only: the VBIOS is not touched. The value is clamped to the card's
    own maximum (power.max_limit), so it cannot go past what the VBIOS allows.
    The setting lasts until reboot; Register-GpuPowerLimitTask.ps1 runs this
    script at every startup. Needs administrator rights (the task runs it as SYSTEM).

.EXAMPLE
    .\Set-GpuPowerLimit.ps1 -BusId 06:00.0 -Watts 270
#>
param(
    # PCI bus id as nvidia-smi shows it, short form is enough (for example 06:00.0).
    [Parameter(Mandatory)] [string]$BusId,
    # Wanted limit in watts. Clamped to the card's maximum.
    [Parameter(Mandatory)] [double]$Watts,
    [string]$LogPath = (Join-Path $env:ProgramData 'GpuPowerLimit\power_limit.log')
)

New-Item -ItemType Directory -Force -Path (Split-Path $LogPath) | Out-Null
function Write-Log([string]$m) { "$(Get-Date -Format s) $m" | Add-Content -Path $LogPath -Encoding utf8 }

# At startup the driver may not be ready yet: wait for nvidia-smi to answer.
$smi = Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'
$rows = $null
for ($i = 0; $i -lt 30; $i++) {
    if (Test-Path $smi) {
        $rows = & $smi --query-gpu=index,name,pci.bus_id,power.limit,power.max_limit --format=csv,noheader,nounits 2>$null
        if ($LASTEXITCODE -eq 0 -and $rows) { break }
    }
    Start-Sleep -Seconds 5
}
if (-not $rows) { Write-Log 'nvidia-smi not available: nothing changed'; exit 3 }

$row = $rows | Where-Object { ($_ -split ',\s*')[2] -like "*$BusId" } | Select-Object -First 1
if (-not $row) { Write-Log "no GPU on bus ${BusId}: nothing changed"; exit 2 }

$f      = $row -split ',\s*'
$index  = $f[0]
$max    = [double]$f[4]
$target = [math]::Min($Watts, $max)
Write-Log "before: GPU $index ($($f[1])) bus $($f[2]) limit $($f[3]) W, max $max W -> set $target W"
$result = (& $smi -i $index -pl $target 2>&1) | Out-String
$code   = $LASTEXITCODE
Write-Log $result.Trim()
Write-Log ('after: ' + ((& $smi -i $index --query-gpu=power.limit --format=csv,noheader) | Out-String).Trim())
if ($code -ne 0) { Write-Log "nvidia-smi -pl failed (exit $code); run as administrator"; exit 4 }
