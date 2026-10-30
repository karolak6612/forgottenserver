param(
    [switch]$SkipMetadataDownload,
    [switch]$SkipLegacyAssets
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$thingsRoot = Join-Path $root 'game_client\data\things'
$legacyRoot = Join-Path $root 'game_client\test_clients'
$metadataVersion = '13.10.12892'
$metadataBase = "https://raw.githubusercontent.com/dudantas/tibia-client/$metadataVersion"
$metadataDir = Join-Path $thingsRoot '1310'

New-Item -ItemType Directory -Force $thingsRoot, $metadataDir | Out-Null

if (!$SkipMetadataDownload) {
    $appearances = 'appearances-26613af58092e62a0fd1df57dce0705e4d44b970fd874a43ecf573c0bf723eb9.dat'
    $staticdata = 'staticdata-b33ce599d7f91b5fd561c4ca347240ef243b028a468aca008c6f13d291bc6872.dat'

    $files = @(
        @{ Url = "$metadataBase/assets/catalog-content.json"; Name = 'catalog-content.json' },
        @{ Url = "$metadataBase/assets/$appearances"; Name = $appearances },
        @{ Url = "$metadataBase/assets/$staticdata"; Name = $staticdata },
        @{ Url = "$metadataBase/assets.json"; Name = 'assets.json' }
    )

    foreach ($file in $files) {
        $target = Join-Path $metadataDir $file.Name
        if (!(Test-Path $target) -or (Get-Item $target).Length -eq 0) {
            Write-Host "Downloading $($file.Name)"
            & curl.exe -L -sS $file.Url -o $target
            if ($LASTEXITCODE -ne 0) {
                throw "Download failed: $($file.Url)"
            }
        }
    }

    Copy-Item (Join-Path $metadataDir $appearances) (Join-Path $metadataDir 'appearances.dat') -Force
    Copy-Item (Join-Path $metadataDir $staticdata) (Join-Path $metadataDir 'staticdata.dat') -Force
    $hash = (Get-FileHash (Join-Path $metadataDir 'assets.json') -Algorithm SHA256).Hash.ToLower()
    Set-Content (Join-Path $metadataDir 'assets.json.sha256') -Value $hash -Encoding ascii
}

if (!$SkipLegacyAssets) {
    $packs = @{
        '740'  = 'Tibia740'
        '800'  = 'Tibia800'
        '860'  = 'Tibia860'
        '1098' = 'Tibia1098'
    }
    foreach ($version in $packs.Keys) {
        $source = Join-Path $legacyRoot $packs[$version]
        $destination = Join-Path $thingsRoot $version
        New-Item -ItemType Directory -Force $destination | Out-Null
        Copy-Item (Join-Path $source 'Tibia.dat') (Join-Path $destination 'Tibia.dat') -Force
        Copy-Item (Join-Path $source 'Tibia.spr') (Join-Path $destination 'Tibia.spr') -Force
        Write-Host "Installed legacy pack $version from $source"
    }
}

$required = @(
    (Join-Path $metadataDir 'appearances.dat'),
    (Join-Path $metadataDir 'staticdata.dat'),
    (Join-Path $metadataDir 'assets.json.sha256')
)
foreach ($version in @('740', '800', '860', '1098')) {
    $required += (Join-Path $thingsRoot "$version\Tibia.dat")
    $required += (Join-Path $thingsRoot "$version\Tibia.spr")
}
foreach ($path in $required) {
    if (!(Test-Path $path)) {
        throw "Missing client asset: $path"
    }
}

Write-Host 'Client assets are ready:'
Get-ChildItem $thingsRoot -Directory | ForEach-Object {
    $size = (Get-ChildItem $_.FullName -File | Measure-Object Length -Sum).Sum
    '{0}: {1:N1} MB' -f $_.Name, ($size / 1MB)
}
