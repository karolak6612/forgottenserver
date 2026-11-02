# OTClient Inventory

Status: source mapped; `windows-debug` build verified  
Repository: `https://github.com/opentibiabr/otclient`  
Checkout: `game_client/` (vendored into this server repository)  
Upstream commit: `1fcea26f23ef1d1857103ef446c0190955523ca8` (`4.1-32-g1fcea26f`)  
License: MIT (client) / GPL-2.0 (server)  
Target for this project: protocol **1310** against the offline TFS server  
Implementation plan: [`CLIENT_LEGACY_ASSET_PLAN.md`](CLIENT_LEGACY_ASSET_PLAN.md)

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

### Module groups

| Group | Representative modules |
| --- | --- |
| Core/runtime | `corelib`, `gamelib`, `modulelib`, `startup` |
| Client shell | `client`, `client_assets`, `client_entergame`, `client_serverlist`, `client_localserver`, `client_options`, `client_topmenu`, `client_bottommenu`, `client_background`, `client_debug_info`, `client_locales`, `client_styles`, `client_terminal` |
| Game UI | `game_interface`, `game_things`, `game_walk`, `game_inventory`, `game_containers`, `game_skills`, `game_battle`, `game_minimap`, `game_console`, `game_hotkeys`, `game_actionbar`, `game_market`, `game_store`, `game_outfit`, `game_playermount`, `game_questlog`, `game_cyclopedia`, `game_compendium`, `game_forge`, `game_wheel`, `game_proficiency`, `game_blessing`, `game_prey`, `game_imbuing`, `game_shop` |
| Optional mods | `client_mods`, `client_profiles`, `client_textedit`, `game_bot`, `game_buttons`, `game_itemselector`, `game_tasks` |

Map rendering is in the C++ layer (`src/client/map*.cpp`, `uimap.cpp`,
`mapview.cpp`), not a Lua module. The client is not a map editor:
`TOGGLE_FRAMEWORK_EDITOR` is OFF by default. The server's OTBM remains the map
source of truth.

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

## 4b. Local test sessions

The client can store named **sessions** and launch the server for them. A
session names the client assets to render with and the files the server starts
from; `launch/README.md` is the contract, shared with Remere's Map Editor
Redux.

`modules/client_localserver/`:

| File | Purpose |
| --- | --- |
| `session.lua` | Read/write `/sessions/*.json`, resolve paths, validate before launching |
| `launcher.lua` | Start the server as a managed child, poll the ready record, log in |
| `localserver.lua` | Session list and the launch flow |
| `sessioneditor.lua` | The editor: every path in one place, with per-field validation |

Entry point: the **Local Server** button in the Enter Game window. Headless:

```text
otclient.exe --session=<file.json>
otclient.exe --client-dir=<folder> --asset-version=740
otclient.exe --session=<file> --session-result=<file> --exit-after-login
```

### Asset resolution

`modules/game_things/things.lua` picks the first of:

1. `--client-dir=` / `--dat=` / `--spr=`
2. the session's `client.dir` / `client.dat` / `client.spr`
3. the `asset-dir` setting
4. `OTCLIENT_ASSET_DIR`
5. the unchanged `/data/things/<assetVersion>/` default

An external folder is mounted into the virtual file system at
`/session/things` (sounds at `/session/sounds`) using the mount-point argument
now passed through by `ResourceManager::addSearchPath`. With no session,
nothing is mounted and the installed-pack path runs exactly as before, so a
plain launch carries no regression risk.

`assetVersion` is never inferred from the protocol: the DAT has no usable
version marker and the wrong layout family renders garbage rather than failing.
It must be explicit, or derivable from trailing digits in the folder name
(`Tibia740`, `clients/1098`).

### Managed child processes

`Platform` gained `startChildProcess`, `isChildProcessRunning`,
`terminateChildProcess` and `pickFile`. On Windows the child joins a job object
with `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`, so a server started by the client
cannot outlive it even if the client is killed; the server is also given
`--parent-pid`. `pickFile` wraps `GetOpenFileNameW`, and returns an empty
string where there is no native dialog, leaving the editor's fields as plain
text entry.

## 5. Client assets

Versioned client assets are not committed; they stay in the standard ignored
layout:

```text
data/things/<version>/Tibia.dat
data/things/<version>/Tibia.spr
data/things/1310/                # modern metadata (appearances/staticdata)
data/sounds/<version>/           # optional
```

### Native matching rule

Legacy clients are **never** mixed with the 13.10 `items.otb`. Each test uses
one matching stack:

```text
server map + server items.otb + client Tibia.dat + Tibia.spr
```

For example, the 8.60 test uses `realmap.otbm`, `Tibia860/items.otb`,
`data/things/860/Tibia.dat`, and `Tibia.spr`. The server still speaks protocol
1310/1311; item IDs are native to the selected OTB.

### 13.10 default

The 13.10 server/datapack remains the default. The modern client path uses the
13.10 `appearances`/`staticdata` metadata under `data/things/1310/`. The full
13.10 sprite sheets are not downloaded by the bootstrap script; the tested
legacy path is native.

### Bootstrap

```powershell
tools\bootstrap_client_assets.ps1
```

This downloads the 13.10 metadata files and copies the local
`game_client/test_clients/Tibia*` DAT/SPR pairs into `data/things/<version>/`.
It does not commit any assets.

The auto-installer (`modules/client_assets`) is disabled in
`game_client/init.lua` for offline work. Do not move the runtime source of
truth: the client's asset contract requires `data/things/<version>/` and
`data/sounds/<version>/` (see client `AGENTS.md`).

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
| `modules/client_localserver/` | Local test sessions: storage, validation, server launch, login |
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
with the v145 toolset.

### Verified local configure (Windows)

The `windows-debug` configure completed successfully in this checkout. The
build used VS 2026 (`cl` 19.51), Ninja, and vcpkg manifest mode:

```powershell
# From a VS 2026 x64 developer prompt:
cmake --preset windows-debug `
  -DCMAKE_MAKE_PROGRAM="C:/Program Files/Microsoft Visual Studio/18/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/Ninja/ninja.exe"
```

The full build completed successfully (192 build steps, ~25 MB executable):

```text
game_client/otclient.exe
game_client/build/windows-debug/
```

With `TOGGLE_BIN_FOLDER=OFF` (the default), the executable and its runtime
DLLs are emitted into `game_client/`. Build outputs and DLLs are ignored by
Git, so only source and configuration are tracked.

### Local openal-soft workaround

OpenAL Soft 1.25.2 fails to compile with MSVC 14.52 (`error C3889` in
`alc/alc.cpp`; vcpkg issue #50596). vcpkg selects 14.52 even when the developer
prompt uses 14.51, so this checkout carries a local overlay port:

```text
game_client/overlay-ports/openal-soft/
  005-fix-msvc-ranges.patch
```

The patch replaces a `std::ranges` pipeline in `UpdateDeviceParams` with
equivalent nested loops. It is a build-compatibility patch only; the OpenAL
behaviour is unchanged. `vcpkg-configuration.json` already points at
`overlay-ports`, so no build command changes are required.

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

1. Build the client (`cmake --build --preset windows-debug`).
2. Bootstrap assets: `tools\bootstrap_client_assets.ps1`.
3. Choose a native profile:
   ```powershell
   tools\run_legacy_profile.ps1 -Version 1098 -RunSeconds 90
   ```
   Use 1098, 860, 800, or 740. The runner swaps the matching map and
   `items.otb`, starts the server, and restores 13.10 afterward.
4. Start the client with the matching asset version:
   ```powershell
   $env:OTCLIENT_ASSET_VERSION = '1098'
   game_client\otclient.exe
   ```
   For automation:
   ```powershell
   tools\client_smoke_test.ps1 -AssetVersion 1098
   ```
5. Log in as `1/1`; verify the five characters appear.
6. Select a character and verify map rendering, walking, and an action trigger.
7. Keep the client and server logs; client logs go to the work directory as
   `otclient.log`.

## 9. Current gaps and risks

- **A layout feedback loop can stop the client before it shows its window.**
  `GraphicalApplication::run()` does `poll()` *before* `g_window.show()`, so an
  endless relayout in that first poll leaves the process alive, burning a core,
  with no GUI and no further events or timers - and `otclient.log` simply ends
  at `Startup done :]`. The trigger found here was `MiniWindowContents` with
  `fit-children: true`: the MiniWindow sizes its contents panel, so a panel that
  resizes itself to its children fights that forever. Use a plain
  `layout: verticalBox` on `MiniWindowContents`, as every stock module does.
  To diagnose: `cdb -pv -p <pid> -c "~0k 40; qd"` and look for
  `UIVerticalLayout::internalUpdate` under `executeDeferEvents`.
- **Assets are local-only.** Bootstrap them with
  `tools\bootstrap_client_assets.ps1`; do not commit them.
- **13.10 sprite sheets are not installed.** The 13.10 metadata is present for
  the modern path; legacy native tests use the local 7.4-10.98 DAT/SPR packs.
- **Legacy native content is only as complete as the DAT.** Missing IDs use a
  placeholder and are logged.
- **Server datapack remains 13.10.** Old maps may log 13.10 monster/outfit/loot
  mismatches; map rendering is the verified target.
- **Animation fallback:** `item-ticks-per-frame: 250` for legacy DATs; verify
  water/torch speed per client version.
- **Client tests not run yet.** The `windows-tests` preset has not been built.
- **C++ standard divergence:** server C++23, client C++20 on MSVC; do not link
  them into one binary casually.
- **Licensing:** client MIT, server GPL-2.0, client assets may be proprietary.
- **Build toolchain:** client docs target VS 2026/v145; MSVC 14.52 currently
  needs the local openal-soft overlay patch described above.
- **Vendored client size:** the client source adds roughly 52 MB to the server
  repository; its build tree and versioned assets remain ignored.

## 10. Recommended next work

1. Run native client smoke tests for 8.60, 8.00, and 7.40 (10.98 already passes).
2. Add an in-game asset-version selector (the setting/env path is functional).
3. Build and run the `windows-tests` client preset.
4. Record animation/visual checks and finalize the native profile docs.
5. Keep the 13.10 server/map/OTB as the default; do not reintroduce
   cross-version mapping.
