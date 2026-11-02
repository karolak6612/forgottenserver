-- Automated login for tests. Loaded only when the client starts with
-- --autologin (or OTCLIENT_TEST_AUTOLOGIN=1). A normal manual launch never
-- loads this file.
--
-- Examples:
--   otclient.exe --autologin
--   otclient.exe --autologin --server=127.0.0.1 --login-port=8080 ^
--                --account=1 --password=1 --asset-version=740
--   otclient.exe --autologin --character=Druid --exit-after-login
--
-- Defaults: 127.0.0.1:8080, account 1, password 1, protocol 1310,
-- first character in the list.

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

local config = {
    host = getOption('server') or os.getenv('OTCLIENT_HOST') or '127.0.0.1',
    port = tonumber(getOption('login-port') or os.getenv('OTCLIENT_LOGIN_PORT') or '8080'),
    protocol = tonumber(getOption('protocol') or '1310'),
    account = getOption('account') or os.getenv('OTCLIENT_ACCOUNT') or '1',
    password = getOption('password') or os.getenv('OTCLIENT_PASSWORD') or '1',
    character = getOption('character') or os.getenv('OTCLIENT_CHARACTER'),
    smokeFile = getOption('smoke-file') or os.getenv('OTCLIENT_SMOKE_FILE') or 'otclient-smoke.json',
    exitAfterLogin = hasFlag('exit-after-login') or os.getenv('OTCLIENT_TEST_EXIT') == '1',
}

local smokeWritten = false
local ticks = 0

local function writeSmokeResult(player)
    local position = player:getPosition()
    local result = {
        assetVersion = g_game.getAssetVersion(),
        protocolVersion = g_game.getClientVersion(),
        online = true,
        character = player:getName(),
        x = position.x,
        y = position.y,
        z = position.z,
    }

    local file = io.open(config.smokeFile, 'w')
    if file then
        file:write(json.encode(result))
        file:close()
        g_logger.info('SMOKE result written to ' .. config.smokeFile)
    else
        g_logger.warning('SMOKE could not write ' .. config.smokeFile)
    end
end

local function focusCharacter(name)
    local list = g_ui.getRootWidget():recursiveGetChildById('characters')
    if not list then
        return false
    end

    for _, widget in ipairs(list:getChildren()) do
        if widget.characterName == name then
            list:focusChild(widget)
            return true
        end
    end

    return false
end

local function tick()
    if g_game.isOnline() then
        local player = g_game.getLocalPlayer()
        if player and not smokeWritten then
            smokeWritten = true
            writeSmokeResult(player)
            if config.exitAfterLogin then
                g_app.exit()
            end
        end
        return
    end

    ticks = ticks + 1

    if CharacterList and CharacterList.isVisible and CharacterList.isVisible() then
        if config.character then
            focusCharacter(config.character)
        end
        CharacterList.doLogin()
    elseif ticks % 5 == 0 then
        -- Recover from a failed attempt: retry the HTTP login every 10 s.
        EnterGame.doLogin()
    end

    if ticks < 150 then
        scheduleEvent(tick, 2000)
    else
        g_logger.warning('SMOKE autologin timed out after 300 s')
    end
end

-- The enter-game UI reads account/password in encrypted form.
local encryptedAccount = g_crypt.encrypt(config.account)
local encryptedPassword = g_crypt.encrypt(config.password)

g_settings.set('host', config.host)
g_settings.set('port', config.port)
g_settings.set('client-version', config.protocol)
g_settings.set('httpLogin', true)
g_settings.set('account', encryptedAccount)
g_settings.set('password', encryptedPassword)
g_settings.set('autologin', false)

local servers = g_settings.getNode('ServerList') or {}
servers[config.host] = {
    port = config.port,
    protocol = config.protocol,
    httpLogin = true,
    account = encryptedAccount,
    password = encryptedPassword,
    autologin = false,
}
g_settings.setNode('ServerList', servers)
g_settings.save()

g_logger.info(string.format('Offline autologin: %s:%d account=%s character=%s',
    config.host, config.port, config.account, config.character or 'first'))

EnterGame.firstShow()
EnterGame.setUniqueServer(config.host, config.port, config.protocol)
EnterGame.setHttpLogin(true)
EnterGame.setAccountName(encryptedAccount)
EnterGame.setPassword(encryptedPassword)
EnterGame.doLogin()

scheduleEvent(tick, 2000)
