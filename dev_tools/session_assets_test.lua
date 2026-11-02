--[[ Launching a second session must load that session's assets.

  The asset loader runs off g_game's onClientVersionChange, and every local
  session logs in with the same protocol version, so that event does not fire
  on the second launch in one client process. This drives the real
  game_things/things.lua through the sequence that broke: launch 10.98, log in,
  log out, launch 7.4, log in - and asserts which files were actually read.
]]

local MOD = (arg[1] or '../src_client/modules'):gsub('[/\\]$', '') .. '/'

dofile(MOD .. 'corelib/table.lua')
dofile(MOD .. 'corelib/string.lua')

local failures = 0

local function fail(message)
    failures = failures + 1
    print('FAIL: ' .. message)
end

local function check(name, got, expected)
    if got ~= expected then
        fail(string.format('%s: got "%s", expected "%s"', name, tostring(got), tostring(expected)))
        return false
    end
    return true
end

-- ------------------------------------------------------------- the stand-ins

-- Mounted real folder -> mount point, the way PhysFS sees it.
local mounts = {}

-- Pretend every mounted folder holds Tibia.dat and Tibia.spr.
g_resources = {
    addSearchPath = function(path, _, mountPoint)
        mounts[path] = mountPoint
        return true
    end,
    removeSearchPath = function(path)
        mounts[path] = nil
        return true
    end,
    listDirectoryFiles = function(mountPoint)
        for _, mounted in pairs(mounts) do
            if mounted == mountPoint then
                return { 'Tibia.dat', 'Tibia.spr' }
            end
        end
        return {}
    end,
}

local function mountedAt(mountPoint)
    local found = {}
    for path, point in pairs(mounts) do
        if point == mountPoint then
            table.insert(found, path)
        end
    end
    table.sort(found)
    return table.concat(found, ',')
end

-- What the loaders were last told to read, and how many times.
local datLoads, sprLoads = 0, 0
local lastDat, lastSpr

g_things = {
    loadDat = function(path)
        datLoads = datLoads + 1
        lastDat = path
        return true
    end,
    loadAppearances = function() return true end,
    loadStaticData = function() return true end,
}

g_sprites = {
    loadSpr = function(path)
        sprLoads = sprLoads + 1
        lastSpr = path
        return true
    end,
}

local features = {}
local clientVersion, assetVersion = 0, 0
local online = false

GameLoadSprInsteadProtobuf = 'spr-instead-protobuf'
GameSpritesU32 = 'sprites-u32'
GameEnhancedAnimations = 'enhanced-animations'
GameIdleAnimations = 'idle-animations'
GameProficiency = 'proficiency'

local versionHandler

g_game = {
    setAssetVersion = function(version) assetVersion = version end,
    getAssetVersion = function() return assetVersion end,
    getClientVersion = function() return clientVersion end,
    isOnline = function() return online end,
    enableFeature = function(feature) features[feature] = true end,
    disableFeature = function(feature) features[feature] = false end,
    getFeature = function(feature) return features[feature] == true end,
    setClientVersion = function(version)
        -- Game::setClientVersion, faithfully: unchanged means no event at all,
        -- and a change wipes every feature flag before the event.
        if clientVersion == version then
            return
        end
        clientVersion = version
        features = {}
        if versionHandler then
            versionHandler(version)
        end
    end,
    setProtocolVersion = function() end,
}

g_settings = { getInteger = function() return 0 end }
g_logger = {
    info = function() end,
    error = function() end,
    warning = function() end,
    setLevel = function() end,
}

local errorBoxes = 0
function displayErrorBox(_, text)
    errorBoxes = errorBoxes + 1
    print('error box: ' .. tostring(text))
    return { raise = function() end, focus = function() end }
end

function addEvent(callback) callback() end
function tr(text) return text end
function resolvepath(path) return path end

Controller = {}
function Controller:new()
    return setmetatable({}, { __index = Controller })
end

function Controller:registerEvents(_, events)
    versionHandler = events.onClientVersionChange
    return self
end

-- ------------------------------------------------------------- the real thing

dofile(MOD .. 'game_things/things.lua')
ThingsLoaderController:onInit()

local SESSIONS = {
    ['1098'] = { dir = 'C:/Testy/Tibia1098', assetVersion = 1098 },
    ['740'] = { dir = 'C:/Testy/Tibia740', assetVersion = 740 },
}

-- What LocalLauncher.start() does, then what logging in does.
local function launch(name)
    setSessionAssets(SESSIONS[name])
    reloadSessionAssets()
    g_game.setClientVersion(1310) -- every session shares this protocol
end

local function logout()
    online = false
    setSessionAssets(nil)
end

-- ----------------------------------------------------------------- the tests

print('--- launch 10.98')

launch('1098')
check('dat read', lastDat, '/session/things/Tibia.dat')
check('spr read', lastSpr, '/session/things/Tibia.spr')
check('asset version', g_game.getAssetVersion(), 1098)
check('mounted folder', mountedAt('/session/things'), 'C:/Testy/Tibia1098')
check('loaded', isLoaded(), true)

local datAfterLaunch = datLoads
online = true
g_game.setClientVersion(1310)
check('logging in re-reads nothing', datLoads, datAfterLaunch)

print('--- log out, launch 7.4')

logout()
launch('740')

check('dat read again', datLoads, datAfterLaunch + 1)
check('spr read again', sprLoads, datAfterLaunch + 1)
check('asset version', g_game.getAssetVersion(), 740)
check('only the 7.4 folder is mounted', mountedAt('/session/things'), 'C:/Testy/Tibia740')
check('7.4 features: spr instead of protobuf', g_game.getFeature(GameLoadSprInsteadProtobuf), true)
check('7.4 features: no 32-bit sprite ids', g_game.getFeature(GameSpritesU32), false)
check('7.4 features: no enhanced animations', g_game.getFeature(GameEnhancedAnimations), false)

print('--- back to 10.98 a third time')

logout()
launch('1098')
check('asset version', g_game.getAssetVersion(), 1098)
check('only the 10.98 folder is mounted', mountedAt('/session/things'), 'C:/Testy/Tibia1098')
check('dat read a third time', datLoads, datAfterLaunch + 2)

print('--- relaunching the same session reads nothing again')

local datBefore = datLoads
logout()
launch('1098')
check('same session, same files', datLoads, datBefore)
check('still mounted', mountedAt('/session/things'), 'C:/Testy/Tibia1098')

check('no error boxes', errorBoxes, 0)

if failures > 0 then
    print(failures .. ' check(s) failed')
    os.exit(1)
end

print('all checks passed')
