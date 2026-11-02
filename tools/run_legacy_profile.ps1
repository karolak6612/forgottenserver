<#
.SYNOPSIS
    Start the offline server against a legacy client stack (map + items.otb).

.DESCRIPTION
    Uses the server's path overrides, so nothing is copied into or restored
    from game_server\data. Each profile also gets its own SQLite database, so
    switching profiles cannot resurrect a character at a position that only
    exists on another map.
#>
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('740', '800', '860', '1098')]
    [string]$Version,

    [int]$RunSeconds = 0,

    [switch]$ShowServer,

    [int]$HttpPort = 8080,
    [int]$GamePort = 7172,
    [int]$StatusPort = 7171
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$server = Join-Path $root 'game_server'
$legacyRoot = Join-Path $root 'game_client\test_clients'

$profiles = @{
    '740'  = @{ Dir = 'Tibia740';  Map = 'Tibia74.otbm' }
    '800'  = @{ Dir = 'Tibia800';  Map = 'realera.otbm' }
    '860'  = @{ Dir = 'Tibia860';  Map = 'realmap.otbm' }
    '1098' = @{ Dir = 'Tibia1098'; Map = '1098.otbm' }
}

$profile = $profiles[$Version]
$sourceDir = Join-Path $legacyRoot $profile.Dir
$otbSource = Join-Path $sourceDir 'items.otb'
$mapSource = Join-Path $sourceDir $profile.Map

foreach ($path in @($otbSource, $mapSource)) {
    if (!(Test-Path $path)) {
        throw "Missing legacy profile file: $path"
    }
}

$busy = Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object {
    $_.LocalPort -in @($HttpPort, $GamePort, $StatusPort)
}
if ($busy) {
    throw "Ports $HttpPort/$GamePort/$StatusPort are already in use. Stop the running server first."
}

$readyPath = Join-Path $env:TEMP "tfs-legacy-$Version-ready.json"
$pidPath = Join-Path $env:TEMP "tfs-legacy-$Version.pid"
$logPath = Join-Path $env:TEMP "tfs-legacy-$Version.log"
$errPath = Join-Path $env:TEMP "tfs-legacy-$Version.err.log"
$databasePath = Join-Path $env:TEMP "tfs-legacy-$Version.sqlite"
$token = [guid]::NewGuid().ToString('N')

$exe = Join-Path $server 'build\RelWithDebInfo\tfs.exe'
if (!(Test-Path $exe)) {
    throw "Server executable not found: $exe. Build the offline preset first."
}

$process = $null
try {
    Remove-Item $readyPath, $pidPath, $logPath, $errPath -Force -ErrorAction SilentlyContinue

    $arguments = @(
        '--offline',
        "--items-otb=$otbSource",
        "--map-file=$mapSource",
        "--database=$databasePath",
        "--http-port=$HttpPort",
        "--game-port=$GamePort",
        "--status-port=$StatusPort",
        "--ready-file=$readyPath",
        "--ready-token=$token",
        "--pid-file=$pidPath",
        "--parent-pid=$PID"
    )

    if ($ShowServer) {
        # Visible console: server output is not captured to $logPath.
        $process = Start-Process -FilePath $exe -WorkingDirectory $server -ArgumentList $arguments `
            -PassThru -WindowStyle Normal
    } else {
        $process = Start-Process -FilePath $exe -WorkingDirectory $server -ArgumentList $arguments `
            -PassThru -RedirectStandardOutput $logPath -RedirectStandardError $errPath -WindowStyle Hidden
    }

    $deadline = (Get-Date).AddSeconds(180)
    $ready = $null
    while ((Get-Date) -lt $deadline -and !$process.HasExited) {
        if (Test-Path $readyPath) {
            $candidate = $null
            try { $candidate = Get-Content $readyPath -Raw | ConvertFrom-Json } catch { $candidate = $null }
            # Ignore a ready file left behind by an earlier run.
            if ($candidate -and $candidate.token -eq $token) {
                $ready = $candidate
                break
            }
        }
        Start-Sleep -Milliseconds 250
    }

    if (!$ready) {
        if ($process.HasExited) {
            throw "Server exited with code $($process.ExitCode). See $logPath"
        }
        throw "Server did not become ready. See $logPath"
    }

    if ($ready.status -ne 'ready') {
        throw "Server failed to start: $($ready.message)"
    }

    Write-Host "Legacy profile $Version is online."
    Write-Host "  map:   $($ready.map)"
    Write-Host "  otb:   $($ready.itemsOtb.path) (v$($ready.itemsOtb.major).$($ready.itemsOtb.minor).$($ready.itemsOtb.build))"
    Write-Host "  login: 127.0.0.1:$($ready.httpPort)  protocol $($ready.protocol.version)"
    Write-Host "  db:    $databasePath"
    Write-Host "  client: game_client\otclient.exe --asset-version=$Version"
    if ($ShowServer) {
        Write-Host '  server output: visible console window'
    } else {
        Write-Host "  server log: $logPath"
    }
    Write-Host 'Press Ctrl+C to stop the server.'

    if ($RunSeconds -gt 0) {
        Start-Sleep -Seconds $RunSeconds
    } else {
        Wait-Process -Id $process.Id
    }
} finally {
    if ($process -and !$process.HasExited) {
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
    Remove-Item $readyPath, $pidPath -Force -ErrorAction SilentlyContinue
    Write-Host 'Server stopped. Nothing in game_server\data was modified.'
}
