-- Test-only profile. Loaded by otclientrc.lua only when
-- OTCLIENT_TEST_PROFILE=1. Never used by a normal manual launch.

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

        local attempts = 0
        local function autoEnter()
            if g_game.isOnline() then
                return
            end
            if CharacterList and CharacterList.isVisible and CharacterList.isVisible() then
                CharacterList.doLogin()
                return
            end
            attempts = attempts + 1
            if attempts < 30 then
                scheduleEvent(autoEnter, 500)
            end
        end
        scheduleEvent(autoEnter, 1000)

        local smokeTicks = 0
        local smokeWritten = false
        local function smokeTick()
            smokeTicks = smokeTicks + 1
            local player = g_game.getLocalPlayer()
            local position = player and player:getPosition() or nil
            g_logger.info(string.format('SMOKE tick=%d online=%s character=%s position=%s',
                smokeTicks, tostring(g_game.isOnline()), player and player:getName() or 'none',
                position and string.format('%d,%d,%d', position.x, position.y, position.z) or 'none'))

            if g_game.isOnline() and player and not smokeWritten then
                smokeWritten = true
                local result = {
                    assetVersion = g_game.getAssetVersion(),
                    protocolVersion = g_game.getClientVersion(),
                    online = true,
                    character = player:getName(),
                    x = position.x,
                    y = position.y,
                    z = position.z
                }
                local path = os.getenv('OTCLIENT_SMOKE_FILE') or 'otclient-smoke.json'
                local file = io.open(path, 'w')
                if file then
                    file:write(json.encode(result))
                    file:close()
                    g_logger.info('SMOKE result written to ' .. path)
                end
            end

            if smokeTicks < 12 then
                scheduleEvent(smokeTick, 5000)
            end
        end
        scheduleEvent(smokeTick, 5000)
    end
    g_logger.info('Offline autologin profile enabled')
end
