-- this file is loaded after all modules are loaded and initialized
-- you can place any custom user code here

local function startupText()
    return g_app.getStartupOptions() or ''
end

local function escapePattern(text)
    return (text:gsub('%-', '%%-'))
end

local function getOption(name)
    local value = startupText():match('%-%-' .. escapePattern(name) .. '=([^%s]+)')
    if value then
        return value
    end
    return nil
end

local function hasFlag(name)
    local text = startupText()
    local escaped = escapePattern(name)
    return text:match('%-%-' .. escaped .. '%s') ~= nil or text:match('%-%-' .. escaped .. '$') ~= nil
end

local function loadAssetFamilies()
    local file = io.open(g_resources.getWorkDir() .. 'data/asset-families.json', 'r')
    if not file then
        return nil
    end
    local contents = file:read('*a')
    file:close()

    local ok, data = pcall(json.decode, contents)
    if not ok or type(data) ~= 'table' then
        return nil
    end
    return data
end

local function findAssetEntry(manifest, version)
    if not manifest or type(manifest.versions) ~= 'table' then
        return nil
    end
    for _, entry in ipairs(manifest.versions) do
        if entry.version == version then
            return entry
        end
    end
    return nil
end

local function installedLegacyPacks()
    local installed = {}
    for _, name in ipairs(g_resources.listDirectoryFiles('/data/things/')) do
        local version = tonumber(name)
        if version and version < 1281 then
            table.insert(installed, name)
        end
    end
    table.sort(installed, function(a, b) return tonumber(a) < tonumber(b) end)
    return installed
end

local assetVersion = tonumber(getOption('asset-version') or os.getenv('OTCLIENT_ASSET_VERSION') or '')
if assetVersion then
    g_settings.set('asset-version', assetVersion)
end

local configuredAssetVersion = g_settings.getInteger('asset-version')
if configuredAssetVersion and configuredAssetVersion > 0 then
    local manifest = loadAssetFamilies()
    local entry = findAssetEntry(manifest, configuredAssetVersion)

    if entry then
        g_logger.info(string.format('Asset version %d: layout family %d%s',
            configuredAssetVersion, entry.layout, entry.modern and ' (appearances)' or ''))
    else
        g_logger.warning(string.format('Asset version %d is not listed in data/asset-families.json',
            configuredAssetVersion))
    end

    if configuredAssetVersion < 1281 then
        g_game.enableFeature(GameLoadSprInsteadProtobuf)
        g_logger.info(string.format('Using legacy client assets: %d', configuredAssetVersion))

        if entry and entry.assetDir and not g_resources.fileExists('/' .. entry.assetDir .. '/Tibia.dat') then
            local installed = installedLegacyPacks()
            g_logger.warning(string.format(
                'No asset pack for %d (%s/Tibia.dat). Installed legacy packs: %s. Any client version in layout family %d can use this folder once its own DAT/SPR is installed.',
                configuredAssetVersion, entry.assetDir,
                #installed > 0 and table.concat(installed, ', ') or 'none',
                entry.layout))
        end
    end
end

-- Test automation only. Never enabled by a normal launch.
if hasFlag('autologin') or os.getenv('OTCLIENT_TEST_AUTOLOGIN') == '1' then
    dofile('otclient_autologin.lua')
end

print 'Startup done :]'
