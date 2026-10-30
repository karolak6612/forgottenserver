# Client Legacy Asset Compatibility Plan

Status: proposed  
Owner: client/server integration  
Server target: TFS 1.7 offline, protocol **1310/1311**  
Client target: OTClient `1fcea26f23ef1d1857103ef446c0190955523ca8`  
First map: `data/world/forgotten.otbm`  
Asset packs: 7.40, 8.00, 8.60, 10.98

## Goal (copy-paste)

> Extend the vendored OTClient so it can connect to the existing offline TFS
> 13.10 server (protocol 1310/1311) while rendering any legacy
> `Tibia.dat`/`Tibia.spr` asset pack: 7.40, 8.00, 8.60, and 10.98. The client
> must keep 13.10 IDs for all outgoing actions, load 13.10
> `appearances`/`staticdata` metadata for names and flags, and use a
> per-asset mapping table (13.10 client ID -> legacy sprite ID) to render
> legacy sprites. The first rendering target is the current `forgotten.otbm`
> map; then each legacy map with its matching `items.otb`/assets. Unmapped
> items must render a placeholder and be logged/reported, not crash. Deliver an
> asset-version setting/selector, 13.10 metadata bootstrap, a mapping generator
> for all four asset versions, a hybrid ThingType loader, coverage reports,
> automated server/client smoke tests, and docs. Keep proprietary
> DAT/SPR/maps/assets out of Git; do not downgrade the server to 1.4.2; do not
> rewrite outgoing protocol IDs; keep the 13.10 datapack as the default.

## Definition of done

1. The client logs in as account `1/1` against `build/RelWithDebInfo/tfs.exe`
   using 13.10 protocol and each legacy asset pack.
2. The client can enter `forgotten.otbm` with 10.98 assets and render the map,
   creatures, and items without crashes.
3. 8.60, 8.00, and 7.40 asset packs also load and render; missing sprites are
   deterministic placeholders and are reported by ID.
4. The mapping generator produces `data/mappings/<assetVersion>.json` for all
   four versions, with manual overrides where name matching is ambiguous.
5. A coverage report shows mapped/unmapped/placeholder counts for every map and
   asset combination.
6. 13.10 client IDs are still sent for use/move/attack/look; the server accepts
   the actions.
7. The offline server tests remain 11/11, the client build passes, and the new
   mapping/smoke tests pass.
8. The client runs with the asset downloader disabled and with networking
   restricted to loopback.
9. `README-OFFLINE.md`, `GAME_CLIENT_INVENTORY.md`, and this plan are updated;
   all proprietary assets remain ignored by Git.

## Current state (baseline)

- Server offline SQLite build works; HTTP login `1/1` returns five characters.
- Server protocol is 1310/1311; map `forgotten.otbm` is 2048x2048 and uses
  2,382 unique item IDs, maximum 8,796.
- Client is vendored and builds `game_client/otclient.exe`.
- `game_client/test_clients/` contains 7.40/8.00/8.60/10.98 DAT/SPR, `items.otb`,
  and maps. It is ignored by Git.
- Server compatibility switch `--allow-any-map` /
  `allowUnsupportedMapVersions` lets old OTBM maps and old `items.otb` files
  load. A 7.4 map + 7.4 OTB loaded with zero skipped items.
- 13.10 metadata is available in the `dudantas/tibia-client` tag
  `13.10.12892` (`appearances`, `staticdata`, `catalog-content.json`).

## Architecture

### Version axes

```text
protocolVersion = 1310/1311   (server login and game protocol)
assetVersion    = 740 | 800 | 860 | 1098  (Tibia.dat / Tibia.spr)
metadataVersion = 1310        (appearances / staticdata)
```

Do not use the asset version as the protocol version. Login always negotiates
13.10/13.11.

### Hybrid ThingType

For each category (item, creature, effect, missile), build a `ThingType` keyed by
the **13.10 client ID**:

- Metadata (name, description, flags, market, stackability, containers) comes
  from the 13.10 `appearances.dat`/`staticdata.dat`.
- Sprite layout (`m_sprites`, size, layers, pattern X/Y/Z, animation phases)
  comes from the mapped legacy `ThingType` loaded from `Tibia.dat`/`Tibia.spr`.
- If no legacy thing type exists, use a placeholder and log the 13.10 ID.

This keeps all outgoing packet IDs at 13.10 while changing only the sprite
source.

### Mapping table

`data/mappings/<assetVersion>.json`:

```json
{
  "assetVersion": 1098,
  "protocolVersion": 1310,
  "items": { "<1310 client id>": "<legacy client id>" },
  "outfits": { "<1310 outfit id>": "<legacy outfit id>" },
  "effects": { "<1310 effect id>": "<legacy effect id>" },
  "missiles": { "<1310 missile id>": "<legacy missile id>" }
}
```

Rules:

1. Match items by name first (13.10 name -> legacy name).
2. Use identity IDs where the legacy DAT has the same ID and the type matches.
3. Apply manual overrides from `data/mappings/overrides/<version>.json`.
4. Fall back to a placeholder for every remaining ID.
5. Never send a legacy ID to the server.

### Mapping sources

- 13.10: `data/items/items.xml`, `data/items/items.otb`,
  `data/things/1310/appearances.dat`.
- 10.98: TFS 1.4.2 `data/items/items.xml` + `test_clients/Tibia1098/items.otb`.
- 8.60: 8.6 datapack `items.xml` + `test_clients/Tibia860/items.otb`.
- 8.00: 8.0 datapack `items.xml` + `test_clients/Tibia800/items.otb`.
- 7.40: TibiaCore 7.4 source/datapack + `test_clients/Tibia740/items.otb`.

If a legacy `items.xml` is unavailable, extract names from the closest
datapack and mark the gaps in the overrides file.

## Phases A-Z

### A. Baseline and guardrails

- Commit this plan.
- Record the server/client build commands and baseline test results.
- Add a `tools/client_asset_report.py` skeleton and the mapping JSON schema.
- Acceptance: plan committed; server 11/11; client build still passes.

### B. Asset bootstrap

- Fetch only 13.10 metadata (`appearances.dat`, `staticdata.dat`,
  `catalog-content.json`) from tag `13.10.12892`; do not fetch the 13.10 sprite
  sheets.
- Install metadata under `game_client/data/things/1310/`.
- Copy legacy DAT/SPR into `game_client/data/things/740/`, `800/`, `860/`,
  `1098/`.
- Add `tools/verify_client_assets.py` with SHA-256 verification.
- Acceptance: metadata and all four DAT/SPR sets are present and verified;
  files remain ignored by Git.

### C. Protocol/asset split

- Add an `assetVersion` setting to the client (Lua setting plus `g_game`
  accessor).
- Change `modules/game_things/things.lua` to load sprites from
  `data/things/<assetVersion>/` and metadata from `data/things/1310/`.
- Enable `GameLoadSprInsteadProtobuf` whenever `assetVersion < 1281`.
- Add a local server entry for `127.0.0.1:8080`, protocol `1310`,
  `httpLogin=true`.
- Acceptance: the client loads 10.98 DAT/SPR while logging in as 1310.

### D. Hybrid ThingType loader

- Refactor `ThingTypeManager::loadDat` to load into a standalone legacy table.
- Parse 13.10 `appearances.dat`/`staticdata.dat` for metadata.
- Build hybrid thing types keyed by 13.10 client ID; copy sprite fields from the
  mapped legacy type.
- Add placeholder handling and one-time-per-ID logging.
- Acceptance: current map + 10.98 assets renders; no crash on unknown IDs.

### E. Item mapping generator

- Implement `tools/generate_client_mappings.py`.
- Parse 13.10 and legacy `items.xml`/`items.otb`; match by name and ID.
- Emit `data/mappings/<version>.json` and override templates.
- Implement `tools/client_asset_report.py` to report coverage for a map.
- Acceptance: current map reaches 100% mapped for 10.98; coverage reports exist
  for 8.6/8.0/7.4.

### F. Current-map vertical slice

- Start the offline server with the normal 13.10 `items.otb` and
  `forgotten.otbm`.
- Log in with 10.98 assets; verify character list, map render, walking, looking,
  inventory, item use, and logout/relogin.
- Capture `otclient.log` and server log; add screenshots to the test notes.
- Acceptance: no missing mapped IDs; actions reach the server with 13.10 IDs.

### G. All asset versions on the current map

- Repeat the vertical slice with 8.60, 8.00, and 7.40 assets.
- Expect placeholders for 7.4/8.0 items that do not exist in those DATs.
- Tune the mapping/overrides and record expected gaps.
- Acceptance: all four authenticate and render; placeholder counts are reported.

### H. Legacy maps with matching OTB/assets

- Use the server compatibility switch and matching `items.otb`:
  - 10.98 `1098.otbm` + 10.98 OTB/assets.
  - 8.60 `realmap.otbm` + 8.60 OTB/assets.
  - 8.00 `realera.otbm` + 8.00 OTB/assets.
  - 7.40 `Tibia74.otbm` + 7.40 OTB/assets.
- Keep the 13.10 `items.otb` as the default; treat the OTB switch as a test
  profile.
- Acceptance: each map loads with its matching OTB; expected spawn/NPC
  warnings are documented.

### I. Creatures, outfits, effects, missiles

- Build ID mapping tables for the remaining categories.
- Use identity mapping where the legacy DAT has the ID; otherwise fall back to
  a configured default outfit/effect/missile.
- Verify monsters, player outfits, combat effects, and distance missiles.
- Acceptance: no crashes; fallback counters reported.

### J. Client UX and configuration

- Add an asset-pack selector to the login/options UI (or a documented settings
  profile for the first iteration).
- Persist the selection per profile; default to 13.10.
- Show missing-asset/placeholder information in the client log, not a modal
  spam.
- Acceptance: switching asset packs does not require editing files.

### K. Automated tests

- Server contract test: start offline server, HTTP login, five characters,
  loopback-only listeners, restart persistence.
- Mapping test: generated JSON has no duplicate/ambiguous entries; coverage
  thresholds for the current map.
- Client smoke test: `--user-dir` profile, auto-login, `g_game.isOnline()`,
  player position/tile check, JSON result, clean exit.
- Add commands to `README-OFFLINE.md` and CI where practical.
- Acceptance: all new tests pass; existing 11/11 still pass.

### L. Offline isolation and packaging

- Disable network access or block outbound traffic; run server + client.
- Confirm the client asset downloader is disabled and no external requests are
  made.
- Confirm listeners are loopback-only.
- Produce a local test bundle with server, client, metadata, and chosen legacy
  assets (not committed).
- Acceptance: clean machine/offline run works.

### M. Documentation and final acceptance

- Update `GAME_CLIENT_INVENTORY.md` with the asset-version matrix and mapping
  workflow.
- Update `README-OFFLINE.md` with server OTB switch and client asset commands.
- Record the final test matrix, placeholder counts, and known limitations.
- Acceptance: all items in "Definition of done" are checked.

## Test matrix

| Map | Server OTB | Client assets | Expected |
| --- | --- | --- | --- |
| `forgotten.otbm` | 13.10 | 10.98 | full render, zero missing mapped |
| `forgotten.otbm` | 13.10 | 8.60 | full/expected gaps |
| `forgotten.otbm` | 13.10 | 8.00 | placeholders for missing items |
| `forgotten.otbm` | 13.10 | 7.40 | placeholders for missing items |
| `1098.otbm` | 10.98 | 10.98 | full render |
| `realmap.otbm` | 8.60 | 8.60 | full render |
| `realera.otbm` | 8.00 | 8.00 | full render |
| `Tibia74.otbm` | 7.40 | 7.40 | full render, zero skipped items |

Cross-combinations are optional after the diagonal matrix passes.

## Deliverables

- `CLIENT_LEGACY_ASSET_PLAN.md` (this file).
- `tools/generate_client_mappings.py`
- `tools/client_asset_report.py`
- `tools/verify_client_assets.py`
- `data/mappings/<version>.json` and overrides.
- Client changes for asset version, hybrid ThingType, placeholder handling.
- Client asset-pack selector/settings profile.
- Server/client smoke test scripts.
- Updated `GAME_CLIENT_INVENTORY.md` and `README-OFFLINE.md`.

## Non-goals

- Downgrading the server to TFS 1.4.2.
- Changing the server protocol away from 1310/1311.
- Rewriting outgoing protocol IDs to legacy IDs.
- Committing proprietary DAT/SPR/maps/assets.
- Converting 7.4/8.0 maps with RME as part of the first delivery.
- Achieving 1:1 visual fidelity for items that never existed in 7.4/8.0.
- Replacing the server's 13.10 `items.otb`/datapack as the default.

## Risks and mitigations

| Risk | Mitigation |
| --- | --- |
| Legacy `items.xml` names missing | Source old datapacks; manual overrides; ID fallback |
| Name collisions | Match name + type/flags; review overrides |
| Hybrid loader complexity | Vertical slice; unit tests; coverage logs |
| 7.4/8.0 missing sprites | Placeholder + report; document expected gaps |
| Outfits/effects have no names | ID tables and known defaults |
| Client UI expects modern sprites | Keep 13.10 UI images; only world sprites change |
| Performance with 172 MB SPR | Atlas/batching checks; measure FPS and memory |
| Asset licensing | Keep assets untracked; document local bootstrap |
| Regression in 13.10 path | Default assetVersion 1310; keep existing tests green |

## Commands

Server:

```powershell
cmd.exe /c 'call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul && cmake --build --preset offline --config RelWithDebInfo'
build\RelWithDebInfo\tfs.exe --offline --ready-file=runtime.json --pid-file=server.pid
```

Client:

```powershell
$env:VCPKG_ROOT = 'C:\vcpkg'
cmake --preset windows-debug
cmake --build --preset windows-debug
game_client\otclient.exe
```

Tests:

```powershell
ctest --test-dir build -C RelWithDebInfo --output-on-failure
python tools\offline_smoke_test.py --tfs build\RelWithDebInfo\tfs.exe --source .
```

## Commit policy

Commit locally after each phase. Never push. Keep assets/maps/build outputs out
of Git. Record the exact asset version, map, OTB, and client commit in each test
note.
