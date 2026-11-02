--[[ Exercises the session store and the editor's open -> collect round trip
  with no GUI and no client, using stub widgets.

  Run it through dev_tools/session_editor_test.py, which finds luajit in the
  vcpkg tree and passes the modules directory as the first argument.

  It covers the failures that actually shipped: two sessions created at the
  default name writing the same file, and an edit coming back with blank
  fields - both of which look like data loss to whoever is using the launcher.
]]
local MOD = (... or arg[1] or '../src_client/modules') .. '/'
dofile(MOD .. 'corelib/table.lua')
dofile(MOD .. 'corelib/string.lua')
dofile(MOD .. 'corelib/json.lua')

-- in-memory virtual filesystem
local files = {}
g_resources = {
    getWorkDir = function() return 'E:/Github/forgottenserver/game/' end,
    directoryExists = function() return true end,
    makeDir = function() return true end,
    fileExists = function(p) return files[p] ~= nil end,
    readFileContents = function(p) return files[p] end,
    writeFileContents = function(p, c) files[p] = c; return true end,
    -- physfs-backed; probeAssets just reports it cannot mount, which the
    -- round trip does not depend on.
    addSearchPath = function() return false end,
    removeSearchPath = function() return true end,
    listDirectoryFiles = function(dir)
        local out = {}
        for p in pairs(files) do
            local name = p:match('^' .. dir:gsub('%-','%%-') .. '/(.+)$')
            if name then table.insert(out, name) end
        end
        table.sort(out)
        return out
    end,
}
g_logger = { error = function(m) print('[err] ' .. m) end, info = print, warning = print, debug = function() end }
g_game = { isOnline = function() return false end }
g_platform = { fileExists = function() return true end, isDirectory = function() return true end }
tr = function(s) return s end
displayErrorBox = function(a, b) print('[box] ' .. tostring(b)) end

-- stub widget tree: every getChildById hands back another stub
local Widget = {}
Widget.__index = Widget
local function widget(id)
    return setmetatable({ id = id, children = {}, text = '', checked = false, options = {} }, Widget)
end
function Widget:getChildById(id)
    if not self.children[id] then self.children[id] = widget(id) end
    return self.children[id]
end
function Widget:getChildren() local t = {} for _, c in pairs(self.children) do table.insert(t, c) end return t end
function Widget:getFocusedChild() return self.focused end
function Widget:focusChild(c) self.focused = c end
function Widget:destroyChildren() self.children = {}; self.focused = nil end
function Widget:setText(t) self.text = tostring(t) end
function Widget:getText() return self.text end
function Widget:setChecked(v) self.checked = v end
function Widget:isChecked() return self.checked end
function Widget:addOption(o) table.insert(self.options, o) end
function Widget:setCurrentOption(o) self.text = tostring(o) end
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
editorWindow = nil
g_ui = { displayUI = function() editorWindow = widget('window'); return editorWindow end, createWidget = function(_, parent)
    local w = widget('row' .. tostring(#parent:getChildren() + 1))
    parent.children[w.id] = w
    return w
end }

dofile(MOD .. 'client_localserver/session.lua')

LocalServer = {
    assetVersions = function() return { 740, 800, 1310 } end,
    refresh = function() end,
    show = function() end,
}

dofile(MOD .. 'client_localserver/sessioneditor.lua')
SessionEditor.init()
-- The real validate() runs: it only reads, and the round trip is what matters.

local function fail(msg) print('FAIL: ' .. msg); os.exit(1) end

-- 1. two sessions created at the default name must not share a file
local a = LocalSession.template()
a.name = LocalSession.uniqueName(a.name)
SessionEditor.open(a, true)
local sa = SessionEditor.save()

local b = LocalSession.template()
b.name = LocalSession.uniqueName(b.name)
SessionEditor.open(b, true)
local sb = SessionEditor.save()

if sa.id == sb.id then fail('two new sessions share the id ' .. sa.id) end
if #LocalSession.list() ~= 2 then fail('expected 2 stored sessions, got ' .. #LocalSession.list()) end
print('new sessions distinct: ' .. sa.id .. ' / ' .. sb.id .. ', names ' .. sa.name .. ' / ' .. sb.name)

-- 2. a configured session, saved, then re-opened for editing must come back whole
local cfg = LocalSession.template()
cfg.name = 'Tibia 8.00'
cfg.client.dir = 'E:/clients/Tibia800'
cfg.client.dat = 'E:/clients/Tibia800/Tibia.dat'
cfg.client.spr = 'E:/clients/Tibia800/Tibia.spr'
cfg.client.assetVersion = 800
cfg.server.executable = '${CLIENT}/tfs_server/tfs.exe'
cfg.server.map = 'E:/clients/Tibia800/Tibia74.otbm'
cfg.server.ports = { game = 7272, status = 7271, http = 8081 }
cfg.account = { name = 'me', password = 'pw', character = 'Druid' }
SessionEditor.open(cfg, true)
local saved = SessionEditor.save()
print('configured session saved as ' .. saved.id)

local stored
for _, s in ipairs(LocalSession.list()) do if s.id == saved.id then stored = s end end
if not stored then fail('saved session missing from the list') end

SessionEditor.open(stored, false)
local round = SessionEditor.collect()

local checks = {
    { 'id', round.id, saved.id },
    { 'name', round.name, 'Tibia 8.00' },
    { 'client.dir', round.client.dir, cfg.client.dir },
    { 'client.dat', round.client.dat, cfg.client.dat },
    { 'client.spr', round.client.spr, cfg.client.spr },
    { 'client.assetVersion', round.client.assetVersion, 800 },
    { 'server.executable', round.server.executable, cfg.server.executable },
    { 'server.map', round.server.map, cfg.server.map },
    { 'ports.game', round.server.ports.game, 7272 },
    { 'ports.http', round.server.ports.http, 8081 },
    { 'account.name', round.account.name, 'me' },
    { 'account.character', round.account.character, 'Druid' },
}
for _, c in ipairs(checks) do
    if tostring(c[2]) ~= tostring(c[3]) then
        fail('edit lost ' .. c[1] .. ': got "' .. tostring(c[2]) .. '", expected "' .. tostring(c[3]) .. '"')
    end
end
print('edit round trip preserved all ' .. #checks .. ' fields')

-- 3. saving the edit must not create a second file
local before = #LocalSession.list()
SessionEditor.save()
if #LocalSession.list() ~= before then fail('saving an edit changed the session count') end
print('saving an edit reused the same file (' .. before .. ' sessions)')

-- 4. the title has to say which mode the editor is in, so an existing session
-- with empty fields is not mistaken for the new-session dialog
SessionEditor.open(stored, false)
if editorWindow.text ~= 'Edit session: Tibia 8.00' then
    fail('edit title reads "' .. editorWindow.text .. '"')
end
SessionEditor.open(LocalSession.template(), true)
if editorWindow.text ~= 'New session' then
    fail('new title reads "' .. editorWindow.text .. '"')
end
print('titles distinguish edit from new')

print('all checks passed')
