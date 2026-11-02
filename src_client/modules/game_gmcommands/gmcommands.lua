gmWindow = nil
topMenuButton = nil
mainPanelButton = nil

local commandsWithInput = {
    {
        cmd = "/i",
        desc = "Create Item",
        hint = "2160, 100",
        syntax = "/i <item id or name>, <count> [, destination, player]",
        tooltip = "Create Item\n\nCreates items and adds them to your inventory or specified target.\n\nNOTE: Parameters MUST be separated by commas!\n\nSyntax: /i <item>, <count>\nExample: /i 2160, 100\nExample: /i crystal coin, 10\nDestinations: inbox, storeinbox, tile, depot"
    },
    {
        cmd = "/m",
        desc = "Place Monster",
        hint = "Demon",
        syntax = "/m <monster name>",
        tooltip = "Place Wild Monster\n\nSpawns a real wild monster on or next to your position.\nWild monsters actively attack players and drop corpses and loot on death.\n\nSyntax: /m <monster name>\nExample: /m Demon\nExample: /m Rat"
    },
    {
        cmd = "/s",
        desc = "Place NPC",
        hint = "Donald",
        syntax = "/s <npc name>",
        tooltip = "Place NPC\n\nSpawns an NPC at your current position.\n\nSyntax: /s <npc name>\nExample: /s Donald"
    },
    {
        cmd = "/summon",
        desc = "Summon Pet",
        hint = "Demon",
        syntax = "/summon <monster name>",
        tooltip = "Summon Pet Monster\n\nSummons a creature as your friendly follower pet.\nNOTE: Pet summons do NOT drop corpses or loot on death.\nUse /m to spawn wild monsters that drop loot.\n\nSyntax: /summon <monster name>\nExample: /summon Demon"
    },
    {
        cmd = "/c",
        desc = "Teleport Here",
        hint = "player name",
        syntax = "/c <player or creature name>",
        tooltip = "Teleport Creature Here\n\nTeleports an online player or creature directly to your tile.\n\nSyntax: /c <name>\nExample: /c Sorcerer"
    },
    {
        cmd = "/goto",
        desc = "Teleport To",
        hint = "player name",
        syntax = "/goto <player or creature name>",
        tooltip = "Teleport To Creature\n\nTeleports your character directly to the target creature or player's position.\n\nSyntax: /goto <name>\nExample: /goto Sorcerer"
    },
    {
        cmd = "/town",
        desc = "Teleport Town",
        hint = "1 or Carlin",
        syntax = "/town <town id or name>",
        tooltip = "Teleport To Town Temple\n\nInstantly teleports your character to the temple of the specified town.\n\nSyntax: /town <id or name>\nExample: /town 1\nExample: /town Carlin\nExample: /town Thais"
    },
    {
        cmd = "/a",
        desc = "Jump N Tiles",
        hint = "5",
        syntax = "/a <tiles count>",
        tooltip = "Teleport Forward N Tiles\n\nJumps your character forward N tiles in the direction you are currently facing.\n\nSyntax: /a <count>\nExample: /a 5"
    },
    {
        cmd = "/r",
        desc = "Remove Thing",
        hint = "optional count",
        syntax = "/r [count]",
        tooltip = "Remove Thing in Front\n\nRemoves the item or creature directly in front of you.\nGround tiles cannot be removed.\n\nSyntax: /r [count]\nExample: /r"
    },
    {
        cmd = "/attr",
        desc = "Set Attribute",
        hint = "actionid, 1000",
        syntax = "/attr <attribute>, <value>",
        tooltip = "Set Item Attribute\n\nModifies an attribute of the item directly in front of you.\nNOTE: Attribute and value MUST be separated by a comma!\n\nSyntax: /attr <key>, <value>\nExample: /attr actionid, 1000\nExample: /attr text, Welcome to the server!\nExample: /attr charges, 50"
    },
    {
        cmd = "/looktype",
        desc = "Set Looktype",
        hint = "75",
        syntax = "/looktype <id>",
        tooltip = "Set Looktype / Outfit Appearance\n\nChanges your appearance to any valid looktype ID.\n\nSyntax: /looktype <id>\nExample: /looktype 75 (Gamemaster)\nExample: /looktype 35 (Demon)\nExample: /looktype 21 (Rat)"
    },
    {
        cmd = "/addskill",
        desc = "Add Skill",
        hint = "Gamemaster, sword, 10",
        syntax = "/addskill <player>, <skill>, [amount]",
        tooltip = "Add Skill or Experience Levels\n\nAdds skill or level to a target player.\nNOTE: Parameters MUST be separated by commas!\n\nSyntax: /addskill <player>, <skill>, [amount]\nSkills: sword, axe, club, dist, shield, fish, fist, maglevel, level\nExample: /addskill Gamemaster, sword, 10\nExample: /addskill Gamemaster, maglevel, 5\nExample: /addskill Gamemaster, level, 20"
    },
    {
        cmd = "/reload",
        desc = "Hot-Reload",
        hint = "actions or all",
        syntax = "/reload <subsystem>",
        tooltip = "Hot-Reload Server Subsystem\n\nReloads server scripts/configs from disk without restarting.\n\nSyntax: /reload <subsystem>\nOptions: all, actions, chat, config, creaturescripts, events, global, items, monsters, mounts, movements, npcs, quests, spells, talkactions, weapons, scripts\nExample: /reload actions\nExample: /reload monsters\nExample: /reload all"
    },
    {
        cmd = "/owner",
        desc = "Set House Owner",
        hint = "player name or none",
        syntax = "/owner <player name or none>",
        tooltip = "Set House Ownership\n\nSets the owner of the house you are currently standing inside.\n\nSyntax: /owner <name>\nExample: /owner Sorcerer\nExample: /owner none (clears ownership)"
    },
    {
        cmd = "/closeserver",
        desc = "Close Server",
        hint = "optional shutdown",
        syntax = "/closeserver [shutdown]",
        tooltip = "Close Server / Clean Shutdown\n\nCloses the server to non-GMs, or cleanly shuts down.\n\nSyntax: /closeserver [shutdown]\nExample: /closeserver (sets state closed to players)\nExample: /closeserver shutdown (clean server shutdown)"
    },
    {
        cmd = "/info",
        desc = "Player Info",
        hint = "player name",
        syntax = "/info <player name>",
        tooltip = "Inspect Player Information\n\nDisplays target player details: level, magic level, speed, position, IP, and multi-clients on same IP.\n\nSyntax: /info <name>\nExample: /info Sorcerer"
    },
    {
        cmd = "/B",
        desc = "Broadcast Msg",
        hint = "announcement text",
        syntax = "/B <message text>",
        tooltip = "Broadcast Server Message\n\nSends a red server-wide broadcast announcement to all online players.\n\nSyntax: /B <message>\nExample: /B Server will restart in 5 minutes."
    },
    {
        cmd = "!z",
        desc = "Magic Effect",
        hint = "1 to 54",
        syntax = "!z <effect id (1-54)>",
        tooltip = "Play Magic Effect\n\nPlays a magic effect animation on your tile (1 to 54).\n\nSyntax: !z <id>\nExample: !z 1 (teleport puff)\nExample: !z 10 (fire explosion)\nExample: !z 12 (magic blue)"
    },
    {
        cmd = "!x",
        desc = "Distance Anim",
        hint = "1 to 41",
        syntax = "!x <distance id (1-41)>",
        tooltip = "Play Distance Animation\n\nShoots a projectile animation in a circle around your tile (1 to 41).\n\nSyntax: !x <id>\nExample: !x 1 (spear)\nExample: !x 4 (fireball)\nExample: !x 31 (holy)"
    },
    {
        cmd = "/addtutor",
        desc = "Promote Tutor",
        hint = "player name",
        syntax = "/addtutor <player name>",
        tooltip = "Promote Player to Tutor\n\nPromotes an online player to Tutor rank (group 2).\n\nSyntax: /addtutor <player name>\nExample: /addtutor Sorcerer"
    },
    {
        cmd = "/removetutor",
        desc = "Demote Tutor",
        hint = "player name",
        syntax = "/removetutor <player name>",
        tooltip = "Demote Tutor to Player\n\nDemotes a Tutor back to normal player rank (group 1).\n\nSyntax: /removetutor <player name>\nExample: /removetutor Sorcerer"
    }
}

local commandsNoInput = {
    {
        cmd = "/up",
        desc = "Floor Up (Z-1)",
        tooltip = "Floor Up\n\nTeleports your character one floor UP (towards the surface/sky).\n\nSyntax: /up"
    },
    {
        cmd = "/down",
        desc = "Floor Down (Z+1)",
        tooltip = "Floor Down\n\nTeleports your character one floor DOWN (towards underground).\n\nSyntax: /down"
    },
    {
        cmd = "/t",
        desc = "Temple Teleport",
        tooltip = "Teleport to Temple\n\nInstantly teleports your character to your home town temple.\n\nSyntax: /t"
    },
    {
        cmd = "/ghost",
        desc = "Toggle Ghost",
        tooltip = "Toggle Ghost Mode\n\nMakes your character completely invisible to all players and creatures.\n\nSyntax: /ghost"
    },
    {
        cmd = "/hide",
        desc = "Toggle Hide",
        tooltip = "Toggle Hide Mode\n\nHides your character from the /online list and VIP lists.\n\nSyntax: /hide"
    },
    {
        cmd = "/clean",
        desc = "Clean Map Items",
        tooltip = "Clean Map Items\n\nCleans and removes all dropped loose items across the entire server map.\n\nSyntax: /clean"
    },
    {
        cmd = "/openserver",
        desc = "Open Server",
        tooltip = "Open Server\n\nRe-opens the server to allow normal players to connect after being closed.\n\nSyntax: /openserver"
    },
    {
        cmd = "/chameleon",
        desc = "Chameleon Outfit",
        tooltip = "Chameleon Outfit\n\nTransforms your appearance to match the item or creature directly beneath your feet.\n\nSyntax: /chameleon"
    },
    {
        cmd = "/mccheck",
        desc = "Multi-Client Check",
        tooltip = "Multi-Client IP Check\n\nScans and lists all characters currently connected from the same IP address.\n\nSyntax: /mccheck"
    },
    {
        cmd = "/pos",
        desc = "Print Position",
        tooltip = "Print Coordinates\n\nPrints your current X, Y, Z map coordinates to the console / game window.\n\nSyntax: /pos"
    }
}

local function chatFilter(message)
    local trimmed = message:match('^%s*(.-)%s*$')
    if trimmed == '/gm' or trimmed == '!gm' or trimmed == '/menu' then
        toggle()
        return true
    end
    return false
end

function setupButtons()
    -- Top Menu Bar button (header, next to terminal/sound)
    if not topMenuButton and modules.client_topmenu and modules.client_topmenu.addTopRightToggleButton then
        topMenuButton = modules.client_topmenu.addTopRightToggleButton('gmCommandsTopButton', tr('GM Commands') .. ' (Ctrl+Shift+G)', '/images/topbuttons/bot', toggle)
        if topMenuButton then
            topMenuButton:setOn(gmWindow and gmWindow:isExplicitlyVisible() or false)
        end
    end

    -- Right sidebar control buttons panel (next to Battle, Skills, VIP)
    if not mainPanelButton and modules.game_mainpanel and modules.game_mainpanel.addToggleButton then
        mainPanelButton = modules.game_mainpanel.addToggleButton('gmCommandsButton', tr('GM Commands') .. ' (Ctrl+Shift+G)', '/images/options/bot', toggle, false, 1)
        if mainPanelButton then
            mainPanelButton:setOn(gmWindow and gmWindow:isExplicitlyVisible() or false)
        end
    end
end

function init()
    gmWindow = g_ui.loadUI('gmcommands')
    gmWindow:setup()

    local sectionInput = gmWindow:recursiveGetChildById('sectionInput')
    if sectionInput then
        for _, item in ipairs(commandsWithInput) do
            local row = g_ui.createWidget('GMCommandInputRow', sectionInput)
            row:setTooltip(item.tooltip)

            local cmdLabel = row:getChildById('cmdLabel')
            if cmdLabel then
                cmdLabel:setText(item.cmd)
                cmdLabel:setTooltip(item.tooltip)
            end

            local descLabel = row:getChildById('descLabel')
            if descLabel then
                descLabel:setText(item.desc)
                descLabel:setTooltip(item.tooltip)
            end

            local inputWidget = row:getChildById('input')
            if inputWidget then
                inputWidget:setTooltip(item.tooltip)
                inputWidget.onEnter = function()
                    executeCommand(item.cmd, inputWidget:getText())
                end
            end

            local runBtn = row:getChildById('runButton')
            if runBtn then
                runBtn:setTooltip(tr('Execute') .. ' ' .. item.cmd .. '\n\n' .. item.tooltip)
                runBtn.onClick = function()
                    local param = inputWidget and inputWidget:getText() or ''
                    executeCommand(item.cmd, param)
                end
            end
        end
    end

    local sectionNoInput = gmWindow:recursiveGetChildById('sectionNoInput')
    if sectionNoInput then
        for _, item in ipairs(commandsNoInput) do
            local row = g_ui.createWidget('GMCommandNoInputRow', sectionNoInput)
            row:setTooltip(item.tooltip)

            local cmdLabel = row:getChildById('cmdLabel')
            if cmdLabel then
                cmdLabel:setText(item.cmd)
                cmdLabel:setTooltip(item.tooltip)
            end

            local descLabel = row:getChildById('descLabel')
            if descLabel then
                descLabel:setText(item.desc)
                descLabel:setTooltip(item.tooltip)
            end

            local runBtn = row:getChildById('runButton')
            if runBtn then
                runBtn:setTooltip(tr('Execute') .. ' ' .. item.cmd .. '\n\n' .. item.tooltip)
                runBtn.onClick = function()
                    executeCommand(item.cmd, '')
                end
            end
        end
    end

    -- Collapsed by default
    if sectionInput then
        sectionInput:setVisible(false)
    end
    if sectionNoInput then
        sectionNoInput:setVisible(false)
    end

    gmWindow:close(true)

    setupButtons()

    g_keyboard.bindKeyDown('Ctrl+Shift+G', toggle)

    if modules.game_console and modules.game_console.addFilter then
        modules.game_console.addFilter(chatFilter)
    end

    _G.gm = toggle

    connect(g_game, {
        onGameStart = setupButtons,
        onGameEnd = onGameEnd
    })
end

function terminate()
    disconnect(g_game, {
        onGameStart = setupButtons,
        onGameEnd = onGameEnd
    })

    if modules.game_console and modules.game_console.removeFilter then
        modules.game_console.removeFilter(chatFilter)
    end

    if _G.gm == toggle then
        _G.gm = nil
    end

    g_keyboard.unbindKeyDown('Ctrl+Shift+G')

    if mainPanelButton then
        mainPanelButton:destroy()
        mainPanelButton = nil
    end

    if topMenuButton then
        topMenuButton:destroy()
        topMenuButton = nil
    end

    if gmWindow then
        gmWindow:destroy()
        gmWindow = nil
    end
end

function toggleSection(section)
    if not gmWindow then
        return
    end

    if section == 'input' then
        local panel = gmWindow:recursiveGetChildById('sectionInput')
        local header = gmWindow:recursiveGetChildById('headerWithInput')
        if panel and header then
            local visible = not panel:isVisible()
            panel:setVisible(visible)
            header:setText((visible and '▼ ' or '▶ ') .. tr('Commands with Input') .. ' (' .. #commandsWithInput .. ')')
        end
    elseif section == 'noinput' then
        local panel = gmWindow:recursiveGetChildById('sectionNoInput')
        local header = gmWindow:recursiveGetChildById('headerNoInput')
        if panel and header then
            local visible = not panel:isVisible()
            panel:setVisible(visible)
            header:setText((visible and '▼ ' or '▶ ') .. tr('Commands without Input') .. ' (' .. #commandsNoInput .. ')')
        end
    end
end

function onMiniWindowOpen()
    if topMenuButton then
        topMenuButton:setOn(true)
    end
    if mainPanelButton then
        mainPanelButton:setOn(true)
    end
end

function onMiniWindowClose()
    if topMenuButton then
        topMenuButton:setOn(false)
    end
    if mainPanelButton then
        mainPanelButton:setOn(false)
    end
end

function toggle()
    if not gmWindow then
        return
    end

    if gmWindow:isExplicitlyVisible() then
        gmWindow:close()
    else
        if not gmWindow:getParent() then
            local panel = modules.game_interface.findContentPanelAvailable(gmWindow, gmWindow:getMinimumHeight())
            if panel then
                panel:addChild(gmWindow)
            end
        end
        gmWindow:open()
    end
end

function executeCommand(cmd, param)
    if not g_game.isOnline() then
        return
    end

    param = param or ''
    param = param:match('^%s*(.-)%s*$')
    local fullCmd = cmd
    if param ~= '' then
        fullCmd = fullCmd .. ' ' .. param
    end

    g_game.talk(fullCmd)
end

function onGameEnd()
    if gmWindow and gmWindow:isExplicitlyVisible() then
        gmWindow:close()
    end
    if mainPanelButton then
        mainPanelButton:destroy()
        mainPanelButton = nil
    end
    if topMenuButton then
        topMenuButton:setOn(false)
    end
end
