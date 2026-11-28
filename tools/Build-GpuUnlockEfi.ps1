# SPDX-License-Identifier: GPL-2.0-only
# Prepare (tools + layout + EDK2 package link) then build UnlockLoader-<Arch>.efi.
[CmdletBinding()]
param(
    [string]$Edk2Path = $env:EDK2_PATH,
    [string]$NasmPrefix = $env:NASM_PREFIX,
    [ValidateSet('DEBUG', 'RELEASE')]
    [string]$Target = 'DEBUG',
    [string]$ToolChain = 'VS2022',
    [ValidateSet('Turing', 'Ampere', 'Ada')]
    [string]$Arch = 'Turing',
    [switch]$SkipPrepare,
    [switch]$ForceFullRebuild,
    [switch]$FetchEdk2,
    [switch]$FetchNasm
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Lib.ps1')

$ArchInfo = Resolve-GpuUnlockArch -Arch $Arch
Write-Host "Building $($ArchInfo.Name) only (GPU_UNLOCK_ARCH=$($ArchInfo.Define))"

if (-not $SkipPrepare) {
    $prep = Join-Path $PSScriptRoot 'Prepare-GpuUnlock.ps1'
    $prepArgs = @{ Arch = $ArchInfo.Name }
    if ($Edk2Path) { $prepArgs.Edk2Path = $Edk2Path }
    if ($NasmPrefix) { $prepArgs.NasmPrefix = $NasmPrefix }
    if ($FetchEdk2) { $prepArgs.FetchEdk2 = $true }
    if ($FetchNasm) { $prepArgs.FetchNasm = $true }
    & $prep @prepArgs
}

$Edk2Path = Resolve-Edk2Path -Hint $Edk2Path
if (-not $Edk2Path) {
    throw 'EDK2 not found after prepare. Pass -Edk2Path or -FetchEdk2.'
}
$NasmExe = Find-NasmExe -Hint $NasmPrefix
if (-not $NasmExe) {
    throw 'nasm.exe not found after prepare. Pass -NasmPrefix or -FetchNasm.'
}
$NasmPrefixResolved = Get-NasmPrefix $NasmExe
$Python = Find-Python
if (-not $Python) {
    throw 'Python 3 not found after prepare.'
}

Install-Edk2PackageLink -Edk2Path $Edk2Path

# EDK2 in this tree does not track header dependencies: the generated module
# `dependency` file stays empty, so changing TuConfig.h can leave an old .obj
# linked in (that is how skip_flr=0 was read as skip_flr=1 from the Verbose
# byte). When any package input changes, touch the inputs so make recompiles
# every object. No files are deleted.
$PkgDir = Join-Path $script:RepoUefi 'GpuUnlockPkg'
$InputFiles = @(
    Get-ChildItem -Path $PkgDir -Recurse -File -ErrorAction Stop |
        Where-Object { $_.Extension -in '.c', '.h', '.inf', '.dec', '.dsc' } |
        Sort-Object FullName
)
$InputBuilder = New-Object System.Text.StringBuilder
foreach ($file in $InputFiles) {
    $rel = $file.FullName.Substring($PkgDir.Length).Replace('\', '/')
    $stream = [System.IO.File]::OpenRead($file.FullName)
    try {
        $fileHash = [System.Security.Cryptography.SHA256]::Create().ComputeHash($stream)
    } finally {
        $stream.Dispose()
    }
    $fileHex = -join ($fileHash | ForEach-Object { $_.ToString('x2') })
    [void]$InputBuilder.Append($rel).Append(':').Append($fileHex).Append("`n")
}
$sha256 = [System.Security.Cryptography.SHA256]::Create()
$InputHash = -join ($sha256.ComputeHash(
        [System.Text.Encoding]::UTF8.GetBytes($InputBuilder.ToString())) |
        ForEach-Object { $_.ToString('x2') })
$StampDir = Join-Path $script:RepoUefi 'build'
$StampPath = Join-Path $StampDir '.inputs.sha256'
$OldHash = if (Test-Path -LiteralPath $StampPath) { (Get-Content -LiteralPath $StampPath -Raw).Trim() } else { '' }
$FullRebuild = ($ForceFullRebuild -or ($OldHash -ne $InputHash))
if ($FullRebuild) {
    Write-Host 'Package inputs changed (or first build): forcing a full recompile.'
    $now = Get-Date
    foreach ($file in $InputFiles) {
        $file.LastWriteTime = $now
    }
}

$EdkToolsBin = Get-EdkToolsBin -Edk2Path $Edk2Path
if (-not $EdkToolsBin) {
    throw "BaseTools Bin Win32 is missing GenFw.exe under $Edk2Path\BaseTools\Bin\Win32. Build BaseTools once: from an x86 Native Tools prompt run edksetup.bat Rebuild. A missing submodule is a separate failure."
}

$pythonCmd = $Python.Command
if ($pythonCmd -ne 'py -3' -and $pythonCmd -match '\s' -and $pythonCmd -notmatch '^".*"$') {
    $pythonCmd = '"' + $pythonCmd + '"'
}
# Pre-set EDK_TOOLS_BIN. edk2 toolsetup.bat sets it inside a parenthesized
# block and then tests %EDK_TOOLS_BIN% without delayed expansion, so an unset
# variable prints "Cannot find BaseTools Bin Win32" even when the directory exists.
$BuildScript = @"
@echo off
set "NASM_PREFIX=$NasmPrefixResolved"
set "EDK_TOOLS_BIN=$EdkToolsBin"
set PATH=%NASM_PREFIX%;%EDK_TOOLS_BIN%;%PATH%
set PYTHON_COMMAND=$pythonCmd
call edksetup.bat $ToolChain
if errorlevel 1 call edksetup.bat
set PACKAGES_PATH=$Edk2Path
where nasm
where GenFw
build -a X64 -t $ToolChain -b $Target -p GpuUnlockPkg\GpuUnlockPkg.dsc -D GPU_UNLOCK_ARCH=$($ArchInfo.Define)
"@
$CmdPath = Join-Path $env:TEMP 'gpu-unlock-edk2-build.cmd'
Set-Content -Path $CmdPath -Value $BuildScript -Encoding ASCII

Write-Host "NASM_PREFIX=$NasmPrefixResolved"
Write-Host "EDK_TOOLS_BIN=$EdkToolsBin"
Push-Location $Edk2Path
try {
    $env:NASM_PREFIX = $NasmPrefixResolved
    $env:EDK_TOOLS_BIN = $EdkToolsBin
    cmd /c $CmdPath
    if ($LASTEXITCODE -ne 0) {
        throw "edk2 build failed with exit $LASTEXITCODE"
    }
} finally {
    Pop-Location
}

$OutRoot = Join-Path $Edk2Path $ArchInfo.OutputRel
$Edk2Efi = "$($script:Edk2BaseName).efi"
$Built = Join-Path $OutRoot "$Target`_$ToolChain\X64\$Edk2Efi"
$Alt = Get-ChildItem -Path $OutRoot -Recurse -Filter $Edk2Efi -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

if (Test-Path $Built) {
    $Out = $Built
} elseif ($Alt) {
    $Out = $Alt.FullName
} else {
    throw "Build reported success but $Edk2Efi was not found under $OutRoot."
}

# Fail loudly if the linker could have used an object older than a package
# input (the failure mode that produced the wrong skip_flr value).
$ModuleOut = Join-Path (Split-Path -Parent $Out) "GpuUnlockPkg\Application\Loader\Loader$($ArchInfo.Name)\OUTPUT"
$NewestInput = ($InputFiles | Measure-Object -Property LastWriteTime -Maximum).Maximum
if (Test-Path -LiteralPath $ModuleOut) {
    $Objects = @(Get-ChildItem -Path $ModuleOut -Recurse -File -Filter *.obj)
    $Stale = @($Objects | Where-Object { $_.LastWriteTime -lt $NewestInput })
    if ($Stale.Count -gt 0) {
        throw ("Stale build objects older than package inputs: " +
            (($Stale | Select-Object -First 5 | ForEach-Object { $_.Name }) -join ', '))
    }
    Write-Host "Build freshness OK: $($Objects.Count) objects, none older than package inputs."
}
if ($FullRebuild) {
    New-Item -ItemType Directory -Force -Path $StampDir | Out-Null
    Set-Content -LiteralPath $StampPath -Value $InputHash -Encoding ASCII
}

$DestDir = Join-Path $script:RepoUefi 'build'
New-Item -ItemType Directory -Force -Path $DestDir | Out-Null
$DestArch = Join-Path $DestDir (Get-GpuUnlockHostEfiName $ArchInfo)
Copy-Item -Force $Out $DestArch
# EDK2 BASE_NAME stays TuringUnlockLoader (ESP / install). Host copies are
# UnlockLoader-<Arch>.efi. Drop leftover unsuffixed and old-prefixed names.
foreach ($legacyName in @(
        $Edk2Efi,
        "$($script:HostEfiStem).efi",
        "$($script:Edk2BaseName)-$($ArchInfo.Name).efi"
    )) {
    $legacy = Join-Path $DestDir $legacyName
    if ((Test-Path -LiteralPath $legacy) -and ($legacy -ne $DestArch)) {
        Remove-Item -LiteralPath $legacy -Force
    }
}
Write-Host "Built $($ArchInfo.Name): $DestArch"
Write-Host "Install with (admin):"
Write-Host "  powershell -ExecutionPolicy Bypass -File `"$(Join-Path $script:RepoUefi 'tools\Install-GpuUnlockBoot.ps1')`" -LoaderEfi `"$DestArch`""
