--[[ Every CRUD operation on a local test session, with no GUI and no client.

  Run it through dev_tools/session_crud_test.py, which finds luajit in the
  vcpkg tree and passes the modules directory as the first argument.

  The launcher's store, list and editor are Lua, and the only things they touch
  that a script cannot are the widget tree and the virtual file system. Both are
  stubbed below - ordered children, real focus events, an in-memory filesystem -
  so the real modules run against them unmodified.

  What this exists to catch: sessions that overwrite each other's files, and an
  edit that reaches a session other than the selected one. Both shipped, and
  both stay invisible until someone has several sessions configured.
]]

local MOD = (arg[1] or '../src_client/modules'):gsub('[/\\]$', '') .. '/'

dofile(MOD .. 'corelib/table.lua')
dofile(MOD .. 'corelib/string.lua')
dofile(MOD .. 'corelib/json.lua')

local failures = 0

local function fail(message)
    failures = failures + 1
    print('FAIL: ' .. message)
end

local function check(name, got, expected)
    if tostring(got) ~= tostring(expected) then
        fail(name .. ': got "' .. tostring(got) .. '", expected "' .. tostring(expected) .. '"')
        return false
    end
    return true
end

-- ---------------------------------------------------------------- filesystem

local files = {}

g_resources = {
    getWorkDir = function() return 'E:/game/' end,
    directoryExists = function(dir)
        for path in pairs(files) do
            if path:sub(1, #dir + 1) == dir .. '/' then
                return true
            end
        end
        return false
    end,
    makeDir = function() return true end,
    fileExists = function(path) return files[path] ~= nil end,
    readFileContents = function(path) return files[path] end,
    writeFileContents = function(path, contents)
        files[path] = contents
        return true
    end,
    deleteFile = function(path)
        files[path] = nil
        return true
    end,
    listDirectoryFiles = function(dir)
        local names = {}
        for path in pairs(files) do
            local name = path:match('^' .. dir:gsub('(%W)', '%%%1') .. '/(.+)$')
            if name and not name:find('/') then
                table.insert(names, name)
            end
        end
        table.sort(names)
        return names
    end,
    -- physfs-backed; probing a client folder is not what these tests exercise.
    addSearchPath = function() return false end,
    removeSearchPath = function() return true end,
}

-- A snapshot of the stored files, to prove an operation touched only one.
local function snapshot()
    local copy = {}
    for path, contents in pairs(files) do
        copy[path] = contents
    end
    return copy
end

local function assertOnlyChanged(label, before, changedPaths)
    local expected = {}
    for _, path in ipairs(changedPaths) do
        expected[path] = true
    end

    for path, contents in pairs(files) do
        if before[path] == nil then
            if not expected[path] then
                fail(label .. ': unexpected new file ' .. path)
            end
        elseif before[path] ~= contents and not expected[path] then
            fail(label .. ': ' .. path .. ' changed but should not have')
        end
    end
    for path in pairs(before) do
        if files[path] == nil and not expected[path] then
            fail(label .. ': ' .. path .. ' was removed but should not have been')
        end
    end
end

-- ------------------------------------------------------------------- widgets

--[[ The ids the real .otui files declare.

  The stub cannot parse otui, so widgets are created on demand - which would
  silently invent a `clientDirRow` for a module (or a test) that meant
  `clientDir`, and the test would then pass while the product read an empty
  field. Anything asked for that no layout declares is a mistake, so say so.
]]
local KNOWN_IDS = { fields = true }

for _, name in ipairs({ 'localserver', 'sessioneditor' }) do
    local handle = assert(io.open(MOD .. 'client_localserver/' .. name .. '.otui', 'r'))
    for line in handle:lines() do
        local id = line:match('^%s*id:%s*([%w_]+)%s*$')
        if id then
            KNOWN_IDS[id] = true
        end
    end
    handle:close()
end

local Widget = {}
Widget.__index = Widget

local function widget(id, style)
    return setmetatable({
        id = id,
        style = style,
        order = {},
        byId = {},
        text = '',
        checked = false,
        options = {},
        events = {},
    }, Widget)
end

function Widget:getId() return self.id end

function Widget:getChildById(id)
    if not self.byId[id] then
        if not KNOWN_IDS[id] then
            error('no widget id "' .. tostring(id) .. '" in any .otui layout', 2)
        end
        local child = widget(id)
        child.parent = self
        self.byId[id] = child
        table.insert(self.order, child)
    end
    return self.byId[id]
end

function Widget:addChild(child)
    child.parent = self
    table.insert(self.order, child)
    if child.id then
        self.byId[child.id] = child
    end
    return child
end

function Widget:getChildren()
    local out = {}
    for _, child in ipairs(self.order) do
        table.insert(out, child)
    end
    return out
end

function Widget:getChildCount() return #self.order end
function Widget:getFirstChild() return self.order[1] end
function Widget:getFocusedChild() return self.focused end

function Widget:focusChild(child)
    self.focused = child
    local handler = self.events.onChildFocusChange
    if handler then
        handler(self, child)
    end
end

function Widget:destroyChildren()
    self.order, self.byId, self.focused = {}, {}, nil
end

-- A real UITextEdit fires onTextChange on every setText, including the ones a
-- window performs while filling itself in. A stub that stays silent lets a
-- window get away with reading state its own events have already changed.
function Widget:setText(text)
    self.text = tostring(text)
    if self.onTextChange then
        self.onTextChange(self, self.text)
    end
end

function Widget:getText() return self.text end
function Widget:setChecked(value) self.checked = value and true or false end
function Widget:isChecked() return self.checked end

-- UIComboBox, as corelib implements it: the first option added becomes the
-- current one, options are matched on their text with ==, and setCurrentOption
-- does nothing whatsoever when nothing matches - the option shown before stays.
function Widget:addOption(text, data)
    table.insert(self.options, { text = text, data = data })
    if #self.options == 1 then
        self.currentIndex = 1
        self:setText(text)
    end
end

function Widget:setCurrentOption(text, dontSignal)
    for index, option in ipairs(self.options) do
        if option.text == text and self.currentIndex ~= index then
            self.currentIndex = index
            self:setText(text)
            if not dontSignal and self.onOptionChange then
                self.onOptionChange(self, text, option.data)
            end
            return
        end
    end
end
function Widget:setPlaceholder() end
function Widget:setColor() end
function Widget:setEnabled() end
function Widget:setTooltip() end
function Widget:setOn() end
function Widget:show() self.visible = true end
function Widget:hide() self.visible = false end
function Widget:isVisible() return self.visible == true end
function Widget:raise() end
function Widget:focus() end
function Widget:destroy() end

local windows = {}

g_ui = {
    displayUI = function(name)
        windows[name] = widget(name)
        return windows[name]
    end,
    createWidget = function(style, parent)
        return parent:addChild(widget(nil, style))
    end,
}

-- Plain tables are connected to as well (g_game), so make room on the fly.
function connect(target, handlers)
    target.events = target.events or {}
    for event, handler in pairs(handlers) do
        target.events[event] = handler
    end
end

function disconnect(target, handlers)
    target.events = target.events or {}
    for event in pairs(handlers) do
        target.events[event] = nil
    end
end

-- --------------------------------------------------------------- other stubs

g_logger = {
    error = function(message) print('[error] ' .. message) end,
    warning = function() end,
    info = function() end,
    debug = function() end,
}
g_game = { isOnline = function() return false end }
g_settings = { getString = function() return '' end, set = function() end }

tr = function(text, ...)
    if select('#', ...) > 0 then
        return string.format(text, ...)
    end
    return text
end

displayErrorBox = function(_, message) print('[errorbox] ' .. tostring(message)) end

--[[ Confirmations are answered by the test, not by the stub.

  The real box is returned first and clicked later; callers close it through
  the upvalue holding that return value, so a stub that fired the callback
  before returning would crash on a nil box instead of testing anything.
]]
local pendingBox

displayGeneralBox = function(_, _, buttons)
    local box = widget('confirm')
    box.buttons = buttons
    pendingBox = box
    return box
end

local function answer(text)
    local box = pendingBox
    pendingBox = nil
    if not box then
        fail('no confirmation box to answer with "' .. text .. '"')
        return
    end
    for _, button in ipairs(box.buttons) do
        if button.text == text then
            button.callback()
            return
        end
    end
    fail('no "' .. text .. '" button on the confirmation box')
end

LocalLauncher = { stop = function() end, start = function() end }

dofile(MOD .. 'client_localserver/session.lua')
dofile(MOD .. 'client_localserver/sessioneditor.lua')
dofile(MOD .. 'client_localserver/localserver.lua')

-- Launching is the session smoke test's job, not this one.
LocalServer.applyStartupSession = function() end
LocalServer.launch = function() end

SessionEditor.init()
LocalServer.init()

local editorWindow = windows['sessioneditor']
local listWindow = windows['localserver']

-- ---------------------------------------------------------------- the helpers

local function fields()
    return editorWindow:getChildById('fields')
end

local function setField(row, child, value)
    fields():getChildById(row):getChildById(child):setText(tostring(value))
end

local function getField(row, child)
    return fields():getChildById(row):getChildById(child):getText()
end

local function setVersion(version)
    fields():getChildById('versionRow'):getChildById('assetVersion'):setCurrentOption(version)
end

-- Fill the editor the way a person would, then press Save.
local function typeSession(name, version, dir)
    setField('nameRow', 'name', name)
    setVersion(version)
    setField('clientDir', 'value', dir)
    setField('clientDat', 'value', dir .. '/Tibia.dat')
    setField('clientSpr', 'value', dir .. '/Tibia.spr')
    setField('serverMap', 'value', dir .. '/world.otbm')
    setField('serverExecutable', 'value', '${CLIENT}/tfs_server/tfs.exe')
    setField('accountRow', 'accountCharacter', 'Char' .. version)
    return SessionEditor.save()
end

local function sessionList()
    return listWindow:getChildById('sessions')
end

local function rowFor(id)
    for _, row in ipairs(sessionList():getChildren()) do
        if row.session and row.session.id == id then
            return row
        end
    end
    return nil
end

-- Select a session in the list the way a click does.
local function pick(id)
    local row = rowFor(id)
    if not row then
        fail('no row for session ' .. id)
        return false
    end
    sessionList():focusChild(row)

    local selected = LocalServer.selected()
    if not selected or selected.id ~= id then
        fail('selected() returned ' .. tostring(selected and selected.id) .. ', expected ' .. id)
        return false
    end
    return true
end

local function pickAndEdit(id)
    if not pick(id) then
        return false
    end
    LocalServer.editSelected()
    return true
end

local function stored(id)
    for _, session in ipairs(LocalSession.list()) do
        if session.id == id then
            return session
        end
    end
    return nil
end

local function describeStore()
    local names = {}
    for _, session in ipairs(LocalSession.list()) do
        table.insert(names, string.format('%s[%s/%s]', session.id, session.name,
            tostring(session.client and session.client.assetVersion)))
    end
    return table.concat(names, ' ')
end

-- ----------------------------------------------------------------- the tests

print('--- create')

-- init() writes a default session into an empty store; start from a clean one.
files = {}

local WANT = {
    { name = '740', version = 740, dir = 'E:/clients/Tibia740' },
    { name = '800', version = 800, dir = 'E:/clients/Tibia800' },
    { name = '1098', version = 1098, dir = 'E:/clients/Tibia1098' },
}

local created = {}
for _, want in ipairs(WANT) do
    LocalServer.show()
    LocalServer.newSession()
    local session = typeSession(want.name, want.version, want.dir)
    if not session then
        fail('creating ' .. want.name .. ' did not save')
    else
        table.insert(created, session.id)
    end
end

check('sessions stored', #LocalSession.list(), 3)

for index, want in ipairs(WANT) do
    local id = created[index]
    local session = id and stored(id)
    if not session then
        fail('session ' .. want.name .. ' is not in the store')
    else
        check(want.name .. ' name', session.name, want.name)
        check(want.name .. ' version', session.client.assetVersion, want.version)
        check(want.name .. ' dir', session.client.dir, want.dir)
        check(want.name .. ' dat', session.client.dat, want.dir .. '/Tibia.dat')
        check(want.name .. ' map', session.server.map, want.dir .. '/world.otbm')
        check(want.name .. ' character', session.account.character, 'Char' .. want.version)
    end
end

local seen = {}
for _, id in ipairs(created) do
    if seen[id] then
        fail('two sessions share the id ' .. id)
    end
    seen[id] = true
end
print('store: ' .. describeStore())

print('--- read an existing session back into the editor')

LocalServer.show()
if pickAndEdit(created[2]) then
    check('editor title', editorWindow.text, 'Edit session: 800')
    check('editor name', getField('nameRow', 'name'), '800')
    check('editor version', getField('versionRow', 'assetVersion'), '800')
    check('editor dir', getField('clientDir', 'value'), 'E:/clients/Tibia800')
    check('editor map', getField('serverMap', 'value'), 'E:/clients/Tibia800/world.otbm')
    check('editor character', getField('accountRow', 'accountCharacter'), 'Char800')
end

print('--- filling a second session leaves the first one alone')

--[[ Reported against the real client: set 1098 up, then pick 740 and give it
  740 paths, then open 1098 again and it holds 740 paths. open() filled the
  fields one at a time and every write fired onFieldChange, which collected all
  of them back, so the session being opened took on the values of the session
  opened before it - field by field, in whatever order pairs() happened to use.
]]
LocalServer.show()
if pickAndEdit(created[3]) then
    typeSession('1098', 1098, 'E:/clients/Tibia1098')
end

LocalServer.show()
if pickAndEdit(created[1]) then
    check('740 opens on its own dir', getField('clientDir', 'value'), 'E:/clients/Tibia740')
    typeSession('740', 740, 'E:/clients/Tibia740')
end

LocalServer.show()
if pickAndEdit(created[3]) then
    check('1098 reopened version', getField('versionRow', 'assetVersion'), '1098')
    check('1098 reopened dir', getField('clientDir', 'value'), 'E:/clients/Tibia1098')
    check('1098 reopened dat', getField('clientDat', 'value'), 'E:/clients/Tibia1098/Tibia.dat')
    check('1098 reopened spr', getField('clientSpr', 'value'), 'E:/clients/Tibia1098/Tibia.spr')
    check('1098 reopened map', getField('serverMap', 'value'), 'E:/clients/Tibia1098/world.otbm')
    check('1098 reopened character', getField('accountRow', 'accountCharacter'), 'Char1098')
    SessionEditor.hide()
end

local kept = stored(created[3])
if not kept then
    fail('session 1098 is no longer in the store')
else
    check('1098 on disk version', kept.client.assetVersion, 1098)
    check('1098 on disk dir', kept.client.dir, 'E:/clients/Tibia1098')
    check('1098 on disk map', kept.server.map, 'E:/clients/Tibia1098/world.otbm')
    check('1098 on disk character', kept.account.character, 'Char1098')
end

print('--- update reaches only the selected session')

local before = snapshot()
LocalServer.show()
if pickAndEdit(created[2]) then
    setField('clientDir', 'value', 'E:/clients/Tibia860')
    setVersion(860)
    setField('nameRow', 'name', '860 renamed')
    local saved = SessionEditor.save()
    check('update kept the id', saved and saved.id, created[2])
end

assertOnlyChanged('update', before, { LocalSession.path(created[2]) })

local first, third = stored(created[1]), stored(created[3])
if first then
    check('740 version after editing 800', first.client.assetVersion, 740)
    check('740 dir after editing 800', first.client.dir, 'E:/clients/Tibia740')
    check('740 name after editing 800', first.name, '740')
end
if third then
    check('1098 version after editing 800', third.client.assetVersion, 1098)
    check('1098 dir after editing 800', third.client.dir, 'E:/clients/Tibia1098')
end
local second = stored(created[2])
if second then
    check('800 version after the edit', second.client.assetVersion, 860)
    check('800 dir after the edit', second.client.dir, 'E:/clients/Tibia860')
end
print('store: ' .. describeStore())

print('--- a cancelled edit changes nothing')

before = snapshot()
LocalServer.show()
if pickAndEdit(created[1]) then
    setField('clientDir', 'value', 'E:/wrong')
    setVersion(1310)
    SessionEditor.hide()
end
assertOnlyChanged('cancel', before, {})

local cancelled = stored(created[1])
if cancelled then
    check('740 dir after cancelling', cancelled.client.dir, 'E:/clients/Tibia740')
    check('740 version after cancelling', cancelled.client.assetVersion, 740)
end

-- The list holds sessions in memory too, and a cancelled edit must not reach them.
LocalServer.show()
local listed = rowFor(created[1])
if listed then
    check('740 dir in the list after cancelling', listed.session.client.dir, 'E:/clients/Tibia740')
end

print('--- duplicate')

before = snapshot()
local firstCopy, secondCopy

LocalServer.show()
if pick(created[1]) then
    LocalServer.duplicateSelected()
    firstCopy = SessionEditor.save()
end

LocalServer.show()
if pick(created[1]) then
    LocalServer.duplicateSelected()
    secondCopy = SessionEditor.save()
end

if not firstCopy or not secondCopy then
    fail('duplicating did not save')
else
    if firstCopy.id == secondCopy.id then
        fail('duplicating twice reused the id ' .. firstCopy.id)
    end
    check('sessions after duplicating twice', #LocalSession.list(), 5)
    check('first copy version', firstCopy.client.assetVersion, 740)
    check('second copy version', secondCopy.client.assetVersion, 740)
    assertOnlyChanged('duplicate', before,
        { LocalSession.path(firstCopy.id), LocalSession.path(secondCopy.id) })

    local original = stored(created[1])
    if original then
        check('740 name after duplicating', original.name, '740')
        check('740 dir after duplicating', original.client.dir, 'E:/clients/Tibia740')
    end

    -- Editing a copy must not reach the session it was copied from.
    LocalServer.show()
    if pickAndEdit(secondCopy.id) then
        setField('clientDir', 'value', 'E:/clients/Copy')
        setVersion(1281)
        SessionEditor.save()
    end

    local untouched = stored(created[1])
    if untouched then
        check('740 dir after editing its copy', untouched.client.dir, 'E:/clients/Tibia740')
        check('740 version after editing its copy', untouched.client.assetVersion, 740)
    end
    local otherCopy = stored(firstCopy.id)
    if otherCopy then
        check('first copy dir after editing the second', otherCopy.client.dir, 'E:/clients/Tibia740')
    end
end
print('store: ' .. describeStore())

print('--- delete')

before = snapshot()
LocalServer.show()
if pick(created[3]) then
    LocalServer.deleteSelected()
    answer('Delete')
end

if files[LocalSession.path(created[3])] ~= nil then
    fail('deleting left ' .. LocalSession.path(created[3]) .. ' behind')
end
assertOnlyChanged('delete', before, { LocalSession.path(created[3]) })
if stored(created[1]) == nil then
    fail('deleting 1098 removed 740 as well')
end
if stored(created[2]) == nil then
    fail('deleting 1098 removed 800 as well')
end
print('store: ' .. describeStore())

print('--- each session plans its own database')

do
    local seenDb = {}
    for _, session in ipairs(LocalSession.list()) do
        local plan = LocalSession.validate(session)
        local db = plan.server.database
        if not db or db == '' then
            fail(session.id .. ' plans no database, so every session shares one')
        elseif seenDb[db] then
            fail(session.id .. ' and ' .. seenDb[db] .. ' both plan the database ' .. db)
        else
            seenDb[db] = session.id
        end
    end
end

print('--- the selection survives a save')

LocalServer.show()
if pickAndEdit(created[1]) then
    SessionEditor.save()
    local focused = sessionList():getFocusedChild()
    check('selection after saving', focused and focused.session and focused.session.id, created[1])
end

if failures > 0 then
    print(failures .. ' check(s) failed')
    os.exit(1)
end
print('all checks passed')
