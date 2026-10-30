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

local assetVersion = tonumber(getOption('asset-version') or os.getenv('OTCLIENT_ASSET_VERSION') or '')
if assetVersion then
    g_settings.set('asset-version', assetVersion)
end

local configuredAssetVersion = g_settings.getInteger('asset-version')
if configuredAssetVersion and configuredAssetVersion > 0 and configuredAssetVersion < 1281 then
    g_game.enableFeature(GameLoadSprInsteadProtobuf)
    g_logger.info(string.format('Using legacy client assets: %d', configuredAssetVersion))
end

-- Test automation only. Never enabled by a normal launch.
if hasFlag('autologin') or os.getenv('OTCLIENT_TEST_AUTOLOGIN') == '1' then
    dofile('otclient_autologin.lua')
end

print 'Startup done :]'
