-- Session editor: every path in one place, validated before anything starts.

SessionEditor = {}

local window
local problems
local current
local isNew = false
-- True only while open() is putting a session into the fields. Setting a text
-- field fires onTextChange, which collects every field back into `current`, so
-- without this a half-filled window would write the fields still holding the
-- session opened before straight into the session being opened.
local filling = false

--[[ id -> { label, filter, kind, hint }

  kind 'dir' uses the folder picker instead of the file picker.
  `hint` is placeholder text shown while the field is empty: these four paths
  are optional, and leaving one blank means the server loads its own file.
]]
local PATH_FIELDS = {
    clientDir = { label = 'Client folder', kind = 'dir', hint = 'folder holding Tibia.dat and Tibia.spr' },
    clientDat = { label = '.dat file', filter = 'Tibia.dat|*.dat', hint = 'found in the client folder' },
    clientSpr = { label = '.spr file', filter = 'Tibia.spr|*.spr;*.cwm', hint = 'found in the client folder' },
    serverExecutable = { label = 'Server exe', filter = 'Executable|*.exe', hint = 'tfs.exe' },
    serverItemsOtb = { label = 'items.otb', filter = 'OTB|*.otb', hint = 'optional - the server uses its own' },
    serverItemsXml = { label = 'items.xml', filter = 'XML|*.xml', hint = 'optional - the server uses its own' },
    serverMap = { label = 'Map .otbm', filter = 'OTBM map|*.otbm', hint = 'optional - the server uses its own map' },
    serverDatabase = { label = 'Database', filter = 'SQLite|*.sqlite', hint = 'optional - the server uses its own' },
}

-- Field id -> where it lives in the session table.
local FIELD_PATHS = {
    clientDir = { 'client', 'dir' },
    clientDat = { 'client', 'dat' },
    clientSpr = { 'client', 'spr' },
    serverExecutable = { 'server', 'executable' },
    serverItemsOtb = { 'server', 'itemsOtb' },
    serverItemsXml = { 'server', 'itemsXml' },
    serverMap = { 'server', 'map' },
    serverDatabase = { 'server', 'database' },
}

local function parentDir(path)
    return path:match('^(.*)[/\\][^/\\]*$')
end

local function row(id)
    return window:getChildById('fields'):getChildById(id)
end

local function rowValue(id)
    return row(id):getChildById('value'):getText()
end

local function setRowValue(id, value)
    row(id):getChildById('value'):setText(value or '')
end

local function setRowState(id, text, colour)
    local state = row(id):getChildById('state')
    state:setText(text)
    state:setColor(colour)
end

local function browse(id)
    local field = PATH_FIELDS[id]

    local picked
    if field.kind == 'dir' then
        picked = g_platform.pickFolder(tr(field.label))
    else
        picked = g_platform.pickFile(tr(field.label), field.filter)
    end

    if not picked or picked == '' then
        -- Cancelled, or no native dialog on this platform.
        return
    end

    -- A path inside the client's own tree is stored as a token, so the session
    -- keeps working when the tree is moved or renamed.
    local clientDir = (g_resources.getWorkDir() or ''):gsub('[/\\]$', '')
    if clientDir ~= '' then
        local normalised = picked:gsub('\\', '/')
        local prefix = clientDir:gsub('\\', '/')
        if normalised:lower():starts(prefix:lower() .. '/') then
            picked = '${CLIENT}/' .. normalised:sub(#prefix + 2)
        end
    end

    setRowValue(id, picked)
    SessionEditor.onFieldChange(id)
end

function SessionEditor.init()
    window = g_ui.displayUI('sessioneditor')
    problems = window:getChildById('problems')

    for id, field in pairs(PATH_FIELDS) do
        local widget = row(id)
        widget:getChildById('label'):setText(tr(field.label))
        widget:getChildById('browse').onClick = function() browse(id) end

        local value = widget:getChildById('value')
        value.onTextChange = function() SessionEditor.onFieldChange(id) end
        if field.hint then
            value:setPlaceholder(tr(field.hint))
        end
    end

    local versionBox = window:getChildById('fields'):getChildById('versionRow'):getChildById('assetVersion')
    for _, version in ipairs(LocalServer.assetVersions()) do
        versionBox:addOption(version)
    end

    -- Same reason as the session list: do not rely on `visible: false` alone.
    window:hide()
end

function SessionEditor.terminate()
    if window then
        window:destroy()
        window = nil
    end
    SessionEditor = nil
end

function SessionEditor.open(session, creating)
    -- Recursive: a shallow copy shares the client/server/account subtables
    -- with the stored session, so closing without saving would keep edits.
    current = table.recursivecopy(session)
    isNew = creating

    current.client = current.client or {}
    current.server = current.server or {}
    current.server.ports = current.server.ports or {}
    current.account = current.account or {}
    current.launch = current.launch or {}

    -- Read every value out before the first field is touched: `current` is what
    -- collect() writes to, so reading it as we go would hand later fields the
    -- values collect() has just pulled out of the fields not yet filled in.
    local values = {}
    for id, path in pairs(FIELD_PATHS) do
        values[id] = current[path[1]][path[2]] or ''
    end

    local version = tonumber(current.client.assetVersion or 0) or 0
    if version <= 0 then
        version = LocalSession.versionFromDir(current.client.dir) or 1310
    end

    filling = true

    local fields = window:getChildById('fields')
    fields:getChildById('nameRow'):getChildById('name'):setText(current.name or current.id or '')

    for id, value in pairs(values) do
        setRowValue(id, value)
    end

    fields:getChildById('versionRow'):getChildById('assetVersion'):setCurrentOption(version, false)

    local ports = fields:getChildById('portsRow')
    ports:getChildById('portGame'):setText(tostring(current.server.ports.game or 7172))
    ports:getChildById('portStatus'):setText(tostring(current.server.ports.status or 7171))
    ports:getChildById('portHttp'):setText(tostring(current.server.ports.http or 8080))

    local account = fields:getChildById('accountRow')
    account:getChildById('accountName'):setText(current.account.name or '1')
    account:getChildById('accountPassword'):setText(current.account.password or '1')
    account:getChildById('accountCharacter'):setText(current.account.character or '')

    fields:getChildById('manageServer'):setChecked(current.launch.manageServer ~= false)
    fields:getChildById('autoLogin'):setChecked(current.launch.autoLogin ~= false)

    -- The two modes have to be told apart at a glance: an existing session
    -- whose fields happen to be empty looks exactly like a blank new one.
    if isNew then
        window:setText(tr('New session'))
    else
        window:setText(tr('Edit session') .. ': ' .. (current.name or current.id or '?'))
    end
    window:show()
    window:raise()
    window:focus()

    filling = false
    SessionEditor.check()
end

function SessionEditor.isVisible()
    return window ~= nil and window:isVisible()
end

function SessionEditor.hide()
    if window then
        window:hide()
    end

    -- Always land back on the list this was opened from, so closing the editor
    -- cannot leave an empty screen.
    if LocalServer and not g_game.isOnline() then
        LocalServer.show()
    end
end

-- Picking a client folder fills in what that folder already contains; each
-- value stays editable afterwards.
function SessionEditor.onFieldChange(id)
    -- open() is still filling the window in; the fields are not a session yet.
    if filling then
        return
    end

    if id == 'clientDir' then
        local dir = rowValue('clientDir')
        if dir ~= '' then
            local probed = LocalSession.probeAssets(dir)
            if probed then
                local version = LocalSession.versionFromDir(dir)
                if version then
                    window:getChildById('fields'):getChildById('versionRow'):getChildById('assetVersion')
                        :setCurrentOption(version, false)
                end
            end

            -- Your test_clients folders keep the server files next to the
            -- assets, so offer them rather than making you browse again.
            if rowValue('serverItemsOtb') == '' and LocalSession.fileReadable(dir .. '/items.otb') then
                setRowValue('serverItemsOtb', dir .. '/items.otb')
            end
            if rowValue('serverMap') == '' then
                local found = SessionEditor.findMap(dir)
                if found then
                    setRowValue('serverMap', found)
                end
            end
        end
    end

    SessionEditor.check()
end

function SessionEditor.findMap(dir)
    local PROBE = '/session-map-probe'
    if not g_resources.addSearchPath(dir, true, PROBE) then
        return nil
    end

    local files = g_resources.listDirectoryFiles(PROBE) or {}
    g_resources.removeSearchPath(dir)

    local matches = {}
    for _, file in ipairs(files) do
        if file:lower():ends('.otbm') then
            table.insert(matches, file)
        end
    end

    -- Only auto-fill when there is no choice to make.
    if #matches == 1 then
        return dir .. '/' .. matches[1]
    end
    return nil
end

function SessionEditor.collect()
    local fields = window:getChildById('fields')

    local session = current or LocalSession.template()
    session.schema = LocalSession.SCHEMA
    session.name = fields:getChildById('nameRow'):getChildById('name'):getText()
    session.id = session.id or 'session'

    if isNew then
        -- The id is the filename, so it has to be one no stored session holds:
        -- sessions left at the default name would otherwise all be the same
        -- file, and saving a new one would wipe the one before it.
        session.id = LocalSession.uniqueId(session.name)
    end

    session.client = session.client or {}
    session.server = session.server or {}
    session.account = session.account or {}
    session.launch = session.launch or {}

    for id, path in pairs(FIELD_PATHS) do
        session[path[1]][path[2]] = rowValue(id)
    end

    session.protocol = 1310
    session.client.assetVersion =
        tonumber(fields:getChildById('versionRow'):getChildById('assetVersion'):getText()) or 0

    local ports = fields:getChildById('portsRow')
    session.server.ports = {
        game = tonumber(ports:getChildById('portGame'):getText()) or 7172,
        status = tonumber(ports:getChildById('portStatus'):getText()) or 7171,
        http = tonumber(ports:getChildById('portHttp'):getText()) or 8080,
    }

    local account = fields:getChildById('accountRow')
    session.account = {
        name = account:getChildById('accountName'):getText(),
        password = account:getChildById('accountPassword'):getText(),
        character = account:getChildById('accountCharacter'):getText(),
    }

    session.launch.manageServer = fields:getChildById('manageServer'):isChecked()
    session.launch.autoLogin = fields:getChildById('autoLogin'):isChecked()
    session.launch.readyTimeoutMs = session.launch.readyTimeoutMs or 180000

    return session
end

function SessionEditor.check()
    if not current then
        return
    end

    local session = SessionEditor.collect()
    local report = LocalSession.validate(session)

    -- Per-path marks, so a problem is visible next to the field that caused it.
    local resolved = {
        clientDir = report.assets.dir,
        clientDat = report.assets.dat,
        clientSpr = report.assets.spr,
        serverExecutable = report.server.executable,
        serverItemsOtb = report.server.paths and report.server.paths.itemsOtb,
        serverItemsXml = report.server.paths and report.server.paths.itemsXml,
        serverMap = report.server.paths and report.server.paths.map,
    }

    for id in pairs(PATH_FIELDS) do
        local typed = rowValue(id)
        if typed == '' then
            setRowState(id, '', '#808080')
        elseif id == 'clientDir' then
            setRowState(id, resolved.clientDir and report.assets.dat and 'v' or 'x',
                (resolved.clientDir and report.assets.dat) and '#44cc66' or '#ff6666')
        elseif id == 'serverDatabase' then
            -- Written on first run, so its absence is not a problem.
            setRowState(id, '', '#808080')
        else
            local ok = resolved[id] ~= nil and LocalSession.fileReadable(resolved[id])
            setRowState(id, ok and 'v' or 'x', ok and '#44cc66' or '#ff6666')
        end
    end

    problems:destroyChildren()

    for _, warning in ipairs(report.warnings) do
        local label = g_ui.createWidget('SessionCheck', problems)
        label:setText(tr('note: ') .. warning)
        label:setColor('#e0c060')
    end

    for _, problem in ipairs(report.errors) do
        local label = g_ui.createWidget('SessionCheck', problems)
        label:setText('! ' .. problem)
        label:setColor('#ff6666')
    end

    if report.ok and #report.warnings == 0 then
        local label = g_ui.createWidget('SessionCheck', problems)
        label:setText(tr('Ready to launch.'))
        label:setColor('#44cc66')
    end

    window:getChildById('buttonSaveLaunch'):setEnabled(report.ok)
    return report
end

function SessionEditor.save()
    local session = SessionEditor.collect()

    local ok, saveError = LocalSession.save(session)
    if not ok then
        displayErrorBox(tr('Session'), saveError or tr('Could not save the session.'))
        return nil
    end

    isNew = false
    current = session
    -- Keep the list on what was just saved, not on whatever sorts first.
    LocalServer.refresh(session.id)
    return session
end

function SessionEditor.saveAndLaunch()
    local report = SessionEditor.check()
    if not report or not report.ok then
        return
    end

    local session = SessionEditor.save()
    if session then
        -- Hidden directly rather than through hide(), which would bounce back
        -- to the list that launch() is about to hide again.
        if window then
            window:hide()
        end
        LocalServer.launch(session)
    end
end
