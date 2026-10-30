# Offline Server

This is the self-contained SQLite build of The Forgotten Server. It runs
without a MySQL/MariaDB service and binds all listeners to `127.0.0.1`.

## Run

1. Keep `data/`, `key.pem`, `config.lua`, and `schema_sqlite.sql` next to the
   executable.
2. Run:

```text
tfs --offline
```

The first launch creates `data/offline.sqlite` and seeds the demo account.

## Demo login

- Account: `1`
- Password: `1`
- Characters:
  - Sorcerer
  - Druid
  - Paladin
  - Knight
  - Gamemaster (group 6)

The account is seeded only when it is missing. Restarting the server does not
duplicate characters.

## Network

Offline mode forces:

```lua
ip = "127.0.0.1"
bindOnlyGlobalAddress = true
```

Game, status, and HTTP login listeners are only reachable from the local
machine. The HTTP login endpoint is embedded in the server; no AAC or external
web server is required.

## Runtime files

- `data/offline.sqlite` — character/account/world persistence
- `data/offline.sqlite-wal`
- `data/offline.sqlite-shm`

Delete the database files to return to the initial demo state.

## Useful options

```text
--offline
--config=config.lua
--game-port=7172
--status-port=7171
--http-port=8080
--ready-file=runtime.json
--pid-file=server.pid
```

`--ready-file` writes the selected ports and PID after startup, for editor or
launcher integration.

## Building

Use the offline presets:

```text
cmake --preset offline
cmake --build --preset offline --config RelWithDebInfo
```

The offline preset uses LuaJIT, matching the release and Docker builds and
avoiding Lua 5.5 incompatibilities in the datapack.

For tests:

```text
cmake --preset offline-tests
cmake --build --preset offline-tests --config Debug
ctest --test-dir build -C Debug --output-on-failure
```

The default CMake presets still build the MySQL/MariaDB backend.
