# Offline Self-Contained Server Plan

Status: implemented (MVP)
Scope: server only
Protocol: TFS 13.10/13.11 (unchanged)
Last updated: 2026-10-30

## 1. Goal

Build a compact, fully local TFS distribution for map/script testing.

Runtime requirements:

- no installed MySQL/MariaDB
- no external web server or AAC
- no internet access
- all listeners bound to `127.0.0.1`
- first run creates the database and demo account
- login `1/1` with five characters: Sorcerer, Druid, Paladin, Knight, GM
- the bundled map and scripts work normally
- a map editor or launcher can start/stop the server and wait for readiness

The server remains a 13.10 server. The universal client and its legacy asset
packs are a separate project.

Proposed distribution layout:

```text
tfs-offline/
  tfs.exe
  data/
  config.lua
  key.pem
  LICENSE
  README-OFFLINE.md
  THIRD_PARTY_NOTICES.md
  schema_sqlite.sql        (optional, for debugging)
```

## 2. Non-goals

Do not change in this project:

- `CLIENT_VERSION_MIN` / `CLIENT_VERSION_MAX`
- `ProtocolGame` packet layout or version checks
- `items.otb`, `items.xml`, or OTBM map format
- 7.4/8.6/10.98 protocol adapters
- OTClient code
- client asset conversion
- gameplay parity or 7.4 mechanics

The 13.10 protocol and data remain the single source of truth.

## 3. Architecture decisions

1. **SQLite is the primary embedded database.**
   - Single file, no service.
   - File-backed, not `:memory:`, because `DatabaseTasks` opens a separate
     database connection.
   - Use WAL mode and a busy timeout.

2. **Keep MySQL/MariaDB as the default build.**
   - Upstream-style builds keep working.
   - The offline build selects SQLite with a CMake option.
   - Isolate backend-specific code so upstream merges stay manageable.

3. **Keep the embedded HTTP login.**
   - The current 13.10 login flow creates a session token through HTTP.
   - Bind HTTP to loopback; do not compile it out.
   - No external AAC is required.

4. **Keep the current working-directory data model for the MVP.**
   - The launcher sets the working directory to the package root.
   - Add `--data-dir`/`--map` later only if the editor needs arbitrary paths.

5. **Seed the demo account as data.**
   - No engine special cases for account `1`.
   - Seed only when missing; repeated startups must be idempotent.

## 4. Workstream A: Database backend abstraction

### Changes

- Keep `Database` as the public facade used by gameplay.
- Add a backend interface for:
  - connect
  - execute
  - store query
  - escape string/blob
  - last insert ID
  - transaction begin/commit/rollback
  - client version string
  - max packet size
  - table-exists / setup checks
- Refactor `DBResult` to use a backend cursor rather than `MYSQL_ROW`.
  - Keep `getNumber`, `getString`, `hasNext`, and `next` compatible.
  - MySQL wraps `MYSQL_RES`.
  - SQLite wraps `sqlite3_stmt`.
- Move MySQL-specific code into `src/database_mysql.cpp`.
- Add `src/database_sqlite.cpp`.
- Remove the unconditional `<mysql/mysql.h>` from `src/otpch.h`.
- Add CMake options:
  - `USE_SQLITE` (new, default `OFF`)
  - `USE_MYSQL` (new, default `ON`)
  - reject enabling both
- Add SQLite to `vcpkg.json` behind a `sqlite` feature.
- Update `src/CMakeLists.txt` and, if still maintained, the `vc17` project.

### SQLite connection behavior

- Open a file-backed database.
- On every connection:
  - `PRAGMA journal_mode=WAL`
  - `PRAGMA foreign_keys=ON`
  - `PRAGMA busy_timeout=5000`
- Open the `DatabaseTasks` connection inside its worker thread.
- Keep the existing recursive mutex serialization for the singleton.
- Use `BEGIN IMMEDIATE` for write transactions where appropriate.
- Return a fixed large max packet size instead of querying
  `SHOW VARIABLES LIKE 'max_allowed_packet'`.

## 5. Workstream B: SQL compatibility and schema

### Query compatibility

Prefer a thin compatibility layer over rewriting every query.

Add SQLite user-defined functions:

- `INET6_ATON(text) -> blob`
- `INET6_NTOA(blob) -> text`

This keeps existing IP-related queries in `ban.cpp`, `iologindata.cpp`,
`protocolgame.cpp`, and `http/login.cpp` mostly unchanged.

Handle the remaining backend-specific cases explicitly:

| MySQL usage | SQLite handling |
| --- | --- |
| `SHOW VARIABLES LIKE 'max_allowed_packet'` | fixed configured value |
| `information_schema` table checks | `sqlite_master` |
| `OPTIMIZE TABLE` | no-op |
| `TRUNCATE` in tests | `DELETE FROM` |
| `UNHEX(password)` in HTTP login | select the hex SHA-1 and compare directly |
| `SHA1(...)` in tests | insert a precomputed hash, or add a test UDF |
| MySQL DDL | `schema_sqlite.sql` |

Do not depend on `UNHEX` or `SHA1` in production queries after the login
simplification.

### Schema

- Add `schema_sqlite.sql`.
- Convert the current 32-table MySQL schema:
  - `INT ... AUTO_INCREMENT` -> `INTEGER PRIMARY KEY AUTOINCREMENT`
  - remove `UNSIGNED`
  - `BINARY`/`VARBINARY` -> `BLOB`
  - remove `ENGINE`, `CHARACTER SET`, and MySQL index syntax
  - `MEMORY` tables become normal tables
  - convert `KEY` declarations to indexes
  - preserve foreign keys and defaults
- Seed `server_config.db_version` to the current schema version.
- Keep `schema.sql` for the MySQL backend.
- Add a schema conversion/check script so the two schemas do not drift.

### Migrations

The existing `data/migrations/*.lua` files contain MySQL-specific DDL.
Do not run them against SQLite.

For the offline database:

- create the full schema at the current version
- set `db_version` to the current value
- skip the MySQL migration loop for SQLite
- on version mismatch, either:
  - recreate the offline database, or
  - run dedicated SQLite migrations added later

For the MVP, document that the offline database can be deleted and rebuilt.

### DatabaseManager

Add backend-aware implementations for:

- `isDatabaseSetup`
- `updateDatabase`
- `optimizeTables`

MySQL behavior stays unchanged.

## 6. Workstream C: Offline bootstrap and demo data

Add an `--offline` startup mode and a small bootstrap module.

Proposed file: `src/offline.cpp` / `src/offline.h`.

### Startup sequence

1. Load config.
2. Apply offline defaults.
3. Connect to SQLite.
4. Create schema if the database is empty.
5. Ensure `server_config.db_version` is current.
6. Load vocations, items, scripts, and the map.
7. Seed the demo account and characters if missing, using the map town temple
   position.
8. Start services and HTTP login.
9. Write readiness information.

Seeding after map load allows the characters to spawn at a valid temple.

### Seed data

Account:

- id `1`
- name `1`
- email `1`
- password `1`, stored as hex SHA-1
- normal account type
- no two-factor secret

Players:

| Character | Vocation | Group |
| --- | --- | --- |
| Sorcerer | Sorcerer (1) | player (1) |
| Druid | Druid (2) | player (1) |
| Paladin | Paladin (3) | player (1) |
| Knight | Knight (4) | player (1) |
| GM | none/whatever | god (6) |

Rules:

- all five belong to account 1
- GM uses `group_id = 6` from `data/XML/groups.xml`
- set `town_id` and temple position from the loaded map
- seed only if the account/players are missing
- do not duplicate characters on restart

Basic equipment is optional. Add it only if map/script testing needs it.

## 7. Workstream D: Local-only networking

### Configuration

Offline mode must force or validate:

```lua
ip = "127.0.0.1"
bindOnlyGlobalAddress = true
enableTwoFactorAuth = false
startupDatabaseOptimization = false
serverSaveShutdown = false
```

`ip = "127.0.0.1"` alone is not enough. `src/server.cpp` listens on `::`
unless `bindOnlyGlobalAddress` is true.

### Code changes

- Add `ConfigManager::OFFLINE_MODE`.
- Add `ConfigManager::applyOfflineDefaults()` and call it immediately after
  `ConfigManager::load()` in `src/otserv.cpp`.
- Refuse to start if offline mode resolves to a non-loopback listen address.
- Add the same validation for the HTTP listener.
- Bypass `acceptConnection()` throttling for loopback in offline mode.
- Consider relaxing protocol-status connection throttling for loopback.
- Keep the status protocol enabled on loopback for readiness checks.

### CLI

Extend `src/main.cpp`:

```text
--offline
--status-port=7171
--ready-file=<path>
--pid-file=<path>
```

Keep the existing:

```text
--config=<path>
--ip=<address>
--http-port=<port>
--game-port=<port>
```

For parallel test instances, the launcher must be able to select status and
HTTP ports.

## 8. Workstream E: Lifecycle and editor contract

### Readiness

After HTTP, the game server, and scripts are ready, write a machine-readable
readiness file, for example:

```json
{
  "pid": 1234,
  "gamePort": 7172,
  "statusPort": 7171,
  "httpPort": 8080
}
```

Alternatively, print a stable line:

```text
TFS_READY game=7172 status=7171 http=8080
```

The editor/launcher should not parse arbitrary startup logs.

### Shutdown

- Rely on the existing SIGINT/SIGTERM/SIGBREAK handling for a clean save and
  shutdown.
- The launcher must wait for the process to exit instead of force-killing it
  immediately.
- If cross-platform shutdown becomes unreliable, add a loopback-only control
  endpoint with a per-session token.

### Editor launch contract

1. Create or choose a package/data directory.
2. Ensure the SQLite database exists or let the server bootstrap it.
3. Allocate free loopback ports.
4. Start `tfs --offline --ready-file=...`.
5. Wait for the ready file.
6. Connect the universal client to `127.0.0.1`.
7. On editor exit, request shutdown and wait for clean termination.

The MVP does not need live map reload. Save the map, restart the server, and
reconnect.

## 9. Workstream F: Packaging

### Build configuration

- Add an `offline` CMake configure preset:
  - `-DUSE_SQLITE=ON`
  - `-DUSE_MYSQL=OFF`
  - `-DBUILD_TESTING=OFF`
- Add an `offline-tests` preset with `-DBUILD_TESTING=ON`.
- Keep the current `vcpkg` preset as the default MySQL build.

### Distribution

- Prefer static linking on Windows for the offline build.
- Add `install()` rules for:
  - `tfs`
  - `data/`
  - `config.lua.dist`
  - `key.pem`
  - `LICENSE`
  - `README-OFFLINE.md`
  - `THIRD_PARTY_NOTICES.md`
  - optional `schema_sqlite.sql`
- Add CPack or a packaging script that produces a zip.
- Include third-party license notices where required.
- Add runtime SQLite files to `.gitignore`:
  - `*.sqlite`
  - `*.sqlite-wal`
  - `*.sqlite-shm`

## 10. Workstream G: Tests and CI

### Database tests

- Run the same database contract tests against MySQL and SQLite.
- Cover:
  - connect
  - execute/select
  - result column lookup
  - escaping
  - last insert ID
  - transactions and rollback
  - large inserts via `DBInsert`
  - async `DatabaseTasks` using a second connection
  - concurrent access through the singleton

### Offline tests

- Empty directory -> schema created -> account and five characters seeded.
- Restart -> no duplicate seed data.
- HTTP login with `1/1`.
- Character load/save round trip.
- Map load with the bundled map.
- Delete database -> fresh demo state.
- Corrupt/old schema version -> clear error or documented rebuild.

### Network tests

- Integration test starts the server and verifies only loopback listeners.
- Refuse to start when offline mode is configured with a public interface.
- Game, status, and HTTP ports are reachable on `127.0.0.1`.
- No external database is required.

### CI

- Add an SQLite/offline CI job with no MariaDB service.
- Keep the existing MariaDB job to protect the default backend.
- Add a schema drift check between `schema.sql` and `schema_sqlite.sql`.
- Add the offline smoke test to CTest.

### Existing tests

Refactor `src/http/tests/test_login.cpp` and `test_cacheinfo.cpp`:

- replace hardcoded `0.0.0.0` and `forgottenserver` credentials
- use a temporary SQLite database for the offline test run
- replace `TRUNCATE` with `DELETE FROM`

## 11. File-level change map

| Area | Files |
| --- | --- |
| Backend abstraction | `src/database.h`, `src/database.cpp`, new `src/database_mysql.cpp`, new `src/database_sqlite.cpp` |
| Async DB | `src/databasetasks.cpp`, `src/databasetasks.h` |
| DB setup/migrations | `src/databasemanager.cpp`, `src/databasemanager.h` |
| Precompiled header | `src/otpch.h` |
| Offline mode | new `src/offline.cpp`, `src/offline.h` |
| Config | `src/configmanager.h`, `src/configmanager.cpp` |
| CLI | `src/main.cpp` |
| Startup | `src/otserv.cpp` |
| Networking | `src/server.cpp`, `src/http/http.cpp` |
| Login | `src/http/login.cpp` |
| Schema | `schema_sqlite.sql` (new), `schema.sql` (unchanged) |
| Seed/config | `data/offline/`, `config.lua.dist` or `config.offline.lua` |
| Build | `CMakeLists.txt`, `src/CMakeLists.txt`, `CMakePresets.json`, `vcpkg.json` |
| VS project | `vc17/theforgottenserver.vcxproj`, `.filters` if maintained |
| Packaging | new `README-OFFLINE.md`, install/CPack rules |
| Tests | `src/tests/CMakeLists.txt`, `src/http/tests/CMakeLists.txt`, new offline test sources, CI workflows |

## 12. Milestones

### M1 — SQLite foundation

- backend interface
- SQLite connect
- schema creation
- basic query/result support
- login and character read path working

### M2 — Full SQLite compatibility

- remaining SQL translation
- transactions and async tasks
- save/load and map persistence
- database tests on both backends

### M3 — Offline bootstrap

- `--offline`
- loopback enforcement
- schema bootstrap
- account `1/1` and five characters
- local HTTP login

### M4 — Lifecycle

- ready file / status ports
- clean shutdown
- editor launch contract
- connection-throttling adjustments

### M5 — Packaging

- offline preset
- static Windows build
- install/zip output
- documentation

### M6 — Hardening

- full CI matrix
- schema drift check
- no-external-service verification
- repeated startup and failure-case tests

The database port is the largest workstream. The rest is comparatively small.

## 13. Acceptance criteria

The server is complete when a machine with no MySQL/MariaDB installed can:

1. Extract the package.
2. Run `tfs --offline`.
3. Get a created SQLite database with seeded demo data.
4. See listeners only on `127.0.0.1`.
5. Log in as `1/1`.
6. See five characters.
7. Load the bundled map.
8. Walk, trigger actions, and run scripts.
9. Restart and retain character changes.
10. Delete the database and return to the initial demo state.
11. Stop cleanly when the launcher exits.

Verify no listener is bound to `0.0.0.0` or `::`.

## 14. Risks and open decisions

- **SQL dialect leakage.** Hidden MySQL assumptions may surface in gameplay
  paths. The database contract tests are the safety net.
- **Schema drift.** Two schemas can diverge. Add a generator/check step.
- **Separate DatabaseTasks connection.** File-backed SQLite with WAL is safer
  than `:memory:` for this architecture.
- **Thread safety.** The existing singleton mutex serializes the main
  connection; verify the async connection independently.
- **Upstream mergeability.** Keep SQLite behind a compile option and keep the
  default MySQL build untouched.
- **Data version.** The server remains 13.10; old client asset packs are a
  client-side concern and out of scope here.
- **Shutdown reliability.** If signal handling is unreliable on Windows, add a
  loopback control endpoint rather than force-killing the process.

## 15. Implementation notes

This plan has been implemented in the `offline-sqlite` branch.

Delivered:

- compile-time MySQL/SQLite database backends, with MySQL remaining the default
- `schema_sqlite.sql` and a schema parity checker
- SQLite compatibility functions for `INET6_ATON`, `INET6_NTOA`, `UNHEX`, `SHA1`
- file-backed SQLite with WAL, foreign keys, and a separate `DatabaseTasks`
  connection
- `--offline`, `--ready-file`, `--pid-file`, and `--status-port`
- forced loopback binding for game, status, and HTTP listeners
- demo account `1/1`, five seeded characters, and GM group assignment
- LuaJIT in the offline presets because the datapack is not Lua 5.5-compatible
- CMake `offline` / `offline-tests` presets, install rules, and CPack zip output
- offline tests for schema, queries, blobs, transactions, async database tasks,
  character load/save round-trip, seeding, ready-file output, and HTTP login
- a CTest offline smoke test that starts the server, logs in through HTTP,
  verifies all five characters, and stops the process
- an offline CI workflow with no MariaDB service

Verification performed:

- offline Debug build and all 11 CTest tests pass
- packaged install starts outside the source tree, creates SQLite data, seeds
  five characters, and logs in as `1/1` through the local HTTP endpoint
- game, status, and HTTP listeners bind only to `127.0.0.1`
- CPack produces `tfs-offline-1.7-win64.zip` without runtime DB files
- MySQL backend still compiles with `USE_MYSQL=ON`

Deferred:

- dedicated SQLite migration files for future schema versions
- static triplet build (the current Windows package carries vcpkg runtime DLLs)
- map-editor launcher and universal client