param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('740', '800', '860', '1098')]
    [string]$AssetVersion,

    [int]$TimeoutSeconds = 180
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$client = Join-Path $root 'game_client\otclient.exe'
if (!(Test-Path $client)) {
    throw "Client executable not found: $client"
}

$smokeFile = Join-Path $env:TEMP "otclient-smoke-$AssetVersion.json"
$userDir = Join-Path $env:TEMP "otclient-smoke-user-$AssetVersion"
Remove-Item $smokeFile -Force -ErrorAction SilentlyContinue
Remove-Item $userDir -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $userDir | Out-Null

Remove-Item Env:OTCLIENT_TEST_AUTOLOGIN,Env:OTCLIENT_TEST_EXIT,Env:OTCLIENT_SMOKE_FILE,Env:OTCLIENT_ASSET_VERSION -ErrorAction SilentlyContinue
$launchArgs = @(
    "--user-dir=$userDir",
    '--autologin',
    '--server=127.0.0.1',
    '--login-port=8080',
    '--account=1',
    '--password=1',
    "--asset-version=$AssetVersion",
    "--smoke-file=$smokeFile"
)

$out = Join-Path $env:TEMP "otclient-smoke-$AssetVersion.out.log"
$err = Join-Path $env:TEMP "otclient-smoke-$AssetVersion.err.log"
$process = Start-Process -FilePath $client -WorkingDirectory (Join-Path $root 'game_client') `
    -ArgumentList $launchArgs -PassThru -WindowStyle Hidden `
    -RedirectStandardOutput $out -RedirectStandardError $err

try {
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while (!(Test-Path $smokeFile) -and (Get-Date) -lt $deadline -and !$process.HasExited) {
        Start-Sleep -Milliseconds 500
    }

    if (!(Test-Path $smokeFile)) {
        $tail = ''
        $log = Join-Path $root 'game_client\otclient.log'
        if (Test-Path $log) {
            $tail = (Get-Content $log -Tail 40) -join "`n"
        }
        throw "Client did not produce a smoke result for $AssetVersion.`n$tail"
    }

    $result = Get-Content $smokeFile -Raw | ConvertFrom-Json
    if (!$result.online) {
        throw "Client logged in but is not online: $($result | ConvertTo-Json -Compress)"
    }
    if ([int]$result.assetVersion -ne [int]$AssetVersion) {
        throw "Client reported asset version $($result.assetVersion), expected $AssetVersion"
    }
    if ([string]::IsNullOrWhiteSpace($result.character)) {
        throw 'Client did not report a character name'
    }

    Write-Host "Client smoke passed for ${AssetVersion}: character=$($result.character) position=$($result.x),$($result.y),$($result.z)"
    $result | ConvertTo-Json
} finally {
    if ($process -and !$process.HasExited) {
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
}
