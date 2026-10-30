param(
    [string]$LogPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'game_client\otclient.log'),
    [string]$OutFile = (Join-Path (Split-Path -Parent $PSScriptRoot) 'legacy-coverage.json')
)

$ErrorActionPreference = 'Stop'

if (!(Test-Path $LogPath)) {
    throw "Client log not found: $LogPath"
}

$categories = @{
    0 = 'item'
    1 = 'creature'
    2 = 'effect'
    3 = 'missile'
}

$missing = @{}
$invalidItems = @{}
$placeholderOutfits = @{}

foreach ($line in Get-Content $LogPath) {
    if ($line -match 'Missing legacy thing id (\d+) in category (\d+); using placeholder id (\d+)') {
        $id = [int]$Matches[1]
        $category = [int]$Matches[2]
        $key = "$category/$id"
        $categoryName = $categories[$category]
        if (!$categoryName) {
            $categoryName = "unknown($category)"
        }
        if (!$missing.ContainsKey($key)) {
            $missing[$key] = [pscustomobject]@{
                category = $categoryName
                id = $id
                placeholder = [int]$Matches[3]
                count = 0
            }
        }
        $missing[$key].count++
    } elseif ($line -match 'ProtocolGame::getItem: invalid item id (\d+); using placeholder (\d+)') {
        $id = [int]$Matches[1]
        if (!$invalidItems.ContainsKey($id)) {
            $invalidItems[$id] = [pscustomobject]@{
                id = $id
                placeholder = [int]$Matches[2]
                count = 0
            }
        }
        $invalidItems[$id].count++
    } elseif ($line -match 'setOutfit - outfit id (\d+) is unavailable.*placeholder outfit (\d+)') {
        $id = [int]$Matches[1]
        if (!$placeholderOutfits.ContainsKey($id)) {
            $placeholderOutfits[$id] = [pscustomobject]@{
                id = $id
                placeholder = [int]$Matches[2]
                count = 0
            }
        }
        $placeholderOutfits[$id].count++
    }
}

$result = [pscustomobject]@{
    log = (Resolve-Path $LogPath).Path
    generatedAt = (Get-Date).ToString('o')
    missingThings = @($missing.Values | Sort-Object category, id)
    invalidItems = @($invalidItems.Values | Sort-Object id)
    placeholderOutfits = @($placeholderOutfits.Values | Sort-Object id)
    totals = [pscustomobject]@{
        missingThingIds = $missing.Count
        invalidItemIds = $invalidItems.Count
        placeholderOutfitIds = $placeholderOutfits.Count
    }
}

$result | ConvertTo-Json -Depth 5 | Set-Content -Path $OutFile -Encoding utf8

Write-Host "Legacy asset coverage report: $OutFile"
Write-Host ("  missing thing ids : {0}" -f $result.totals.missingThingIds)
Write-Host ("  invalid item ids  : {0}" -f $result.totals.invalidItemIds)
Write-Host ("  placeholder outfit: {0}" -f $result.totals.placeholderOutfitIds)

if ($result.missingThings.Count -gt 0) {
    $result.missingThings | Format-Table category, id, placeholder, count -AutoSize | Out-String | Write-Host
}
