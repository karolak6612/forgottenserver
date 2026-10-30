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
$legacyRoot = Join-Path $root 'game_client\test_clients'

$profiles = @{
    '740'  = @{ Dir = 'Tibia740';  Map = 'Tibia74.otbm';  Spawn = 'Tibia74-spawns.xml'; House = 'Tibia74-houses.xml'; ConfigName = 'Tibia74' }
    '800'  = @{ Dir = 'Tibia800';  Map = 'realera.otbm';  Spawn = 'realera-spawn.xml'; House = 'realera-house.xml'; ConfigName = 'realera' }
    '860'  = @{ Dir = 'Tibia860';  Map = 'realmap.otbm';  Spawn = 'realmap-spawn.xml'; House = 'realmap-house.xml'; ConfigName = 'realmap' }
    '1098' = @{ Dir = 'Tibia1098'; Map = '1098.otbm';     Spawn = '1098-spawn.xml';    House = '1098-house.xml';    ConfigName = '1098' }
}

$profile = $profiles[$Version]
$sourceDir = Join-Path $legacyRoot $profile.Dir
$otbSource = Join-Path $sourceDir 'items.otb'
$mapSource = Join-Path $sourceDir $profile.Map
$spawnSource = Join-Path $sourceDir $profile.Spawn
$houseSource = Join-Path $sourceDir $profile.House

foreach ($path in @($otbSource, $mapSource, $spawnSource, $houseSource)) {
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

$itemsPath = Join-Path $root 'data\items\items.otb'
$backupPath = Join-Path $env:TEMP 'items-13.10-profile-backup.otb'
$readyPath = Join-Path $env:TEMP "tfs-legacy-$Version-ready.json"
$pidPath = Join-Path $env:TEMP "tfs-legacy-$Version.pid"
$logPath = Join-Path $env:TEMP "tfs-legacy-$Version.log"
$errPath = Join-Path $env:TEMP "tfs-legacy-$Version.err.log"
$configPath = Join-Path $root "config-legacy-$Version.lua"
$databasePath = Join-Path $env:TEMP "tfs-legacy-$Version.sqlite"

$mapTarget = Join-Path $root "data\world\$($profile.Map)"
$spawnTarget = Join-Path $root "data\world\$($profile.Spawn)"
$houseTarget = Join-Path $root "data\world\$($profile.House)"

Copy-Item $itemsPath $backupPath -Force
Copy-Item $otbSource $itemsPath -Force
Copy-Item $mapSource $mapTarget -Force
Copy-Item $spawnSource $spawnTarget -Force
Copy-Item $houseSource $houseTarget -Force

$configTemplate = Get-Content (Join-Path $root 'config.lua.dist') -Raw
$config = $configTemplate.
    Replace('mapName = "forgotten"', "mapName = `"$($profile.ConfigName)`"").
    Replace('sqliteDatabase = "data/offline.sqlite"', "sqliteDatabase = `"$($databasePath.Replace('\', '/'))`"").
    Replace('httpPort = 8080', "httpPort = $HttpPort").
    Replace('gamePort = 7172', "gamePort = $GamePort").
    Replace('statusPort = 7171', "statusPort = $StatusPort")
Set-Content -Path $configPath -Value $config -Encoding ascii

$exe = Join-Path $root 'build\RelWithDebInfo\tfs.exe'
if (!(Test-Path $exe)) {
    throw "Server executable not found: $exe. Build the offline preset first."
}

$process = $null
try {
    Remove-Item $readyPath, $pidPath, $logPath, $errPath -Force -ErrorAction SilentlyContinue
    Remove-Item "$databasePath*" -Force -ErrorAction SilentlyContinue

    $arguments = @(
        '--offline',
        "--config=$configPath",
        "--http-port=$HttpPort",
        "--game-port=$GamePort",
        "--status-port=$StatusPort",
        "--ready-file=$readyPath",
        "--pid-file=$pidPath"
    )

    if ($ShowServer) {
        # Visible console: server output is not captured to $logPath.
        $process = Start-Process -FilePath $exe -WorkingDirectory $root -ArgumentList $arguments `
            -PassThru -WindowStyle Normal
    } else {
        $process = Start-Process -FilePath $exe -WorkingDirectory $root -ArgumentList $arguments `
            -PassThru -RedirectStandardOutput $logPath -RedirectStandardError $errPath -WindowStyle Hidden
    }

    $deadline = (Get-Date).AddSeconds(180)
    while (!(Test-Path $readyPath) -and (Get-Date) -lt $deadline -and !$process.HasExited) {
        Start-Sleep -Milliseconds 500
    }

    if ($process.HasExited) {
        throw "Server exited with code $($process.ExitCode). See $logPath"
    }
    if (!(Test-Path $readyPath)) {
        throw "Server did not become ready. See $logPath"
    }

    Write-Host "Legacy profile $Version is online."
    Write-Host "  map: $($profile.Map) + $($profile.Dir)/items.otb"
    Write-Host "  login: 127.0.0.1:$HttpPort  protocol 1310"
    Write-Host "  client: `$env:OTCLIENT_ASSET_VERSION='$Version'"
    if ($ShowServer) {
        Write-Host '  server output: visible console window'
    } else {
        Write-Host "  server log: $logPath"
    }
    Write-Host "Press Ctrl+C to stop and restore the 13.10 OTB."

    if ($RunSeconds -gt 0) {
        Start-Sleep -Seconds $RunSeconds
    } else {
        Wait-Process -Id $process.Id
    }
} finally {
    if ($process -and !$process.HasExited) {
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path $backupPath) {
        Copy-Item $backupPath $itemsPath -Force
        Remove-Item $backupPath -Force -ErrorAction SilentlyContinue
    }
    Remove-Item $mapTarget, $spawnTarget, $houseTarget, $configPath, $readyPath, $pidPath -Force -ErrorAction SilentlyContinue
    Remove-Item "$databasePath*" -Force -ErrorAction SilentlyContinue
    Write-Host 'Restored the 13.10 items.otb and removed the temporary map files.'
}
