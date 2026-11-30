-- Starts the server for a session, waits for its ready record, then logs in.
--
-- The server is started as a managed child, so it cannot outlive the client:
-- on Windows it joins a job object that dies with this process, and either way
-- it is given --parent-pid so it shuts itself down if the client disappears.

LocalLauncher = {}

local POLL_INTERVAL = 250

local state = nil

local function now()
    return g_clock.millis()
end

local function readyFilePath(session)
    local temp = g_platform.getTempPath()
    if not temp:ends('/') and not temp:ends('\\') then
        temp = temp .. '/'
    end
    return temp .. 'otlocal-ready-' .. (session.id or 'session') .. '.json'
end

local function newToken()
    -- Only has to distinguish this launch from the previous one.
    return string.format('%x%x%x', os.time(), math.random(0, 0xffffff), g_platform.getProcessId())
end

local function readJsonFile(path)
    local handle = io.open(path, 'rb')
    if not handle then
        return nil
    end

    local contents = handle:read('*a')
    handle:close()

    if not contents or contents == '' then
        return nil
    end

    local ok, decoded = pcall(function() return json.decode(contents) end)
    if not ok or type(decoded) ~= 'table' then
        return nil
    end
    return decoded
end

local function removeFile(path)
    os.remove(path)
end

-- Diagnostics go to the session trace when there is one; the client's own log
-- buffers and is unreadable while a headless launch is still running.
local function note(text)
    if LocalServer and LocalServer.trace then
        LocalServer.trace(text)
    end
    g_logger.info('[localserver] ' .. text)
end

-- A progress message must never be able to abandon a launch mid-flight.
local function notifyPhase(callbacks, text)
    if not callbacks.onPhase then
        return
    end
    local ok, failure = pcall(callbacks.onPhase, text)
    if not ok then
        g_logger.warning('[localserver] progress callback failed: ' .. tostring(failure))
    end
end

local function buildArguments(resolved, readyPath, token)
    local args = { '--offline' }

    local paths = resolved.server.paths
    local flags = {
        { 'itemsOtb', '--items-otb=' },
        { 'itemsXml', '--items-xml=' },
        { 'map', '--map-file=' },
        { 'spawns', '--spawn-file=' },
        { 'houses', '--house-file=' },
    }
    for _, entry in ipairs(flags) do
        local value = paths[entry[1]]
        if value then
            table.insert(args, entry[2] .. value)
        end
    end

    if resolved.server.database then
        table.insert(args, '--database=' .. resolved.server.database)
    end

    local ports = resolved.server.ports
    table.insert(args, '--game-port=' .. ports.game)
    table.insert(args, '--status-port=' .. ports.status)
    table.insert(args, '--http-port=' .. ports.http)

    table.insert(args, '--ready-file=' .. readyPath)
    table.insert(args, '--ready-token=' .. token)
    table.insert(args, '--parent-pid=' .. g_platform.getProcessId())

    for _, extra in ipairs(resolved.server.extraArgs or {}) do
        table.insert(args, extra)
    end

    return args
end

function LocalLauncher.isRunning()
    return state ~= nil
end

function LocalLauncher.currentSession()
    return state and state.session or nil
end

--[[ Start a session.

  callbacks = {
      onPhase = function(text) end,              -- progress line
      onReady = function(ready) end,             -- server is up
      onError = function(message) end,           -- give up, with a reason
  }
]]
function LocalLauncher.start(session, callbacks)
    callbacks = callbacks or {}

    if state then
        LocalLauncher.stop()
    end

    local resolved = LocalSession.validate(session)
    for _, warning in ipairs(resolved.warnings) do
        g_logger.info('[localserver] ' .. warning)
    end

    if not resolved.ok then
        -- Fail in the dialog rather than minutes into a timeout.
        if callbacks.onError then
            callbacks.onError(table.concat(resolved.errors, '\n'))
        end
        return false
    end

    -- Point the asset loader at this session's dat/spr before any login, and
    -- load them now: logging in only reloads assets when the protocol version
    -- changes, and every session shares one protocol, so the session launched
    -- second would otherwise keep the assets of the session launched first.
    modules.game_things.setSessionAssets(resolved.assets)
    modules.game_things.reloadSessionAssets()

    if not modules.game_things.isLoaded() then
        if callbacks.onError then
            callbacks.onError(tr('Unable to load the client assets for this session'))
        end
        return false
    end

    local readyPath = resolved.server.readyFile or readyFilePath(session)
    -- A server someone else started echoes that launcher's token, which the
    -- session carries; only a server started here gets a fresh one.
    local token = resolved.server.manageServer and newToken() or resolved.server.readyToken

    state = {
        session = session,
        resolved = resolved,
        readyPath = readyPath,
        token = token,
        childId = 0,
        startedAt = now(),
        callbacks = callbacks,
    }

    if resolved.server.manageServer then
        -- A stale record from a previous run would otherwise read as this one's.
        removeFile(readyPath)

        notifyPhase(callbacks, tr('Starting the server...'))

        local args = buildArguments(resolved, readyPath, token)
        local childId = g_platform.startChildProcess(resolved.server.executable, args, resolved.server.workDir)
        if childId == 0 then
            state = nil
            if callbacks.onError then
                callbacks.onError(tr('Unable to start %s', resolved.server.executable))
            end
            return false
        end

        state.childId = childId
        note(string.format('started %s (child %d)', resolved.server.executable, childId))
    else
        notifyPhase(callbacks, tr('Waiting for the server...'))
    end

    -- One repeating timer, cancelled in stop(); chaining one-shot events is
    -- easy to drop a link in.
    state.pollEvent = cycleEvent(LocalLauncher.poll, POLL_INTERVAL)
    LocalLauncher.poll()
    return true
end

local function stopPolling()
    if state and state.pollEvent then
        removeEvent(state.pollEvent)
        state.pollEvent = nil
    end
end

function LocalLauncher.poll()
    local ok, failure = pcall(LocalLauncher.pollOnce)
    if not ok then
        note('poll failed: ' .. tostring(failure))
        LocalLauncher.fail(tr('Internal error while waiting for the server: %s', tostring(failure)))
    end
end

function LocalLauncher.pollOnce()
    if not state or not state.pollEvent then
        return
    end

    local elapsed = now() - state.startedAt

    if state.childId ~= 0 and not g_platform.isChildProcessRunning(state.childId) then
        -- It exited; a record it managed to write explains why.
        local record = readJsonFile(state.readyPath)
        local message = (record and record.message) or
                            tr('The server stopped while starting up. Check its log for details.')
        LocalLauncher.fail(message)
        return
    end

    local record = readJsonFile(state.readyPath)
    if record and record.token == state.token then
        if record.status == 'error' then
            LocalLauncher.fail(record.message or tr('The server failed to start.'))
            return
        end

        if record.status == 'ready' then
            state.ready = record
            -- Stop polling but keep the state, so the child is still tracked.
            stopPolling()
            note(string.format('ready on port %s', tostring(record.httpPort)))
            if state.callbacks.onReady then
                state.callbacks.onReady(record)
            end
            return
        end
    end

    if elapsed > state.resolved.server.readyTimeoutMs then
        LocalLauncher.fail(tr('The server did not become ready in time.'))
        return
    end

    -- One message per second rather than one per poll.
    if elapsed > 2000 and elapsed - (state.lastPhaseAt or 0) >= 1000 then
        state.lastPhaseAt = elapsed
        notifyPhase(state.callbacks, tr('Loading the map... (%ds)', math.floor(elapsed / 1000)))
    end
end

function LocalLauncher.fail(message)
    local callbacks = state and state.callbacks or {}
    LocalLauncher.stop()

    g_logger.error('[localserver] ' .. message)
    if callbacks.onError then
        callbacks.onError(message)
    end
end

function LocalLauncher.stop()
    if not state then
        return
    end

    local current = state
    state = nil

    if current.pollEvent then
        removeEvent(current.pollEvent)
        current.pollEvent = nil
    end

    if current.childId ~= 0 then
        g_logger.info(string.format('[localserver] Stopping the server (child %d)', current.childId))
        g_platform.terminateChildProcess(current.childId)
    end

    if not current.resolved.server.readyFile then
        removeFile(current.readyPath)
    end
end

-- Fill the login form from the session and the server's own ready record, then
-- log in. The ready record is authoritative for the port: the server reports
-- what it actually bound.
function LocalLauncher.login(session, ready)
    local account = session.account or {}
    local host = '127.0.0.1'
    local port = ready and ready.httpPort or (session.server and session.server.ports and
                    session.server.ports.http) or 8080

    local protocol = tonumber(session.protocol) or 1310

    -- The enter-game form stores credentials encrypted, and its setters
    -- decrypt what they are given, so plain text would arrive empty.
    local encryptedAccount = g_crypt.encrypt(account.name or '1')
    local encryptedPassword = g_crypt.encrypt(account.password or '1')

    g_settings.set('host', host)
    g_settings.set('port', port)
    g_settings.set('httpLogin', true)
    g_settings.set('client-version', protocol)

    EnterGame.setServer(host, port, protocol)
    EnterGame.setHttpLogin(true)
    EnterGame.setAccountName(encryptedAccount)
    EnterGame.setPassword(encryptedPassword)

    -- Picked up by client_entergame once the character list arrives.
    LocalLauncher.pendingLogin = true
    LocalLauncher.pendingCharacter = (account.character and account.character ~= '') and account.character or nil
    EnterGame.doLogin()
end

-- Pick the session's character once the list arrives.
function LocalLauncher.selectCharacter()
    local name = LocalLauncher.pendingCharacter
    LocalLauncher.pendingCharacter = nil
    if not name then
        return false
    end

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

    g_logger.warning('[localserver] Character not found in the list: ' .. name)
    return false
end
