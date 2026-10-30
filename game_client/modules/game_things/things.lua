ThingsLoaderController = Controller:new()

local filename = nil
local loaded = false

function setFileName(name)
    filename = name
end

function isLoaded()
    return loaded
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

local function getAssetVersion(protocolVersion)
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

local function load(version)
    local errorList = {}
    local assetVersion = getAssetVersion(version)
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

    if not useLegacyAssets then
        local filePath = resolvepath(string.format('/data/things/%d/', assetVersion))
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
        if filename then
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

        local mappingPath = string.format('/data/things/%d/mapping.json', assetVersion)
        if g_resources.fileExists(mappingPath) and not g_things.loadLegacyMapping(mappingPath) then
            g_logger.warning(string.format('[game_things.load()] Could not load %s', mappingPath))
        end

        if version >= 1281 then
            -- Modern metadata (names, flags, market data) stays on the 13.10
            -- client ID space; only the sprite source comes from the legacy pack.
            local metadataPath = resolvepath(string.format('/data/things/%d/', version))
            if not g_things.loadAppearances(metadataPath) then
                g_logger.warning(string.format(
                    "[game_things.load()] Couldn't load /data/things/%d/appearances.dat, possible packets error.", version))
            end
            local staticDataPath = resolvepath(string.format('/data/things/%d/', version))
            if not g_things.loadStaticData(staticDataPath) then
                g_logger.warning(string.format(
                    "[game_things.load()] Couldn't load /data/things/%d/staticdata.dat", version))
            end
        end
    end

    loaded = #errorList == 0
    if loaded then
        -- loading client files was successful, try to load sounds now
        -- sound files are optional, this means that failing to load them
        -- will not block logging into game
        if g_sounds then
            g_sounds.loadClientFiles(resolvepath(string.format('/data/sounds/%d/', assetVersion)))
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

function ThingsLoaderController:onInit()
    self:registerEvents(g_game, {
        onClientVersionChange = load
    })
end
