<#
.SYNOPSIS
    Build the portable runtime tree in game/.

.DESCRIPTION
    Installs both halves into one self-contained, movable directory:

        game/
          otclient.exe + init.lua, modules/, data/, mods/
          tfs_server/
            tfs.exe + DLLs + data/, config.lua, key.pem

    Everything is a real copy, so game/ can be zipped or moved to another drive
    and still run. No source files are placed there, and nothing in game/ is
    read by a build.

    The client keeps its settings, sessions and log beside its executable, and
    the default session names the server as ${CLIENT}/tfs_server/tfs.exe, so no
    absolute path is ever written into the tree.

.PARAMETER Clean
    Delete game/ before installing, so removed files do not linger.

.PARAMETER SkipBuild
    Install what is already built instead of building first.

.EXAMPLE
    dev_tools\deploy.ps1
    dev_tools\deploy.ps1 -Clean
#>
param(
    [switch]$Clean,
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$serverSource = Join-Path $root 'src_server'
$clientSource = Join-Path $root 'src_client'
$serverBuild = Join-Path $root 'build\server'
$clientBuild = Join-Path $root 'build\client-windows-release'
$target = Join-Path $root 'game'
$serverTarget = Join-Path $target 'tfs_server'

if (-not $env:VCPKG_ROOT) {
    $env:VCPKG_ROOT = 'C:\vcpkg'
}

<#
  Both halves build with MSVC, so the shell needs its environment. Importing it
  here means the script works from a plain terminal, not only a developer one.
#>
function Import-MsvcEnvironment {
    if (Get-Command cl.exe -ErrorAction SilentlyContinue) {
        return
    }

    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere)) {
        throw 'Visual Studio not found: run this from a Developer PowerShell, or install the C++ tools.'
    }

    $install = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    $vcvars = Join-Path $install 'VC\Auxiliary\Build\vcvars64.bat'
    if (-not $install -or -not (Test-Path $vcvars)) {
        throw 'No Visual Studio installation with the x64 C++ tools was found.'
    }

    Write-Host "==> Using MSVC from $install" -ForegroundColor Cyan

    # vcvars64.bat shells out to vswhere itself, so its own directory has to be
    # reachable; without it the batch writes a "not recognized" line to stderr,
    # which PowerShell surfaces as a NativeCommandError even though it is benign.
    $installerDir = Split-Path $vswhere -Parent
    if (($env:PATH -split ';') -notcontains $installerDir) {
        $env:PATH = "$installerDir;$env:PATH"
    }

    foreach ($line in & cmd.exe /c "`"$vcvars`" >nul 2>nul && set") {
        if ($line -match '^([^=]+)=(.*)$') {
            Set-Item -Path "env:$($matches[1])" -Value $matches[2]
        }
    }
}

<#
  A GNU binutils directory on PATH - Qt ships one - is found by CMake's tool
  discovery ahead of MSVC's own, which leaves CMAKE_AR and CMAKE_LINKER holding
  ar.exe and ld.exe. Neither can archive or link MSVC objects, and the cache
  keeps them until it is discarded, so they are dropped for this script's run.
#>
function Remove-GnuToolsFromPath {
    $kept = @()
    foreach ($entry in ($env:PATH -split ';')) {
        if ($entry -and (Test-Path (Join-Path $entry 'ld.exe'))) {
            Write-Host "    ignoring $entry (GNU binutils)" -ForegroundColor DarkGray
            continue
        }
        $kept += $entry
    }
    $env:PATH = ($kept -join ';')
}

<#
  Such a cache can never link, and no amount of rebuilding fixes it, so the
  generated files are discarded and regenerated. vcpkg_installed is kept: it is
  expensive to rebuild and holds nothing toolchain-specific.
#>
function Reset-PollutedCache([string]$buildDir) {
    $cache = Join-Path $buildDir 'CMakeCache.txt'
    if (-not (Test-Path $cache)) {
        return
    }

    if (-not (Select-String -Path $cache -Pattern '^CMAKE_(AR|LINKER):.*[/\\](ld|ar)\.exe$' -Quiet)) {
        return
    }

    Write-Host "==> Discarding the CMake cache in $buildDir (it names GNU tools)" -ForegroundColor Yellow
    Remove-Item -LiteralPath $cache -Force
    $generated = Join-Path $buildDir 'CMakeFiles'
    if (Test-Path -LiteralPath $generated) {
        Remove-Item -LiteralPath $generated -Recurse -Force
    }
}

function Invoke-Step([string]$name, [scriptblock]$action) {
    Write-Host "==> $name" -ForegroundColor Cyan
    & $action
    if ($LASTEXITCODE -ne 0 -and $null -ne $LASTEXITCODE) {
        throw "$name failed with exit code $LASTEXITCODE"
    }
}

Import-MsvcEnvironment
Remove-GnuToolsFromPath
Reset-PollutedCache $clientBuild
Reset-PollutedCache $serverBuild

if ($Clean -and (Test-Path $target)) {
    Invoke-Step "Removing $target" { Remove-Item -Recurse -Force $target }
}

if (-not $SkipBuild) {
    Invoke-Step 'Building the server (RelWithDebInfo)' {
        Push-Location $serverSource
        try {
            cmake --preset offline
            if ($LASTEXITCODE -ne 0) { return }
            cmake --build --preset offline --config RelWithDebInfo
        } finally { Pop-Location }
    }

    Invoke-Step 'Building the client (release)' {
        Push-Location $clientSource
        try {
            cmake --preset windows-release
            if ($LASTEXITCODE -ne 0) { return }
            cmake --build --preset windows-release
        } finally { Pop-Location }
    }
}

# The client goes in first: the server lives inside the client's tree, so a
# clean install of the client must not wipe it afterwards.
Invoke-Step "Installing the client into $target" {
    cmake --install $clientBuild --prefix $target
}

Invoke-Step "Installing the server into $serverTarget" {
    cmake --install $serverBuild --prefix $serverTarget --config RelWithDebInfo
}

# A server that has never run has no config.lua; it copies config.lua.dist on
# first start, but shipping it means the tree is complete and editable up front.
$config = Join-Path $serverTarget 'config.lua'
if (-not (Test-Path $config)) {
    $dist = Join-Path $serverTarget 'config.lua.dist'
    if (Test-Path $dist) {
        Copy-Item $dist $config
        Write-Host "    wrote config.lua from config.lua.dist"
    }
}

# This tree is an offline server, so say so in its own config rather than
# relying on every caller passing --offline. Without it the SQLite schema is
# never created and the demo account never seeded, so a double-clicked
# tfs.exe comes up with no accounts and every login is rejected. It also
# forces loopback binding, which a portable tree should not leave to chance.
if (Test-Path $config) {
    $text = Get-Content $config -Raw
    if ($text -match '(?m)^\s*offlineMode\s*=\s*false') {
        $text = $text -replace '(?m)^(\s*)offlineMode\s*=\s*false', '$1offlineMode = true'
        Set-Content -Path $config -Value $text -Encoding ascii -NoNewline
        Write-Host "    set offlineMode = true in config.lua"
    }
}

$clientExe = Join-Path $target 'otclient.exe'
$serverExe = Join-Path $serverTarget 'tfs.exe'

foreach ($required in @($clientExe, $serverExe, (Join-Path $target 'init.lua'),
                        (Join-Path $target 'modules'), (Join-Path $serverTarget 'data'))) {
    if (-not (Test-Path $required)) {
        throw "deploy incomplete: $required is missing"
    }
}

$size = [math]::Round(((Get-ChildItem $target -Recurse -File |
    Measure-Object -Property Length -Sum).Sum / 1GB), 2)

Write-Host ''
Write-Host "Portable tree ready: $target ($size GB)" -ForegroundColor Green
Write-Host "  client: $clientExe"
Write-Host "  server: $serverExe"
Write-Host '  the tree is self-contained; copy or zip it anywhere.'
