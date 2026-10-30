# OTClient Inventory

Status: source mapped; client build configuration in progress  
Repository: `https://github.com/opentibiabr/otclient`  
Checkout: `game_client/`  
Branch/commit: `main` at `1fcea26f23ef1d1857103ef446c0190955523ca8` (`4.1-32-g1fcea26f`)  
License: MIT (client) / GPL-2.0 (server)  
Target for this project: protocol **1310** against the offline TFS server

## 1. What this client is

OTClient Redemption is a C++20/C++23 + Lua Tibia client. It is a graphical
client and framework, not a server-side map renderer. The server sends the map
and world state over the game protocol; the client loads item/creature metadata
and sprites from its local client assets.

Key consequences for this project:

- The server's OTBM map stays on the server; the client does not read it.
- The client needs a matching `data/things/1310/` asset pack to render the
  13.10 world.
- The client can select many protocol versions, but this TFS server only accepts
  13.10/13.11; do not expect 7.4/10.98 support from this server.
- Client and server should remain separate processes. Both have their own
  `main`, global state, UI/event loop, Lua state, and vcpkg dependency graph.

## 2. Repository map

| Path | Purpose |
| --- | --- |
| `src/framework/` | Reusable client framework: core/event loop, networking, HTTP, Lua, graphics, sound, UI, OTML, platform |
| `src/client/` | Tibia game layer: game state, protocol parser/sender, map, creatures, items, outfits, minimap |
| `src/protobuf/` | Protobuf schemas for modern appearances/static data/sounds and generated protocol support |
| `src/main.cpp` | Client entrypoint and application bootstrapping |
| `modules/` | Lua/OTUI game modules; the bulk of UI and gameplay behavior |
| `mods/` | Optional user mods: profiles, text editor, bot, item selector, task buttons |
| `data/` | UI styles, fonts, images, locales, particles, cursors, sounds, `setup.otml` |
| `data/things/<version>/` | Runtime item/creature/sprite assets; ignored by Git and not present in a fresh clone |
| `data/sounds/<version>/` | Runtime sound catalogs; ignored by Git |
| `tests/` | GTest suites for map spectators, string encoding, OTML, and UI naming |
| `docs/` | Build notes, client-assets auto-install contract, UI/OTML docs |
| `vc18/` | Visual Studio 2026 solution/project |
| `cmake/` | CMake helpers, overlay ports, toolchains/triplets |
| `browser/`, `android/` | WebAssembly and Android build material |

Approximate source inventory:

- 397 C++ source/header files under `src/`
- 459 Lua/OTUI/OTMOD/OTML files under `modules/`
- 1,718 files under `data/` (mostly UI/data assets; versioned client assets are absent)
- 78 `.otmod` module descriptors
- 4 GTest suites; no protocol/login integration suite yet

## 3. Runtime and login path

### Login modes

`modules/client_entergame/entergame.lua` chooses the login path:

- Client version `>= 1281` **and** entered port `!= 7171` -> HTTP JSON login
  (`LoginHttp`).
- Otherwise -> legacy `ProtocolLogin`.

That means a 13.10 client must use the HTTP login port, not the game port:

```text
Client host: 127.0.0.1
Client login port: 8080       <-- TFS httpPort
Client version: 1310
HTTP login: enabled
```

The server's HTTP response supplies the real game endpoint:

```text
TFS externaladdressprotected -> 127.0.0.1
TFS externalportprotected    -> 7172
```

### HTTP request/response contract

OTClient posts JSON to the configured path (TFS accepts `/`):

```json
{
  "email": "1",
  "password": "1",
  "stayloggedin": true,
  "type": "login"
}
```

OTClient requires:

- `session.sessionkey`
- `playdata.worlds[]` with `externaladdressprotected` and `externalportprotected`
- `playdata.characters[]` with the character list fields

This matches the TFS `http/login.cpp` response. The client receives the session
key and then connects through `ProtocolGame` with that key.

`httpLogin` in the client means “use plain HTTP rather than HTTPS”; it does not
choose between HTTP and legacy login. Set it true for the local server.

### RSA

For non-CipSoft hosts, `g_game.chooseRsa` selects `OTSERV_RSA`. The TFS default
`key.pem` must remain the matching OTServ RSA key. If a custom RSA key is used,
the client must be changed too.

## 4. Protocol/version support

`modules/gamelib/game.lua` lists supported client versions:

```text
740 ... 1100, 1281 ... 1340, 1400 ... 1412, 1500 ... 1525
```

`modules/game_features/features.lua` enables protocol features by version.
The current TFS checkout is:

- `CLIENT_VERSION_MIN = 1310`
- `CLIENT_VERSION_MAX = 1311`
- `CLIENT_VERSION_STR = "13.10"`

Use client version **1310**. Client 1311 may work if the server accepts it, but
1310 is the canonical pair.

Do not attempt to use the current server with the client's 7.4, 8.6, or 10.98
modes. Those client modes require a matching server backend or a protocol
translation layer, which is out of scope for this server distribution.

## 5. Client assets: the main missing prerequisite

The clone contains no versioned client assets:

```text
data/things/
  .gitignore
  README.md
data/sounds/
  .gitignore
  README.md
```

For client 1310 the client expects a modern asset pack under:

```text
data/things/1310/
data/sounds/1310/     (optional; without it sound is unavailable)
```

The modern path (`version >= 1281`, `GameLoadSprInsteadProtobuf` not set) uses:

- `catalog-content.json`
- appearance/static-data files loaded by `g_things.loadAppearances` and
  `g_things.loadStaticData`
- sprite/appearance data referenced by the catalog

The auto-installer (`modules/client_assets`) can fetch assets from
`dudantas/tibia-client`, enabled by default in `init.lua`. This requires
internet access and therefore is **not** suitable for the fully offline bundle.

For the offline project, choose one:

1. **Preinstall assets (recommended):** obtain a 13.10 asset pack, place it in
   `game_client/data/things/1310/` and optionally `data/sounds/1310/`, then set
   `Services.clientAssets.enabled = false`.
2. Allow the client's first-run asset downloader online, then package the
   resulting `data/things/1310/` and `data/sounds/1310/` directories.
3. Build a custom asset pack and make the client load it from the standard
   `data/things/<version>/` path.

Do not move the runtime source of truth: the client's asset contract requires
`data/things/<version>/` and `data/sounds/<version>/` (see client `AGENTS.md`).
Tibia client assets may be proprietary; do not commit them unless their license
allows it.

## 6. Important configuration files

| File | What it controls |
| --- | --- |
| `init.lua` | Server list, client-assets downloader, app metadata, module load order, service URLs |
| `config.ini` | Atlas sizes and font configuration |
| `data/setup.otml` | Map/creature/render timing, viewport, walking formula |
| `otclientrc.lua` | User startup code |
| `modules/gamelib/game.lua` | Supported client versions, RSA selection, version mappings |
| `modules/game_features/features.lua` | Feature flags by client version |
| `modules/game_things/things.lua` | DAT/SPR vs modern appearance/static-data loading |
| `modules/client_entergame/entergame.lua` | Login form, HTTP login flow, character list handoff |
| `src/framework/net/httplogin.cpp` | HTTP/HTTPS login transport and JSON parsing |
| `src/client/protocolgameparse.cpp` | Server packet parsing with version gates |
| `src/client/protocolgamesend.cpp` | Client packet sending |
| `src/client/gameconfig.cpp` | Runtime game config and last-supported-version fallback |

### Current `init.lua` server block

The checked-in block is a template, not the offline server configuration:

```lua
["http://127.0.0.1/login.php"] = {
    port = 80,
    protocol = 1525,
    httpLogin = true,
    useAuthenticator = false
}
```

For this project the entry should be equivalent to:

```lua
["127.0.0.1"] = {
    port = 8080,        -- TFS HTTP login port
    protocol = 1310,    -- TFS client version
    httpLogin = true,
    useAuthenticator = false
}
```

The client's `Port` field is the login port here. After the HTTP response, the
client uses `externalportprotected` (`7172`) from the server response for the
game connection. Do not put `7172` in the client login port field.

Set `Services.clientAssets.enabled = false` when using preinstalled assets.
`Services.status` can remain unset; it is only for external website/webscrape
features.

## 7. Build system

The client is a separate CMake/vcpkg project. It must be built from
`game_client/`, not from the server root.

### Windows CMake presets

```powershell
$env:VCPKG_ROOT = 'C:\vcpkg'

cmake --preset windows-debug
cmake --build --preset windows-debug

# Tests:
cmake --preset windows-tests
cmake --build --preset windows-tests
ctest --preset windows-tests
```

Preset behavior:

| Preset | Build | Notes |
| --- | --- | --- |
| `windows-debug` | Debug | Dynamic `x64-windows`, Unity off, debug logging |
| `windows-release` | RelWithDebInfo | Static libraries, `x64-windows-static-release` overlay triplet |
| `windows-tests` | Debug | Test triplet, `OTCLIENT_BUILD_TESTS=ON`, GTest |
| `windows-debug-msbuild` | Debug | Visual Studio 2022 generator |
| `linux-debug` / `linux-release` | Debug/RelWithDebInfo | GCC 14+ in CI, vcpkg |

The checked-in Visual Studio solution is `vc18/otclient.sln`, with Debug/OpenGL/
DirectX configurations for x64/x86. The client docs require Visual Studio 2026
with the v145 toolset. The current machine has a VS 18/v145 toolset; the client
CMake configure was run during this inventory.

### Build/runtime notes

- MSVC uses C++20 (`src/CMakeLists.txt`); non-MSVC uses C++23.
- Unity builds and precompiled headers are on by default; debug/tests may turn
  them off.
- The client uses LuaJIT.
- `OTCLIENT_BUILD_TESTS` requires the `tests` vcpkg manifest feature; the
  `windows-tests` / `linux-debug` presets provide it.
- CI builds Windows (CMake and VS solution), Linux, macOS, Android, Docker, and
  browser variants. Linux runs CTest; Windows CI currently builds only.
- CI `reusable-checks` runs yamllint, LuaJIT syntax checks, `xmllint`, luacheck
  (advisory), and cppcheck (advisory).

## 8. Server/client integration checklist

1. Finish/verify the OTClient build in `game_client/`.
2. Acquire a 13.10 asset pack and install it at
   `game_client/data/things/1310/`; optionally sounds at
   `game_client/data/sounds/1310/`.
3. Set `Services.clientAssets.enabled = false` for offline runs.
4. Add the local server entry in `init.lua` with protocol `1310`, host
   `127.0.0.1`, login port `8080`, HTTP login enabled.
5. Start the server with matching ports:
   `tfs --offline --http-port=8080 --game-port=7172 --status-port=7171`.
6. Log in as `1/1`; verify the five characters appear.
7. Select a character and verify map rendering, walking, and an action trigger.
8. Keep the client and server logs; client logs go to the work directory as
   `otclient.log`.

## 9. Current gaps and risks

- **No assets in the clone.** Client cannot render 13.10 until a pack is added.
- **Auto-downloader is online by default.** Disable it for offline tests.
- **Default client version is 860.** Set the local server entry/protocol to 1310.
- **Default login port is 7171.** For 13.10 HTTP login, use the HTTP port
  (8080), not the game port (7172).
- **No protocol/login integration tests** in the client test suite.
- **C++ standard divergence:** server C++23, client C++20 on MSVC; do not link
  them into one binary casually.
- **Licensing:** client MIT, server GPL-2.0, client assets may be proprietary.
- **Build toolchain:** client docs target VS 2026/v145; verify the local
  compiler/toolset before treating the build as reproducible.

## 10. Recommended next work

1. Complete and record a successful `windows-debug` client build.
2. Create the 13.10 asset staging directory and a local-only `init.lua` profile.
3. Add a launcher/test profile that starts TFS on loopback and the client with
   the matching host/port/version.
4. Add a client-side smoke test or scripted login path after assets are
   available.
5. Only then consider old-protocol support; it is a server-backend problem, not
   a client configuration change.
