# AGENTS.md

The Forgotten Server (TFS) is a C++23 MMORPG server emulator. The repository holds two source trees: the server in `src_server/` (C++ engine in `src_server/src/`, runtime Lua/XML datapack in `src_server/data/`, loaded at runtime so datapack edits do not need a rebuild) and the vendored OTClient in `src_client/`. Shared launch contracts live in `session/`, cross-cutting scripts in `dev_tools/`. MySQL/MariaDB persistence is required outside offline mode.

**All server paths below are relative to `src_server/`.** Configure and build from there, and run the server with `src_server/` as the working directory.

## Build and run

- Canonical build is CMake + vcpkg. Set `VCPKG_ROOT` before configuring; the `vcpkg` preset in `CMakePresets.json` reads it. `vc17/theforgottenserver.sln` is a separately maintained Visual Studio project and is not used by CI or releases.
- Configure and build from `src_server/`: `cmake --preset vcpkg` then `cmake --build --preset vcpkg --config RelWithDebInfo`. Output goes to `src_server/build/<Config>/`.
- Defaults are Lua (not LuaJIT), libmariadb, HTTP on, unity build on, tests off. Relevant switches: `-DBUILD_TESTING=ON`, `-DUSE_LUAJIT=ON`, `-DUSE_LIBMYSQL=ON`, `-DHTTP=OFF`, `-DENABLE_UNITY_BUILD=OFF`.
- Unity builds are on by default and can hide missing includes; reconfigure with `-DENABLE_UNITY_BUILD=OFF` when diagnosing compile/link errors.
- Non-Windows builds use `-Werror` plus `-Wold-style-cast` and `-Wnon-virtual-dtor`. C++23 means Ubuntu CI uses `g++-14`; older distro compilers fail.
- Run the server from `src_server/`, e.g. `build/Debug/tfs.exe` or `build/RelWithDebInfo/tfs`. `data/`, `config.lua`, and `key.pem` are resolved relative to the working directory.
- Asset paths are overridable, so a test never copies files into `data/`: `--items-otb=`, `--items-xml=`, `--map-file=`, `--spawn-file=`, `--house-file=`, `--database=`, or `--session=<file.json>` for all of them at once. See `session/README.md`.
- If `config.lua` is absent it is copied from `config.lua.dist`. `config.lua` is untracked: change the template in `config.lua.dist` (and `ConfigManager`) instead. New config keys also need a `ConfigManager` enum/load entry and, if scripts should read them, a `configKeys` registration in `src/luascript.cpp`.
- Startup requires a reachable MySQL/MariaDB with `schema.sql` imported. Pending `data/migrations/*.lua` run automatically. `MYSQL_HOST`, `MYSQL_USER`, `MYSQL_PASSWORD`, `MYSQL_DATABASE`, `MYSQL_SOCK`, and `MYSQL_PORT` override `config.lua`.
- Docker uses Alpine system packages; Docker and release builds both set `-DUSE_LUAJIT=ON`, while the default local CMake build uses Lua. Check Lua behavior under both when relevant.

## Tests

- Configure and build with tests: `cmake --preset vcpkg -DBUILD_TESTING=ON`, then `cmake --build --preset vcpkg --config Debug`.
- Run all: `ctest --test-dir build -C Debug --output-on-failure`. Run one: `ctest --test-dir build -C Debug -R test_base64`.
- Each test source is its own Boost.Test executable and defines `BOOST_TEST_MODULE`; add new files to `src/tests/CMakeLists.txt` or `src/http/tests/CMakeLists.txt`.
- `test_login` and `test_cacheinfo` need MariaDB at `0.0.0.0:3306` with user/password/database `forgottenserver` and `schema.sql` loaded. They modify tables and truncate `players_online`; never point them at a live server database.
- CTest names are the file stems (`test_base64`, `test_cacheinfo`, ...). There is no Lua test suite; validate datapack changes by starting the server.

## Code layout and change rules

- `src_server/src/CMakeLists.txt` explicitly lists every source and header (`tfs_SRC`, `tfs_HDR`, plus `tfs_MAIN` for `main.cpp`); add new files there. The `vc17` `.vcxproj` and `.filters` have separate explicit lists and are kept in sync by hand. HTTP files also go in `src/http/CMakeLists.txt`.
- `src/main.cpp` only parses arguments and calls `startServer()`; bootstrapping lives in `src/otserv.cpp`. Launcher-supplied paths are validated up front by `Session::validatePaths` (`src/launchsession.cpp`) so a bad path is a startup error rather than a crash inside a parser.
- Gameplay uses global task queues: `g_dispatcher` for main-thread tasks, `g_scheduler` for timed events, and `g_databaseTasks` for async SQL. Use these instead of ad-hoc threads.
- New Lua bindings are registered in `LuaScriptInterface::registerFunctions()` in `src/luascript.cpp` and declared in `src/luascript.h`; user-facing Lua helpers live under `data/lib/core/`.
- Lua scripts are loaded recursively from fixed `data/` directories; XML manifests such as `data/actions/actions.xml` bind item IDs/events to scripts. `data/global.lua` loads `data/lib/lib.lua`.
- Schema changes need both `schema.sql` for fresh installs and a migration. Migration file `<N>.lua` migrates database version N to N+1 and defines `onUpdateDatabase()` returning true on success. The highest-numbered file is a no-op sentinel returning false: replace it with the real upgrade, add the next-numbered sentinel, and bump `db_version` in `schema.sql`.

## Formatting and checks

- CI pins clang-format 19.1.7 and checks only `src_server/src/*.{cpp,h}` (not `src/http`). Use that version to avoid unrelated diffs. The CMake `format` target hardcodes `/usr/game/clang-format`, so it does not work on Windows.
- Lua changes are syntax-checked with Lua 5.4 (`luac -p`), must be clean under `luaformatter` (CI rewrites all `.lua` files and fails on any diff), and luacheck is advisory only. XML files are checked with `xmllint --noout`.

## Offline SQLite mode

- The self-contained build is described in `OFFLINE_SERVER_PLAN.md` and `README-OFFLINE.md`.
- Use the `offline` / `offline-tests` presets. They select SQLite, disable MySQL, and use LuaJIT (the datapack is not Lua 5.5-compatible).
- `tfs --offline` forces loopback binding, creates `data/offline.sqlite` on first run, and seeds account `1/1` plus five characters.
- Keep `schema.sql` and `schema_sqlite.sql` in sync; `python dev_tools/check_schema_parity.py` checks this (run it from the repository root).
- SQLite runs `schema_sqlite.sql`; never run the MySQL migrations in `data/migrations` against it.
- The default `vcpkg` preset still builds the MySQL backend; do not break it when changing the database layer.
- OTClient is vendored in `src_client/` and tracked by this repository. Read `GAME_CLIENT_INVENTORY.md` before changing client login/assets behavior.

## Launch sessions

- A **session** is one JSON file naming the client assets to render with and the files the server starts from. It is the contract shared by the client's session menu, the server, and Remere's Map Editor Redux. Schema and handshake: `session/README.md`, `session/session.schema.json`.
- The server reports startup success *and failure* through `--ready-file`, with `--ready-token` echoed back so a stale record cannot be mistaken for a live one. Always check `status` and `token` when consuming it.
- `--parent-pid=<pid>` makes the server exit once that process is gone; the client additionally puts it in a Windows job object so it cannot outlive the client.
- Client side: `modules/client_localserver` stores and launches sessions; `modules/game_things/things.lua` resolves assets as CLI flags, then session, then the `asset-dir` setting, then `OTCLIENT_ASSET_DIR`, and finally the unchanged `data/things/<assetVersion>/` default. External folders are mounted into the virtual file system at `/session/things`; nothing is mounted for a plain launch.
- `assetVersion` selects the DAT attribute layout and is never inferred from the protocol - the wrong layout renders garbage instead of failing. Set it explicitly or name the folder so it ends in the version digits.
- Checks: `python dev_tools/validate_session.py <session>` and `python dev_tools/session_smoke_test.py` (add `--with-client` for the client half, which needs a desktop session to render in).
