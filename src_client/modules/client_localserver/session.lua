-- Session storage and validation.
--
-- A session is one offline test: which client assets to render with, and which
-- files the server should start from. The same JSON is written by external
-- tools such as Remere's Map Editor Redux; see launch/README.md for the
-- contract.

LocalSession = {}

LocalSession.SCHEMA = 'otlocal.session/1'
LocalSession.DIR = '/sessions'

local PROBE_MOUNT = '/session-probe'

local function trimmed(value)
    if type(value) ~= 'string' then
        return nil
    end
    local text = value:match('^%s*(.-)%s*$')
    return text ~= '' and text or nil
end

local function baseName(path)
    return path:match('([^/\\]+)$') or path
end

local function parentDir(path)
    return path:match('^(.*)[/\\][^/\\]*$')
end

-- OS-level existence check: session paths point outside the virtual file
-- system, so g_resources cannot answer this.
local function fileReadable(path)
    local handle = io.open(path, 'rb')
    if not handle then
        return false
    end
    handle:close()
    return true
end

function LocalSession.fileReadable(path)
    return fileReadable(path)
end

--[[ List the dat/spr candidates in a client folder.

  Mounts the folder briefly so the virtual-file-system listing can be reused,
  then unmounts it again. Returns { dat = <name>, spr = <name> } or nil plus a
  message explaining what was ambiguous or missing.
]]
function LocalSession.probeAssets(dir)
    if not dir or dir == '' then
        return nil, 'no client folder set'
    end

    if not g_resources.addSearchPath(dir, true, PROBE_MOUNT) then
        return nil, 'cannot read folder: ' .. dir
    end

    local files = g_resources.listDirectoryFiles(PROBE_MOUNT) or {}
    g_resources.removeSearchPath(dir)

    local function pick(extensions)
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
            return nil, string.format('no %s in %s', table.concat(extensions, '/'), dir)
        end
        return nil, string.format('several %s in %s (%s) - name one explicitly',
            table.concat(extensions, '/'), dir, table.concat(matches, ', '))
    end

    local dat, datError = pick({ '.dat' })
    local spr, sprError = pick({ '.spr', '.cwm' })
    if not dat or not spr then
        return nil, datError or sprError
    end

    return { dat = dat, spr = spr }
end

--[[ Find the directory the server has to run from.

  The server resolves data/, config.lua and key.pem against its working
  directory, which is *not* where the executable lives: a build puts tfs.exe in
  build/<config>/, two levels below the datapack. Walk up from the executable
  looking for the files only a datapack root has.

  Returns nil when none is found, so the caller can say so instead of letting
  the server die with "cannot open config.lua".
]]
function LocalSession.findServerRoot(executable)
    if not executable or executable == '' then
        return nil
    end

    local markers = { '/config.lua', '/config.lua.dist', '/data/XML/vocations.xml' }

    local dir = parentDir(executable)
    for _ = 1, 5 do
        if not dir or dir == '' then
            return nil
        end

        for _, marker in ipairs(markers) do
            if fileReadable(dir .. marker) then
                return dir
            end
        end

        local parent = parentDir(dir)
        if parent == dir then
            return nil
        end
        dir = parent
    end

    return nil
end

-- Trailing digits in a folder name: .../Tibia740 or .../clients/1098.
function LocalSession.versionFromDir(dir)
    if not dir then
        return nil
    end
    return tonumber(baseName(dir):match('(%d%d%d%d?)$') or '')
end

function LocalSession.template()
    return {
        schema = LocalSession.SCHEMA,
        id = 'new-session',
        name = 'New session',
        protocol = 1310,
        client = { dir = '', dat = '', spr = '', assetVersion = 0, sounds = '' },
        server = {
            executable = '',
            workDir = '',
            itemsOtb = '',
            itemsXml = '',
            map = '',
            spawns = '',
            houses = '',
            database = '',
            ports = { game = 7172, status = 7171, http = 8080 },
        },
        account = { name = '1', password = '1', character = '' },
        launch = { manageServer = true, autoLogin = true, readyTimeoutMs = 180000 },
    }
end

--[[ Write a working session the first time the client runs.

  A freshly deployed tree has no sessions, and a user should not have to type
  paths to start the bundled server. Everything here is either a token or a
  default, so the file stays valid wherever the tree is copied.
]]
function LocalSession.ensureDefault()
    if #LocalSession.list() > 0 then
        return nil
    end

    local session = LocalSession.template()
    session.id = 'default'
    session.name = 'Local server'
    -- Relative to the client, so the tree can move between drives.
    session.server.executable = '${CLIENT}/tfs_server/tfs.exe'

    local ok, saveError = LocalSession.save(session)
    if not ok then
        g_logger.warning('[localserver] could not write the default session: ' .. tostring(saveError))
        return nil
    end

    g_logger.info('[localserver] wrote the default session for ' .. session.server.executable)
    return session
end

local function ensureDir()
    if not g_resources.directoryExists(LocalSession.DIR) then
        g_resources.makeDir(LocalSession.DIR)
    end
end

function LocalSession.path(id)
    return LocalSession.DIR .. '/' .. id .. '.json'
end

--[[ A filename-safe id that no stored session is using yet.

  The id is the filename, so two sessions that slug the same would silently
  overwrite each other - and the second one is usually a blank template, which
  loses the first one's paths. Directory entries are checked rather than parsed
  sessions, so a file that fails to load is still never clobbered.
]]
function LocalSession.uniqueId(name, keepId)
    local slug = tostring(name or ''):lower():gsub('[^%w%-%._]+', '-'):gsub('^%-+', ''):gsub('%-+$', '')
    if slug == '' then
        slug = 'session'
    end

    ensureDir()

    local taken = {}
    for _, file in ipairs(g_resources.listDirectoryFiles(LocalSession.DIR) or {}) do
        taken[file:lower()] = true
    end

    -- Editing an existing session keeps its own file available to it.
    if keepId then
        taken[(keepId .. '.json'):lower()] = nil
    end

    if not taken[(slug .. '.json'):lower()] then
        return slug
    end

    local n = 2
    while taken[(slug .. '-' .. n .. '.json'):lower()] do
        n = n + 1
    end
    return slug .. '-' .. n
end

-- A display name no stored session is using, so the list stays readable when
-- several sessions are created without renaming them.
function LocalSession.uniqueName(base)
    base = tostring(base or ''):gsub('^%s+', ''):gsub('%s+$', '')
    if base == '' then
        base = 'New session'
    end

    local taken = {}
    for _, session in ipairs(LocalSession.list()) do
        taken[tostring(session.name or ''):lower()] = true
    end

    if not taken[base:lower()] then
        return base
    end

    local n = 2
    while taken[(base .. ' ' .. n):lower()] do
        n = n + 1
    end
    return base .. ' ' .. n
end

function LocalSession.list()
    ensureDir()

    local sessions = {}
    for _, file in ipairs(g_resources.listDirectoryFiles(LocalSession.DIR) or {}) do
        if file:lower():ends('.json') then
            local session = LocalSession.read(LocalSession.DIR .. '/' .. file)
            if session then
                table.insert(sessions, session)
            end
        end
    end

    table.sort(sessions, function(a, b)
        return (a.name or a.id or '') < (b.name or b.id or '')
    end)
    return sessions
end

-- Where the store's session files land on disk, for ${SESSION} and friends.
function LocalSession.storeDir()
    local work = (g_resources.getWorkDir() or ''):gsub('[/\\]$', '')
    if work == '' then
        return nil
    end
    return work .. LocalSession.DIR
end

-- Read a session from the virtual file system (the client's own store).
function LocalSession.read(virtualPath)
    if not g_resources.fileExists(virtualPath) then
        return nil, 'not found: ' .. virtualPath
    end

    local contents = g_resources.readFileContents(virtualPath)
    local ok, session = pcall(function() return json.decode(contents) end)
    if not ok or type(session) ~= 'table' then
        g_logger.error('[localserver] ' .. virtualPath .. ' is not valid JSON')
        return nil, 'invalid JSON'
    end

    if session.schema ~= LocalSession.SCHEMA then
        g_logger.error('[localserver] ' .. virtualPath .. ' has unsupported schema ' .. tostring(session.schema))
        return nil, 'unsupported schema ' .. tostring(session.schema)
    end

    session.id = session.id or baseName(virtualPath):gsub('%.json$', '')

    -- Same meaning as for a session read from a file: ${SESSION} and relative
    -- paths point at the folder the session itself lives in. Stored sessions
    -- live under the client's own tree, so that folder is known here.
    session.__baseDir = LocalSession.storeDir()
    return session
end

-- Read a session from an absolute path (what --session= and an editor hand us).
function LocalSession.readFile(path)
    local handle = io.open(path, 'rb')
    if not handle then
        return nil, 'cannot open ' .. path
    end

    local contents = handle:read('*a')
    handle:close()

    local ok, session = pcall(function() return json.decode(contents) end)
    if not ok or type(session) ~= 'table' then
        return nil, path .. ' is not valid JSON'
    end
    if session.schema ~= LocalSession.SCHEMA then
        return nil, 'unsupported schema ' .. tostring(session.schema)
    end

    -- Relative paths in a session resolve against the session file itself.
    session.__baseDir = parentDir(path)
    return session
end

function LocalSession.save(session)
    ensureDir()

    session.schema = LocalSession.SCHEMA
    session.id = session.id or 'session'

    local serialisable = {}
    for key, value in pairs(session) do
        -- Drop internals; they are recomputed on load.
        if not tostring(key):starts('__') then
            serialisable[key] = value
        end
    end

    if not g_resources.writeFileContents(LocalSession.path(session.id), json.encode(serialisable)) then
        return false, 'could not write ' .. LocalSession.path(session.id)
    end
    return true
end

function LocalSession.remove(id)
    return g_resources.deleteFile(LocalSession.path(id))
end

local function isAbsolute(text)
    -- A Windows drive letter, a UNC path, or a POSIX root.
    return text:match('^%a:[/\\]') ~= nil or text:match('^[/\\][/\\]') ~= nil or text:match('^/') ~= nil
end

--[[ Expand a session path.

  Tokens keep a session free of drive letters, so a deployed tree can be
  copied anywhere and still work:

    ${CLIENT}/tfs_server/tfs.exe   the folder holding the client executable
    ${SERVER}/data/world/x.otbm    the folder holding the server executable
    ${SESSION}/assets              the session file's own folder

  A bare relative path still resolves against the session file, which is what
  an external editor writing a session next to its assets expects.
]]
function LocalSession.resolve(session, value)
    local text = trimmed(value)
    if not text then
        return nil
    end

    -- getWorkDir is the client's own root: in a deployed tree init.lua sits
    -- beside the executable, so this resolves to the exe's folder.
    text = text:gsub('%${CLIENT}', ((g_resources.getWorkDir() or ''):gsub('[/\\]$', '')))

    -- ${SERVER} is the server executable's folder, so it has to be resolved
    -- without recursing back into itself.
    if text:find('%${SERVER}') then
        local executable = session.server and session.server.executable
        local resolved = executable and LocalSession.resolve({ __baseDir = session.__baseDir },
            (executable:gsub('%${SERVER}', ''))) or nil
        local serverDir = resolved and parentDir(resolved) or ''
        text = text:gsub('%${SERVER}', (serverDir:gsub('[/\\]$', '')))
    end

    if text:find('%${SESSION}') then
        text = text:gsub('%${SESSION}', ((session.__baseDir or ''):gsub('[/\\]$', '')))
    end

    if isAbsolute(text) then
        return text
    end

    local base = session.__baseDir
    return base and (base .. '/' .. text) or text
end

--[[ Check a session before anything is started.

  Returns a table of:
    errors   - blocking problems, each a human-readable line
    warnings - things worth saying but not blocking
    assets   - { dir, dat, spr, assetVersion, sounds } for game_things
    server   - resolved server paths and ports
]]
function LocalSession.validate(session)
    local result = { errors = {}, warnings = {}, assets = {}, server = {} }

    local function fail(message)
        table.insert(result.errors, message)
    end
    local function warn(message)
        table.insert(result.warnings, message)
    end

    local protocol = tonumber(session.protocol or 1310) or 1310
    if protocol ~= 1310 and protocol ~= 1311 then
        fail(string.format('protocol %d is not supported by this server (1310 or 1311)', protocol))
    end
    result.protocol = protocol

    local client = session.client or {}
    local dir = LocalSession.resolve(session, client.dir)
    local dat = LocalSession.resolve(session, client.dat)
    local spr = LocalSession.resolve(session, client.spr)

    if dir then
        local probed, probeError = LocalSession.probeAssets(dir)
        if probed then
            dat = dat or (dir .. '/' .. probed.dat)
            spr = spr or (dir .. '/' .. probed.spr)
        elseif not (dat and spr) then
            fail(probeError or ('cannot read client folder: ' .. dir))
        end
    end

    -- Client paths are optional too: with none set, the client renders with the
    -- assets it already has installed under data/things/<version>/.
    local usesExternalAssets = dir ~= nil or dat ~= nil or spr ~= nil

    if usesExternalAssets then
        if not dat or not spr then
            fail('set a client folder, or both a .dat and a .spr file')
        else
            if not fileReadable(dat) then
                fail('client .dat not found: ' .. dat)
            end
            if not fileReadable(spr) then
                fail('client .spr not found: ' .. spr)
            end
        end
    end

    local assetVersion = tonumber(client.assetVersion or 0) or 0
    if assetVersion <= 0 then
        assetVersion = LocalSession.versionFromDir(dir) or 0
        if assetVersion > 0 then
            warn(string.format('asset version taken from the folder name: %d', assetVersion))
        end
    end

    if usesExternalAssets then
        if assetVersion <= 0 then
            -- Guessing this wrong renders garbage rather than failing, so it is
            -- never inferred from the protocol.
            fail('set the asset version; it selects the DAT layout and cannot be guessed')
        end

        result.assets = {
            dir = dir,
            dat = dat,
            spr = spr,
            sounds = LocalSession.resolve(session, client.sounds),
            assetVersion = assetVersion,
        }
    else
        -- No paths: render with the installed data/things/<version>/ pack. The
        -- version follows the protocol unless the session names one, so a
        -- server running its own 13.10 datapack is not drawn with whatever
        -- asset-version the client happened to be left on.
        result.assets = { assetVersion = assetVersion > 0 and assetVersion or protocol }
        warn(string.format('no client folder set; using the installed %d assets', result.assets.assetVersion))
    end

    local server = session.server or {}
    local launch = session.launch or {}
    local manageServer = launch.manageServer ~= false

    local executable = LocalSession.resolve(session, server.executable)
    if manageServer then
        if not executable then
            fail('set the path to the server executable')
        elseif not fileReadable(executable) then
            fail('server executable not found: ' .. executable)
        end
    end

    local labels = {
        itemsOtb = 'items.otb',
        itemsXml = 'items.xml',
        map = 'map',
        spawns = 'spawn file',
        houses = 'house file',
    }

    local paths = {}
    for key, label in pairs(labels) do
        local resolved = LocalSession.resolve(session, server[key])
        if resolved then
            if not fileReadable(resolved) then
                fail(label .. ' not found: ' .. resolved)
            end
            paths[key] = resolved
        end
    end

    local ports = server.ports or {}
    local resolvedPorts = {
        game = tonumber(ports.game or 7172) or 7172,
        status = tonumber(ports.status or 7171) or 7171,
        http = tonumber(ports.http or 8080) or 8080,
    }

    local seen = {}
    for key, port in pairs(resolvedPorts) do
        if port < 1 or port > 65535 then
            fail(string.format('%s port is out of range: %d', key, port))
        elseif seen[port] then
            fail(string.format('%s port collides with %s on %d', key, seen[port], port))
        else
            seen[port] = key
        end
    end

    -- An explicit workDir wins; otherwise find the datapack root above the
    -- executable. The executable's own directory is almost never right.
    local workDir = LocalSession.resolve(session, server.workDir)
    if not workDir and executable then
        workDir = LocalSession.findServerRoot(executable)
        if not workDir and manageServer then
            fail('could not find the server datapack (data/, config.lua) above ' .. executable ..
                     ' - set server.workDir')
        end
    end

    --[[ Each session gets its own database unless one was named.

      Left to the server's own default every session shares one SQLite file, so
      logging into a 1098 session would resume the character the 740 session
      saved - same position, same item ids - and the two worlds appear mixed.
      The store folder is beside the session file and already exists.
    ]]
    local database = LocalSession.resolve(session, server.database)
    if not database then
        local base = session.__baseDir and session.__baseDir:gsub('[/\\]$', '')
        if base and base ~= '' then
            database = base .. '/' .. (session.id or 'session') .. '.sqlite'
        else
            warn('no database named and the session folder is unknown; this session ' ..
                     'shares one database with every other session')
        end
    end

    result.server = {
        executable = executable,
        workDir = workDir,
        paths = paths,
        ports = resolvedPorts,
        database = database,
        extraArgs = server.extraArgs or {},
        manageServer = manageServer,
        readyFile = LocalSession.resolve(session, launch.readyFile),
        readyToken = trimmed(launch.readyToken),
        readyTimeoutMs = tonumber(launch.readyTimeoutMs or 180000) or 180000,
    }

    if not manageServer and not result.server.readyFile then
        fail('an externally started server needs launch.readyFile')
    end
    -- The ready record is only trusted when it echoes the token its launcher chose.
    if not manageServer and not result.server.readyToken then
        fail('an externally started server needs launch.readyToken')
    end

    result.ok = #result.errors == 0
    return result
end
