# SPDX-License-Identifier: GPL-2.0-only
# Compile-only test: TU_CONFIG must stay append-only (see tests/ConfigLayout.c).
# Usage: powershell -ExecutionPolicy Bypass -File tests\Test-ConfigLayout.ps1
[CmdletBinding()]
param(
    [string]$Edk2Path = $env:EDK2_PATH
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$pkgInclude = Join-Path $repo 'GpuUnlockPkg\Include'

if (-not $Edk2Path) {
    foreach ($candidate in @(
            (Join-Path $repo 'edk2'),
            (Join-Path (Split-Path -Parent $repo) 'edk2'),
            'E:\NVIDIA-UNLOCK-TOOLS\edk2'
        )) {
        if (Test-Path (Join-Path $candidate 'MdePkg\Include\Uefi.h')) {
            $Edk2Path = $candidate
            break
        }
    }
}
if (-not $Edk2Path -or -not (Test-Path (Join-Path $Edk2Path 'MdePkg\Include\Uefi.h'))) {
    throw 'EDK2 not found. Pass -Edk2Path or set EDK2_PATH.'
}

$roots = @($repo, (Split-Path -Parent $repo), (Split-Path -Parent (Split-Path -Parent $repo)))
$clang = $null
foreach ($root in ($roots | Select-Object -Unique)) {
    $candidate = Get-ChildItem (Join-Path $root 'llvm-*\bin\clang-cl.exe') -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($candidate) { $clang = $candidate; break }
}
if (-not $clang) {
    $cmd = Get-Command clang-cl.exe -ErrorAction SilentlyContinue
    if ($cmd) { $clang = Get-Item $cmd.Source }
}
if (-not $clang) {
    throw 'clang-cl.exe not found (looked in ..\llvm-*\bin and PATH).'
}

$outDir = Join-Path $env:TEMP 'gpu-unlock-config-layout'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$obj = Join-Path $outDir ('ConfigLayout-{0}.obj' -f [guid]::NewGuid().ToString('N'))

& $clang.FullName /nologo /c /TC /WX /DTU_BUILD_ARCH_AMPERE /I "$Edk2Path\MdePkg\Include" /I "$Edk2Path\MdePkg\Include\X64" /I $pkgInclude /Fo"$obj" (Join-Path $PSScriptRoot 'ConfigLayout.c')
if ($LASTEXITCODE -ne 0) {
    Write-Host 'FAIL: TU_CONFIG layout test (a field was moved/inserted, or a stale ABI would be possible).' -ForegroundColor Red
    exit 1
}
Write-Host 'PASS: TU_CONFIG is append-only; BootTimeoutSec is after Targets.' -ForegroundColor Green
exit 0
