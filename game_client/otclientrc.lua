-- this file is loaded after all modules are loaded and initialized
-- you can place any custom user code here

local assetVersion = tonumber(os.getenv('OTCLIENT_ASSET_VERSION') or '')
if assetVersion then
    g_settings.set('asset-version', assetVersion)
end

local configuredAssetVersion = g_settings.getInteger('asset-version')
if configuredAssetVersion and configuredAssetVersion > 0 and configuredAssetVersion < 1281 then
    g_game.enableFeature(GameLoadSprInsteadProtobuf)
    g_logger.info(string.format('Using legacy client assets: %d', configuredAssetVersion))
end

if os.getenv('OTCLIENT_TEST_PROFILE') == '1' then
    dofile(g_resources.getWorkDir() .. 'otclient_test_profile.lua')
end

print 'Startup done :]'
