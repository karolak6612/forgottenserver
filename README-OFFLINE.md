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

## Legacy map / OTB compatibility

For local map and client-asset testing, offline mode enables
`allowUnsupportedMapVersions` automatically. It bypasses the OTBM item-version
guardrails and skips item entries the current `items.otb` cannot create, while
logging every skip. This is intentionally strict-by-default outside offline
mode; use `--allow-any-map` or the config key explicitly on a test server.

To load a map from a different client version, use the matching client-specific
`items.otb` as well:

```text
data/items/items.otb  <- game_client/test_clients/Tibia740/items.otb
data/world/<map>.otbm <- the matching map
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
tools\bootstrap_client_assets.ps1
```

Run a matching server profile:

```powershell
# 10.98, 8.60, 8.00, or 7.40
tools\run_legacy_profile.ps1 -Version 1098
```

The runner backs up the 13.10 `items.otb`, copies the matching map/OTB, starts
the server, and restores the 13.10 defaults when it stops. Use
`-RunSeconds 45` for an automated run, or `-ShowServer` to see the server
console instead of the hidden log file (`%TEMP%\tfs-legacy-<version>.log`).

Start the client with the same version:

```powershell
$env:OTCLIENT_ASSET_VERSION = '1098'
game_client\otclient.exe
```

In the login window use host `127.0.0.1`, port **8080** (the HTTP login port),
protocol `1310`, and enable HTTP login. Port 7171 is the status port and will
not accept a login.

The client uses the selected DAT/SPR natively; it does not apply 13.10
appearance metadata or cross-version item mappings.

Automated login (no clicking, no env vars needed):

```powershell
game_client\otclient.exe --autologin --asset-version=740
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
tools\client_smoke_test.ps1 -AssetVersion 1098
```

### Supported asset families

The DAT loader has no signature whitelist; it selects the layout with ranged
thresholds. `game_client/data/asset-families.json` maps all 151 client versions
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
python tools\generate_asset_families.py
```

Normal manual launches have no `--autologin` and never auto-login, auto-select a
character, or exit. Tested native versions: 10.98, 8.60, 8.00, 7.40.

Every ID the selected DAT cannot render is replaced with a placeholder and
logged once. Summarize a session with:

```powershell
tools\legacy_coverage_report.ps1
```

It writes `legacy-coverage.json` with the missing item/creature/effect/missile
IDs, invalid item IDs, and placeholder outfits seen in `game_client\otclient.log`.

## Useful options

```text
--offline
--allow-any-map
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
