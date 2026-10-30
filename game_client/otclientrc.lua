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

if os.getenv('OTCLIENT_TEST_AUTOLOGIN') == '1' then
    g_settings.set('host', '127.0.0.1')
    g_settings.set('port', 8080)
    g_settings.set('client-version', 1310)
    g_settings.set('httpLogin', true)
    g_settings.set('account', '1')
    g_settings.set('password', '1')
    g_settings.set('autologin', true)

    local servers = g_settings.getNode('ServerList') or {}
    servers['127.0.0.1'] = {
        port = 8080,
        protocol = 1310,
        httpLogin = true,
        account = '1',
        password = '1',
        autologin = true
    }
    g_settings.setNode('ServerList', servers)
    g_settings.save()

    if EnterGame and EnterGame.setUniqueServer then
        EnterGame.setUniqueServer('127.0.0.1', 8080, 1310)
        EnterGame.setHttpLogin(true)
        EnterGame.setAccountName('1')
        EnterGame.setPassword('1')
        addEvent(function()
            g_logger.info('Offline autologin firing')
            EnterGame.firstShow()
        end)
    end
    g_logger.info('Offline autologin profile enabled')
end

print 'Startup done :]'

