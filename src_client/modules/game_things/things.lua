ThingsLoaderController = Controller:new()

local filename = nil
local loaded = false

-- Assets that live outside the client tree (a session, or --client-dir) are
-- mounted here. Nothing is mounted for a plain launch, which keeps the
-- /data/things/<version>/ path below byte-for-byte identical to before.
local SESSION_THINGS = '/session/things'
local SESSION_SOUNDS = '/session/sounds'

local sessionAssets = nil
local mountedPaths = {}
-- What the currently loaded dat/spr came from, so a second session in the same
-- client process is noticed even when nothing else says anything changed.
local loadedKey = nil

function setFileName(name)
    filename = name
end

function isLoaded()
    return loaded
end

--[[ Point the loader at assets outside the client tree.

  assets = {
      dir = '<folder holding the dat/spr>',   -- optional
      dat = '<explicit .dat path>',           -- optional, overrides dir
      spr = '<explicit .spr/.cwm path>',      -- optional, overrides dir
      sounds = '<folder of sound catalogs>',  -- optional
      assetVersion = 740,                     -- DAT layout; required
  }

  Pass nil to go back to the installed /data/things/<version>/ packs.
]]
function setSessionAssets(assets)
    sessionAssets = assets
end

function getSessionAssets()
    return sessionAssets
end

local function unmountSessionAssets()
    for _, realPath in ipairs(mountedPaths) do
        g_resources.removeSearchPath(realPath)
    end
    mountedPaths = {}
end

local function mountAt(realPath, mountPoint)
    if not realPath or realPath == '' then
        return false
    end

    -- pushFront so session assets win over anything already installed.
    if not g_resources.addSearchPath(realPath, true, mountPoint) then
        g_logger.error(string.format('[game_things] Unable to mount %s at %s', realPath, mountPoint))
        return false
    end

    table.insert(mountedPaths, realPath)
    return true
end

local function parentDir(path)
    return path:match('^(.*)[/\\][^/\\]*$')
end

local function baseName(path)
    return path:match('([^/\\]+)$') or path
end

-- Find the single asset of a given kind in the mounted session folder. Prefers
-- the conventional Tibia.<ext>; otherwise accepts exactly one candidate rather
-- than guessing between several.
local function findMounted(extensions)
    local files = g_resources.listDirectoryFiles(SESSION_THINGS) or {}

    for _, extension in ipairs(extensions) do
        for _, file in ipairs(files) do
            if file:lower() == 'tibia' .. extension then
                return file
            end
        end
    end

    local matches = {}
    for _, file in ipairs(files) do
        for _, extension in ipairs(extensions) do
            if file:lower():ends(extension) then
                table.insert(matches, file)
            end
        end
    end

    if #matches == 1 then
        return matches[1]
    end

    if #matches == 0 then
        g_logger.error(string.format('[game_things] No %s file in the session assets', table.concat(extensions, '/')))
    else
        g_logger.error(string.format('[game_things] Ambiguous %s in the session assets (%s); name one explicitly',
                table.concat(extensions, '/'), table.concat(matches, ', ')))
    end
    return nil
end

-- Mount the session assets and return their virtual dat/spr paths, or nil to
-- fall back to the installed packs.
local function resolveSessionPaths()
    if not sessionAssets then
        -- Back to the installed packs: the previous session's folder must stop
        -- answering for /session/things.
        unmountSessionAssets()
        return nil
    end

    -- A session may carry only an asset version, meaning "render with the
    -- installed data/things/<version>/ pack". Nothing to mount in that case.
    local hasPaths = (sessionAssets.dir and sessionAssets.dir ~= '') or
                         (sessionAssets.dat and sessionAssets.dat ~= '') or
                         (sessionAssets.spr and sessionAssets.spr ~= '')
    if not hasPaths then
        unmountSessionAssets()
        return nil
    end

    unmountSessionAssets()

    local datName, sprName

    if sessionAssets.dir and sessionAssets.dir ~= '' then
        if not mountAt(sessionAssets.dir, SESSION_THINGS) then
            return nil
        end
    end

    if sessionAssets.dat and sessionAssets.dat ~= '' then
        if mountAt(parentDir(sessionAssets.dat), SESSION_THINGS) then
            datName = baseName(sessionAssets.dat)
        end
    end

    if sessionAssets.spr and sessionAssets.spr ~= '' then
        if mountAt(parentDir(sessionAssets.spr), SESSION_THINGS) then
            sprName = baseName(sessionAssets.spr)
        end
    end

    datName = datName or findMounted({ '.dat' })
    sprName = sprName or findMounted({ '.spr', '.cwm' })

    if not datName or not sprName then
        unmountSessionAssets()
        return nil
    end

    if sessionAssets.sounds and sessionAssets.sounds ~= '' then
        mountAt(sessionAssets.sounds, SESSION_SOUNDS)
    end

    return {
        dat = SESSION_THINGS .. '/' .. datName,
        spr = SESSION_THINGS .. '/' .. sprName,
        sounds = sessionAssets.sounds and SESSION_SOUNDS or nil,
    }
end

local function tryLoadDatWithFallbacks(datPath)
    if g_things.loadDat(datPath) then
        return true
    end

    local featureFlags = {
        GameSpritesU32,
        GameEnhancedAnimations,
        GameIdleAnimations
    }

    local combinations = {
        { 1 }, { 2 }, { 3 },
        { 1, 2 }, { 1, 3 }, { 2, 3 },
        { 1, 2, 3 }
    }

    for _, combo in ipairs(combinations) do
        for _, idx in ipairs(combo) do
            g_game.enableFeature(featureFlags[idx])
        end

        if g_things.loadDat(datPath) then
            return true
        end
    end

    return false
end

-- Trailing digits in a folder name, e.g. .../Tibia740 or .../clients/1098.
local function versionFromDirName(path)
    if not path or path == '' then
        return nil
    end
    return tonumber(baseName(path):match('(%d%d%d%d?)$') or '')
end

local function getAssetVersion(protocolVersion)
    if sessionAssets then
        -- The DAT carries no usable version marker and the wrong layout family
        -- renders garbage rather than failing, so this is never guessed from
        -- the protocol for external assets.
        local version = tonumber(sessionAssets.assetVersion or '') or versionFromDirName(sessionAssets.dir)
        if version and version > 0 then
            return version
        end

        g_logger.error(
            '[game_things] Session assets need an explicit assetVersion (or a folder name ending in the version).')
        return nil
    end

    local envVersion = tonumber(os.getenv('OTCLIENT_ASSET_VERSION') or '')
    if envVersion and envVersion > 0 then
        return envVersion
    end

    local configured = g_settings.getInteger('asset-version')
    if configured and configured > 0 then
        return configured
    end
    return protocolVersion
end

-- Everything that decides which files get loaded. Two launches agreeing on
-- this are looking at the same assets; anything else has to be loaded again.
local function currentKey(protocolVersion)
    local assets = sessionAssets or {}
    return table.concat({
        tostring(getAssetVersion(protocolVersion) or 0),
        filename or '',
        assets.dir or '',
        assets.dat or '',
        assets.spr or '',
        assets.sounds or '',
    }, '|')
end

local function load(version)
    local errorList = {}
    local assetVersion = getAssetVersion(version)
    if not assetVersion then
        loaded = false
        displayErrorBox(tr('Error'),
            tr('The selected client assets have no asset version. Set it in the session before launching.'))
        return
    end

    local useLegacyAssets = assetVersion < 1281
    g_game.setAssetVersion(assetVersion)

    if useLegacyAssets then
        g_game.enableFeature(GameLoadSprInsteadProtobuf)
        -- DAT animation and sprite-width features are asset-format features,
        -- not protocol features. Keep them aligned with the selected DAT.
        if assetVersion < 960 then
            g_game.disableFeature(GameSpritesU32)
        end
        if assetVersion < 1050 then
            g_game.disableFeature(GameEnhancedAnimations)
        end
        if assetVersion < 1057 then
            g_game.disableFeature(GameIdleAnimations)
        end
    else
        g_game.disableFeature(GameLoadSprInsteadProtobuf)
    end

    -- The feature flags above are reapplied every time, because setClientVersion
    -- resets them. The files are only read again when they are not the ones
    -- already in memory.
    if loaded and loadedKey == currentKey(version) then
        return
    end

    local sessionPaths = resolveSessionPaths()

    if not useLegacyAssets then
        local filePath = sessionPaths and (SESSION_THINGS .. '/') or
                             resolvepath(string.format('/data/things/%d/', assetVersion))
        if not g_things.loadAppearances(filePath) then
            errorList[#errorList + 1] = "Couldn't load assets"
        end
        if not g_things.loadStaticData(filePath) then
            errorList[#errorList + 1] = "Couldn't load staticdata"
        end
        if g_game.getFeature(GameProficiency) and not g_things.resolveProficienciesFile(filePath) then
            g_logger.warning(string.format(
                    "[game_things.load()] Couldn't load /data/things/%d/proficiencies-<hash>.json", assetVersion))
        end
    else
        local datPath, sprPath
        if sessionPaths then
            -- Mounted from outside the client tree; the names are taken as-is.
            datPath = sessionPaths.dat
            sprPath = sessionPaths.spr
        elseif filename then
            datPath = resolvepath('/data/things/' .. filename)
            sprPath = resolvepath('/data/things/' .. filename)
        else
            datPath = resolvepath('/data/things/' .. assetVersion .. '/Tibia')
            sprPath = resolvepath('/data/things/' .. assetVersion .. '/Tibia')
        end

        g_logger.setLevel(5)
        if not tryLoadDatWithFallbacks(datPath) then
            local message = tr('Unable to load dat file, please place a valid dat in \'%s.dat\'', datPath)
            errorList[#errorList + 1] = message
            g_logger.error(message)
        end
        g_logger.setLevel(1)

        if not g_sprites.loadSpr(sprPath) then
            local message = tr('Unable to load spr file, please place a valid spr in \'%s.spr\'', sprPath)
            errorList[#errorList + 1] = message
            g_logger.error(message)
        end

        -- Native legacy mode: the server uses the matching items.otb and map,
        -- so the DAT's own client IDs are the IDs sent by the server. Do not
        -- apply 13.10 appearance metadata or a 13.10-ID mapping here.
        g_logger.info(string.format('Using native legacy DAT %d', assetVersion))
    end

    loaded = #errorList == 0
    loadedKey = loaded and currentKey(version) or nil
    if loaded then
        -- loading client files was successful, try to load sounds now
        -- sound files are optional, this means that failing to load them
        -- will not block logging into game
        if g_sounds then
            local soundPath = (sessionPaths and sessionPaths.sounds) and (SESSION_SOUNDS .. '/') or
                                  resolvepath(string.format('/data/sounds/%d/', assetVersion))
            g_sounds.loadClientFiles(soundPath)
        end
        return
    end

    local messageBox = displayErrorBox(tr('Error'), table.concat(errorList, "\n"))
    addEvent(function()
        messageBox:raise()
        messageBox:focus()
    end)

    g_game.setClientVersion(0)
    g_game.setProtocolVersion(0)
end

--[[ Load this session's assets, now, whatever happened before.

  The loader otherwise only runs on onClientVersionChange, and Game::
  setClientVersion returns early when the version is unchanged. Every session
  logs in with the same protocol, so launching a second session in one client
  process fired no event at all and the first session's dat/spr stayed loaded -
  a 7.4 world drawn with 10.98 sprites and item ids.
]]
function reloadSessionAssets()
    if g_game.isOnline() then
        -- The thing types are in use; nothing may be swapped underneath them.
        return false
    end

    load(g_game.getClientVersion())
    return loaded
end

function ThingsLoaderController:onInit()
    self:registerEvents(g_game, {
        onClientVersionChange = load
    })
end
