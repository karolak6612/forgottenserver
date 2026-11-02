-- Session list: pick a session, check it, launch it, log in.

LocalServer = {}

local window
local sessionList
local details
local sessions = {}
local progressBox

local ASSET_VERSIONS = { 740, 750, 755, 760, 770, 780, 790, 800, 810, 820, 830, 840, 850, 860, 870, 900, 910, 920, 940,
                         960, 980, 1000, 1020, 1050, 1076, 1098, 1100, 1281, 1310 }

function LocalServer.assetVersions()
    return ASSET_VERSIONS
end

local function clearDetails()
    details:destroyChildren()
end

local function addDetail(text, colour)
    local label = g_ui.createWidget('SessionCheck', details)
    label:setText(text)
    if colour then
        label:setColor(colour)
    end
    return label
end

local function shorten(path, limit)
    if not path then
        return tr('(server default)')
    end
    limit = limit or 54
    if #path <= limit then
        return path
    end
    return '...' .. path:sub(#path - limit + 4)
end

local function describe(session)
    clearDetails()

    if not session then
        window:getChildById('detailName'):setText(tr('No session selected'))
        return
    end

    window:getChildById('detailName'):setText(session.name or session.id)

    local report = LocalSession.validate(session)
    local assets = report.assets
    local server = report.server or {}

    local function mark(ok)
        return ok and '#44cc66' or '#ff6666'
    end

    if assets then
        addDetail(string.format('%s  %s', tr('assets:'), shorten(assets.dir or assets.dat)),
            mark(assets.dat ~= nil and assets.spr ~= nil))
        addDetail(string.format('%s  %s', tr('asset version:'), tostring(assets.assetVersion)),
            mark((assets.assetVersion or 0) > 0))
    else
        -- No client paths set: the installed data/things/<version>/ pack is used.
        addDetail(string.format('%s  %s', tr('assets:'), tr('installed client packs')), mark(true))
        addDetail(string.format('%s  %s', tr('asset version:'), tr('client setting')), mark(true))
    end
    addDetail(string.format('%s  %s', tr('server:'), shorten(server.executable)), mark(server.executable ~= nil))
    addDetail(string.format('%s  %s', tr('items.otb:'), shorten(server.paths and server.paths.itemsOtb)))
    addDetail(string.format('%s  %s', tr('items.xml:'), shorten(server.paths and server.paths.itemsXml)))
    addDetail(string.format('%s  %s', tr('map:'), shorten(server.paths and server.paths.map)))
    addDetail(string.format('%s  %d / %d / %d', tr('ports:'), server.ports.game, server.ports.status,
        server.ports.http))
    addDetail(string.format('%s  %s', tr('login:'), (session.account and session.account.name or '1') ..
        ((session.account and session.account.character or '') ~= '' and
            (' > ' .. session.account.character) or '')))
    addDetail(string.format('%s  %d', tr('protocol:'), report.protocol or 1310))

    if #report.warnings > 0 then
        addDetail('')
        for _, warning in ipairs(report.warnings) do
            addDetail(tr('note: ') .. warning, '#e0c060')
        end
    end

    if #report.errors > 0 then
        addDetail('')
        for _, problem in ipairs(report.errors) do
            addDetail('! ' .. problem, '#ff6666')
        end
    end

    window:getChildById('buttonLaunch'):setEnabled(report.ok)
end

function LocalServer.selected()
    local widget = sessionList:getFocusedChild()
    return widget and widget.session or nil
end

--[[ Rebuild the list, keeping the selection on `keepId`.

  The rows are destroyed and remade, so without this the selection snaps back
  to whichever session sorts first - which after saving means the row you just
  edited is no longer the one selected, and the next Edit opens a different
  session than the one you were working on.
]]
function LocalServer.refresh(keepId)
    local focused = sessionList:getFocusedChild()
    keepId = keepId or (focused and focused.session and focused.session.id)

    sessions = LocalSession.list()
    sessionList:destroyChildren()

    for _, session in ipairs(sessions) do
        local row = g_ui.createWidget('SessionListRow', sessionList)
        local version = (session.client and session.client.assetVersion) or
                            LocalSession.versionFromDir(session.client and session.client.dir) or '?'
        row:setText(string.format('%s   %s', session.name or session.id, tostring(version)))
        row.session = session
    end

    local keep
    if keepId then
        for _, child in ipairs(sessionList:getChildren()) do
            if child.session and child.session.id == keepId then
                keep = child
                break
            end
        end
    end

    if keep then
        sessionList:focusChild(keep)
    elseif #sessions > 0 then
        sessionList:focusChild(sessionList:getFirstChild())
    else
        describe(nil)
    end
end

function LocalServer.init()
    window = g_ui.displayUI('localserver')
    sessionList = window:getChildById('sessions')
    details = window:getChildById('details')

    connect(sessionList, {
        onChildFocusChange = function(_, focused)
            describe(focused and focused.session or nil)
        end
    })

    connect(g_game, { onGameStart = LocalServer.onGameStart, onGameEnd = LocalServer.onGameEnd })

    -- displayUI does not reliably honour `visible: false` for this window, so
    -- hide it explicitly the way client_entergame does. It is only ever opened
    -- from the Local Server button or a --session launch.
    window:hide()

    -- A freshly deployed tree starts with no sessions; give it a working one
    -- pointing at the bundled server.
    LocalSession.ensureDefault()

    LocalServer.applyStartupSession()
end

function LocalServer.terminate()
    disconnect(g_game, { onGameStart = LocalServer.onGameStart, onGameEnd = LocalServer.onGameEnd })

    LocalLauncher.stop()

    if progressBox then
        progressBox:destroy()
        progressBox = nil
    end

    if window then
        window:destroy()
        window = nil
    end

    LocalServer = nil
end

function LocalServer.isVisible()
    return window ~= nil and window:isVisible()
end

function LocalServer.show()
    LocalServer.refresh()
    window:show()
    window:raise()
    window:focus()
end

--[[ Dismiss the session list.

  Opening this window deliberately leaves the login window alone, so closing it
  can never leave the screen empty. The guard is a safety net for the paths that
  do hide the login window (a launch): outside the game there must always be
  something on screen to act on.
]]
function LocalServer.hide()
    if window then
        window:hide()
    end

    LocalServer.ensureSomethingVisible()
end

function LocalServer.ensureSomethingVisible()
    if g_game.isOnline() or g_game.isLogging() then
        return
    end

    if LocalServer.isVisible() or (SessionEditor and SessionEditor.isVisible()) then
        return
    end

    if CharacterList and CharacterList.isVisible and CharacterList.isVisible() then
        return
    end

    EnterGame.show()
end

function LocalServer.newSession()
    local session = LocalSession.template()
    session.name = LocalSession.uniqueName(session.name)
    SessionEditor.open(session, true)
end

function LocalServer.editSelected()
    local session = LocalServer.selected()
    if session then
        SessionEditor.open(session, false)
    end
end

function LocalServer.duplicateSelected()
    local session = LocalServer.selected()
    if not session then
        return
    end

    -- Recursive, or the copy shares the client/server/account subtables with
    -- the session it was copied from and editing one would change both.
    local copy = table.recursivecopy(session)
    -- The id is the filename: '-copy' alone collides on the second duplicate,
    -- which would then overwrite the first instead of becoming its own session.
    copy.id = LocalSession.uniqueId((session.id or 'session') .. '-copy')
    copy.name = LocalSession.uniqueName((session.name or session.id) .. ' (copy)')
    SessionEditor.open(copy, true)
end

function LocalServer.deleteSelected()
    local session = LocalServer.selected()
    if not session then
        return
    end

    local confirm
    confirm = displayGeneralBox(tr('Delete session'),
        tr('Delete "%s"? The files it points at are not touched.', session.name or session.id), {
            { text = tr('Delete'), callback = function()
                LocalSession.remove(session.id)
                confirm:destroy()
                LocalServer.refresh()
            end },
            { text = tr('Cancel'), callback = function() confirm:destroy() end },
        }, nil, function() confirm:destroy() end)
end

local function closeProgress()
    if progressBox then
        progressBox:destroy()
        progressBox = nil
    end
end

--[[ Append a line to <result>.trace, when a result file was asked for.

  Each line is opened, written and closed, so the record survives a crash or a
  kill. The client's own log buffers, which makes it useless for watching a
  headless launch.
]]
local function trace(text)
    local path = LocalServer.resultFile
    if not path then
        return
    end

    local handle = io.open(path .. '.trace', 'a')
    if handle then
        handle:write(os.date('%H:%M:%S ') .. text .. '\n')
        handle:close()
    end
end

LocalServer.trace = trace

local function writeResult(fields)
    local path = LocalServer.resultFile
    if not path then
        return
    end

    local handle = io.open(path, 'w')
    if handle then
        handle:write(json.encode(fields))
        handle:close()
    else
        g_logger.warning('[localserver] Could not write ' .. path)
    end
end

-- The message box has no setMessage; its text lives in a content label.
local function setProgressText(text)
    trace('phase: ' .. tostring(text))
    if progressBox and progressBox.content then
        progressBox.content:setText(text)
    end
end

function LocalServer.launch(session)
    -- Both windows go away for the duration of the launch; every outcome below
    -- brings one of them back.
    if window then
        window:hide()
    end
    EnterGame.hide()

    local autoLogin = not session.launch or session.launch.autoLogin ~= false

    closeProgress()
    progressBox = displayCancelBox(tr('Local server'), tr('Preparing...'))
    connect(progressBox, {
        onCancel = function()
            progressBox = nil
            LocalLauncher.stop()
            -- Back to the list the launch came from.
            LocalServer.show()
        end
    })

    LocalLauncher.start(session, {
        onPhase = setProgressText,
        onReady = function(ready)
            closeProgress()
            trace(string.format('ready: port=%d map=%s', ready.httpPort, tostring(ready.map)))
            g_logger.info(string.format('[localserver] Server ready on port %d, map %s', ready.httpPort,
                tostring(ready.map)))

            if autoLogin then
                local ok, failure = pcall(LocalLauncher.login, session, ready)
                if not ok then
                    trace('login failed: ' .. tostring(failure))
                    g_logger.error('[localserver] login failed: ' .. tostring(failure))
                    writeResult({ session = session.id, online = false, error = tostring(failure) })
                    LocalServer.show()
                end
            else
                -- The server is up, but this session does not log in by itself.
                EnterGame.show()
            end
        end,
        onError = function(message)
            closeProgress()
            trace('error: ' .. tostring(message))
            writeResult({ session = session.id, online = false, error = message })

            local errorBox = displayErrorBox(tr('Local server'), message)
            -- Back to the list, so the session that failed can be fixed.
            connect(errorBox, { onOk = function() LocalServer.show() end })
        end
    })
end

function LocalServer.launchSelected()
    local session = LocalServer.selected()
    if session then
        LocalServer.launch(session)
    end
end

-- Report the result of a session launch, and write it to a file when asked.
-- A smoke test can then assert on the outcome without watching the screen.
function LocalServer.onGameStart()
    if not LocalLauncher.isRunning() then
        return
    end

    -- onGameStart fires before the first position packet is applied, so the
    -- record is written a moment later to report where the character actually is.
    scheduleEvent(LocalServer.reportOnline, 500)
end

function LocalServer.reportOnline()
    if not LocalLauncher.isRunning() or not g_game.isOnline() then
        return
    end

    local player = g_game.getLocalPlayer()
    local session = LocalLauncher.currentSession() or {}
    local position = player and player:getPosition() or {}

    g_logger.info(string.format('[localserver] SESSION ONLINE session=%s character=%s assets=%s position=%d,%d,%d',
        tostring(session.name or session.id), player and player:getName() or '?',
        tostring(g_game.getAssetVersion()), position.x or 0, position.y or 0, position.z or 0))

    trace('online: ' .. tostring(player and player:getName()))
    writeResult({
        session = session.id,
        online = true,
        character = player and player:getName() or nil,
        assetVersion = g_game.getAssetVersion(),
        protocolVersion = g_game.getClientVersion(),
        x = position.x,
        y = position.y,
        z = position.z,
    })

    if LocalServer.exitAfterLogin then
        scheduleEvent(function() g_app.exit() end, 1000)
    end
end

function LocalServer.onGameEnd()
    -- Leaving the game stops the server this session started.
    LocalLauncher.stop()
    modules.game_things.setSessionAssets(nil)

    -- Deferred so the client's own onGameEnd handling (character list, enter
    -- game) runs first and this only fills a gap it left.
    addEvent(function()
        if LocalServer then
            LocalServer.ensureSomethingVisible()
        end
    end)
end

-- Startup options: --session=<file> runs a session headlessly, and
-- --client-dir / --dat / --spr point the asset loader somewhere else without
-- needing a session file at all.
local function startupOption(name)
    local text = g_app.getStartupOptions() or ''
    local escaped = name:gsub('%-', '%%-')

    -- Quoted first, so a path with spaces survives.
    return text:match('%-%-' .. escaped .. '="([^"]+)"') or text:match('%-%-' .. escaped .. '=([^%s]+)')
end

-- Survives a module reload: the loader retries a module whose init threw, and
-- a second pass must not start a second server.
LocalServerStartupApplied = LocalServerStartupApplied or false

function LocalServer.applyStartupSession()
    if LocalServerStartupApplied then
        return
    end
    LocalServerStartupApplied = true

    -- Test hooks, used by tools/session_smoke_test.py.
    LocalServer.resultFile = startupOption('session-result')
    LocalServer.exitAfterLogin = (g_app.getStartupOptions() or ''):match('%-%-exit%-after%-login') ~= nil

    local sessionFile = startupOption('session')
    if sessionFile then
        local session, readError = LocalSession.readFile(sessionFile)
        if not session then
            g_logger.error('[localserver] ' .. tostring(readError))
            return
        end

        g_logger.info('[localserver] Launching session ' .. sessionFile)
        trace('launching ' .. sessionFile)
        -- After the login UI has had a chance to initialise.
        addEvent(function() LocalServer.launch(session) end)
        return
    end

    local dir = startupOption('client-dir')
    local dat = startupOption('dat')
    local spr = startupOption('spr')
    if not (dir or dat or spr) then
        return
    end

    local version = tonumber(startupOption('asset-version') or '') or LocalSession.versionFromDir(dir)
    if not version then
        g_logger.error('[localserver] --client-dir needs --asset-version, or a folder name ending in the version')
        return
    end

    modules.game_things.setSessionAssets({
        dir = dir,
        dat = dat,
        spr = spr,
        assetVersion = version,
    })
    g_logger.info(string.format('[localserver] Using external assets (version %d)', version))
end
