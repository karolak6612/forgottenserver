# Offline Server

This is the self-contained SQLite build of The Forgotten Server. It runs
without a MySQL/MariaDB service and binds all listeners to `127.0.0.1`.

## Run

1. Run the server from `src_server/`, where `data/`, `key.pem`, `config.lua`
   and `schema_sqlite.sql` live.
2. Run:

```text
build/RelWithDebInfo/tfs --offline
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

## Legacy map / OTB compatibility

For local map and client-asset testing, offline mode enables
`allowUnsupportedMapVersions` automatically. It bypasses the OTBM item-version
guardrails and skips item entries the current `items.otb` cannot create, while
logging every skip. This is intentionally strict-by-default outside offline
mode; use `--allow-any-map` or the config key explicitly on a test server.

To load a map from a different client version, use the matching client-specific
`items.otb` as well:

```text
--items-otb=src_client/test_clients/Tibia740/items.otb
--map-file=src_client/test_clients/Tibia740/Tibia74.otbm
```

With the matching 7.4 OTB and map, the server loaded a 65,000x65,000 map with
zero skipped items. The datapack scripts and `items.xml` are still 13.10, so
this is a map/client compatibility workflow, not a full legacy datapack.

## Native legacy client tests

Do **not** mix a legacy client with the 13.10 `items.otb`. Every test uses one
matching stack:

```text
server map + server items.otb + client Tibia.dat + Tibia.spr
```

Install the local assets once:

```powershell
dev_tools\bootstrap_client_assets.ps1
```

Run a matching server profile:

```powershell
# 10.98, 8.60, 8.00, or 7.40
dev_tools\run_legacy_profile.ps1 -Version 1098
```

The runner points the server at the matching map and `items.otb` with
`--map-file` / `--items-otb`, and gives each profile its own SQLite database.
Nothing in `src_server/data` is copied, overwritten or restored. Use
`-RunSeconds 45` for an automated run, or `-ShowServer` to see the server
console instead of the hidden log file (`%TEMP%\tfs-legacy-<version>.log`).

Start the client with the same version:

```powershell
$env:OTCLIENT_ASSET_VERSION = '1098'
src_client\otclient.exe
```

In the login window use host `127.0.0.1`, port **8080** (the HTTP login port),
protocol `1310`, and enable HTTP login. Port 7171 is the status port and will
not accept a login.

The client uses the selected DAT/SPR natively; it does not apply 13.10
appearance metadata or cross-version item mappings.

Automated login (no clicking, no env vars needed):

```powershell
src_client\otclient.exe --autologin --asset-version=740
```

Options (defaults: `127.0.0.1:8080`, account `1`, password `1`, protocol `1310`,
first character):

```text
--autologin
--server=<host>
--login-port=<port>
--account=<name>
--password=<password>
--character=<name>
--asset-version=<740|800|860|1098|1310>
--smoke-file=<path>        write the login result as JSON
--exit-after-login         quit after a successful login
```

Automated client smoke test, with the matching server profile already running:

```powershell
dev_tools\client_smoke_test.ps1 -AssetVersion 1098
```

### Supported asset families

The DAT loader has no signature whitelist; it selects the layout with ranged
thresholds. `src_client/data/asset-families.json` maps all 151 client versions
the OTClient advertises to their layout family:

| Layout family | Versions | Locally tested |
| --- | --- | --- |
| 740 | 740–750 | 7.40 |
| 755 | 755–772 | – |
| 780 | 780–857 | 8.00 |
| 860 | 860–986 | 8.60 |
| 1000 | 1000–1100 | 10.98 |
| 1281 (appearances) | 1281–1525 | 13.10 (default) |

"Supported" here means the DAT layout is understood. To actually run version X,
install that exact version's `data/things/X/Tibia.dat` and `Tibia.spr` — the
pair must match, and no cross-version ID mapping is used. The client logs
`Asset version X: layout family Y` and warns with the installed packs when the
folder is missing.

Regenerate the manifest with:

```powershell
python dev_tools\generate_asset_families.py
```

Normal manual launches have no `--autologin` and never auto-login, auto-select a
character, or exit. Tested native versions: 10.98, 8.60, 8.00, 7.40.

Every ID the selected DAT cannot render is replaced with a placeholder and
logged once. Summarize a session with:

```powershell
dev_tools\legacy_coverage_report.ps1
```

It writes `legacy-coverage.json` with the missing item/creature/effect/missile
IDs, invalid item IDs, and placeholder outfits seen in `src_client\otclient.log`.

## Useful options

```text
--offline
--allow-any-map
--config=config.lua
--game-port=7172
--status-port=7171
--http-port=8080
--ready-file=runtime.json
--ready-token=<nonce>
--pid-file=server.pid
--parent-pid=<pid>
--session=<file.json>
--items-otb=<file>
--items-xml=<file>
--map-file=<file.otbm>
--spawn-file=<file>
--house-file=<file>
--database=<file>
```

The asset paths are what make a test stack possible without touching `data/`:
point the server at any `items.otb`, `items.xml` and `.otbm` and it loads them
in place. Spawn and house files are found next to the map when its header names
them; the flags are for maps whose header is silent, and they win over it.

`--ready-file` writes a status record after startup - success *and* failure -
for editor or launcher integration:

```json
{ "schema": "otlocal.ready/1", "status": "ready", "pid": 18244, "token": "4f1c9a",
  "gamePort": 7172, "statusPort": 7171, "httpPort": 8080,
  "protocol": { "min": 1310, "max": 1311, "version": "13.10" },
  "map": "E:/clients/Tibia740/Tibia74.otbm", "mapName": "Tibia74",
  "itemsOtb": { "path": "E:/clients/Tibia740/items.otb", "major": 1, "minor": 1, "build": 1 } }
```

A failed startup writes `"status": "error"` with a `"message"`, so a launcher
reports the problem instead of waiting out its timeout. Pass `--ready-token`
and check it: a record left behind by an earlier run is otherwise
indistinguishable from a live one.

`--parent-pid=<pid>` shuts the server down once that process is gone, which
keeps a crashed launcher from leaving an orphan behind.

## Launch sessions

A **session** is one JSON file describing a whole test: the client assets to
render with, and the files the server starts from. The client's session menu and
Remere's Map Editor Redux both write this format, and the server reads it
directly:

```text
build/RelWithDebInfo/tfs --offline --session=C:/sessions/tibia-740.json
```

The client can run the entire flow - mount the assets, start the server, wait
for the ready record, log in:

```text
src_client/otclient.exe --session=C:/sessions/tibia-740.json
```

Or pick assets without a session file at all:

```text
src_client/otclient.exe --client-dir=E:/clients/Tibia740 --asset-version=740
```

Schema, handshake and the editor integration: [`session/README.md`](session/README.md).

Checks:

```text
python dev_tools/validate_session.py session/examples/tibia-740.json
python dev_tools/session_smoke_test.py
```

## Building

Use the offline presets, from `src_server/`:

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

(also from `src_server/`)

The default CMake presets still build the MySQL/MariaDB backend.
