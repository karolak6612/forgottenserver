# Client Legacy Asset Plan (Native Matching Stacks)

Status: revised after user clarification  
Server target: TFS 1.7 offline, protocol **1310/1311**  
Client target: vendored OTClient at `game_client/`  
Default datapack: 13.10  
Test packs: 7.40, 8.00, 8.60, 10.98

> **No cross-version item-ID mapping.** A legacy client is never used with the
> 13.10 `items.otb`. Each test uses a matching stack:
>
> ```text
> map + items.otb + Tibia.dat + Tibia.spr  (same client version)
> ```
>
> The server still speaks the 13.10 protocol. Item IDs are whatever the
> matching `items.otb` defines; the client sends those same IDs back.

## Goal (copy-paste)

> Extend the vendored OTClient so it can speak the 13.10 protocol against the
> existing offline TFS server while rendering legacy `Tibia.dat`/`Tibia.spr`
> packs (7.40, 8.00, 8.60, 10.98). Every test uses a **matching** map,
> `items.otb`, DAT, and SPR from the same client version; the 13.10
> `items.otb` is never mixed with a legacy client. The client loads its selected
> DAT/SPR natively, keeps protocol 1310/1311, and sends the same item IDs the
> matching server OTB defines. The default stack remains the 13.10 datapack and
> map. Deliver an asset-version setting/selector, a native legacy DAT loader, a
> server profile runner that swaps the matching map/OTB, coverage/reporting for
> loaded assets, automated server/client smoke tests, and docs. Unmapped or
> invalid IDs must render a placeholder and be logged, not crash. Keep
> proprietary DAT/SPR/maps/assets out of Git; do not downgrade the server to
> 1.4.2; do not rewrite outgoing protocol IDs.

## Definition of done

1. The default 13.10 offline server still starts, seeds five characters, and
   passes the existing 11/11 tests.
2. The client can select an asset version (7.40, 8.00, 8.60, 10.98) and loads
   that version's `data/things/<version>/Tibia.dat` + `Tibia.spr` natively.
3. For each legacy version, the server profile uses the **same** version's map
   and `items.otb`; the client logs in as `1/1` and renders the map without
   protocol desync.
4. Item IDs sent by the client are the IDs from the selected OTB; no 13.10 to
   legacy ID mapping is used.
5. Invalid/unmapped IDs produce a placeholder and a bounded log, never a crash.
6. The animation fallback is natural for legacy items (currently
   `item-ticks-per-frame: 250`).
7. A profile runner can switch the server between:
   - 13.10 + `forgotten.otbm` + 13.10 `items.otb`
   - 10.98 + `1098.otbm` + 10.98 `items.otb`
   - 8.60 + `realmap.otbm` + 8.60 `items.otb`
   - 8.00 + `realera.otbm` + 8.00 `items.otb`
   - 7.40 + `Tibia74.otbm` + 7.40 `items.otb`
   and restores the 13.10 defaults afterward.
8. Automated server and client smoke tests report success/failure without
   manual clicking.
9. `README-OFFLINE.md`, `GAME_CLIENT_INVENTORY.md`, and this plan describe the
   native matching workflow.
10. Proprietary maps/DAT/SPR/OTB assets remain ignored by Git.

## Current state

- Server offline SQLite build is complete; protocol 1310/1311; 11/11 tests.
- Server compatibility switch `--allow-any-map` /
  `allowUnsupportedMapVersions` allows older maps/OTB headers and logs skips.
- 7.40 map + 7.40 OTB loaded with zero skipped items (65,000x65,000).
- 8.60 map + 8.60 OTB loaded (34,106x33,225) and the 8.60 client logged in as
  `Druid` with native DAT/SPR.
- Client asset/protocol split and native legacy DAT mode are implemented:
  - `--asset-version` CLI flag and the `asset-version` setting.
  - `GameLoadSprInsteadProtobuf` enabled for legacy assets.
  - DAT parsing uses the **asset version**, not the protocol version.
  - 13.10 modern path remains.
- Animation fallback changed from 75 ms to 250 ms per item phase.
- English is the default locale on a fresh profile.
- Cross-version mapping artifacts have been removed.

## Architecture

### Version axes

```text
protocolVersion = 1310/1311   (always the server protocol)
assetVersion    = 740 | 800 | 860 | 1098 | 1310
stackVersion    = same as assetVersion for legacy tests
```

For legacy tests:

```text
server items.otb == assetVersion
server map       == assetVersion
client DAT/SPR   == assetVersion
```

### Native legacy loader

- `modules/game_things/things.lua` loads `data/things/<assetVersion>/Tibia.dat`
  and `Tibia.spr`.
- `g_game.setAssetVersion(assetVersion)` makes `ThingType::unserialize` use the
  correct DAT attribute layout (7.4/8.0/8.6/10.98).
- `GameLoadSprInsteadProtobuf` makes the client use `g_sprites` instead of
  modern appearance sprite sheets.
- No 13.10 `appearances.dat` or mapping is loaded for legacy assets.
- Protocol 1310 packet parsing/sending is unchanged.
- Placeholder fallback:
  - invalid item IDs use a valid item from the selected DAT (first/preferred),
  - missing items are logged once per ID (bounded),
  - effects/outfits/missiles get category placeholders where possible.

### Server profiles

The server's `items.otb` and map are switched together, never independently.
The runner backs up the 13.10 OTB and restores it when finished.

## Phases

### A. Baseline and guardrails

- Confirm default 13.10 server + 11/11 tests.
- Keep this revised plan in the repo.
- Acceptance: clean default run; no mapping files in Git.

### B. Asset bootstrap

- Keep 13.10 metadata under `data/things/1310/` for the modern default.
- Install legacy DAT/SPR under `data/things/740`, `800`, `860`, `1098`.
- Add `tools/bootstrap_client_assets.ps1` / Python to copy from
  `game_client/test_clients/` and verify sizes/SHA-256.
- Acceptance: each version has `Tibia.dat` and `Tibia.spr`; assets ignored.

### C. Native client mode

- Legacy `things.lua` path loads DAT/SPR only; no appearances/mapping.
- `--asset-version` CLI flag and the `asset-version` setting.
- Default 13.10 path remains.
- Acceptance: 10.98 client loads 10.98 DAT/SPR with protocol 1310.

### D. Native profile runner

- Add `tools/run_legacy_profile.ps1`:
  - stop the running server,
  - back up `data/items/items.otb`,
  - copy the selected version's `items.otb`, map, spawn/house XML,
  - generate a temporary config with a separate SQLite DB,
  - start the server and wait for the ready file,
  - on exit restore 13.10 OTB/map/config.
- Acceptance: profiles for 740/800/860/1098 start and restore cleanly.

### E. 10.98 native test

- Server: `1098.otbm` + 10.98 OTB.
- Client: 10.98 DAT/SPR, protocol 1310.
- Acceptance: login, map render, walk, look, item use.

### F. 8.60 native test

- Server: `realmap.otbm` + 8.60 OTB.
- Client: 8.60 DAT/SPR.
- Acceptance: login, map render; document 13.10 datapack outfit/item warnings.

### G. 8.00 native test

- Server: `realera.otbm` + 8.00 OTB.
- Client: 8.00 DAT/SPR.
- Acceptance: login, map render, placeholders logged.

### H. 7.40 native test

- Server: `Tibia74.otbm` + 7.40 OTB.
- Client: 7.40 DAT/SPR.
- Acceptance: login, map render; 980 placeholder map items can be expected.

### I. Animation and rendering polish

- Keep `item-ticks-per-frame: 250` for legacy DAT fallback.
- Confirm water/torch animation speed.
- Ensure placeholder logging is bounded and visible in the log.
- Acceptance: no blazing-fast legacy water; no crash.

### J. Asset selector

- Add an in-game/login asset-version selector, or a documented settings profile
  if UI work is deferred:
  - 7.40, 8.00, 8.60, 10.98, 13.10.
- Persist per profile; default 13.10.
- Acceptance: switching packs does not require editing Lua.

### K. Automated tests

- Server contract: existing `offline_smoke_test.py`.
- Native profile test: start with a legacy OTB/map, HTTP login, assert five
  characters, map size/log, loopback.
- Client smoke: auto-login with `--user-dir`, write `otclient-smoke.json`
  (`assetVersion`, `online`, character name, position), exit code 0/1.
- Mapping tests are not part of this plan.
- Acceptance: tests pass for default and at least 10.98/8.60 profiles.

### L. Docs and final acceptance

- Update `README-OFFLINE.md` with profile commands and native rules.
- Update `GAME_CLIENT_INVENTORY.md` with asset selection, DAT/SPR paths, and
  animation settings.
- Record test matrix and known datapack mismatches.
- Acceptance: all definition-of-done items checked.

## Test matrix

| Server map | Server OTB | Client DAT/SPR | Expected |
| --- | --- | --- | --- |
| `forgotten.otbm` | 13.10 | 13.10 | default |
| `1098.otbm` | 10.98 | 10.98 | native |
| `realmap.otbm` | 8.60 | 8.60 | native |
| `realera.otbm` | 8.00 | 8.00 | native |
| `Tibia74.otbm` | 7.40 | 7.40 | native |

No cross-version rows. The 13.10 OTB is never paired with a legacy client.

## Deliverables

- Native asset-version setting/selector.
- Native legacy DAT loader (already implemented).
- `tools/run_legacy_profile.ps1`.
- `tools/bootstrap_client_assets.ps1` or Python equivalent.
- Server/client smoke tests.
- Updated docs.
- No mapping files, no mapping generator.

## Non-goals

- Using 8.6/8.0/7.4 clients with the 13.10 `items.otb`.
- Cross-version item-ID mapping.
- Downgrading the server to 1.4.2.
- Changing the server protocol away from 1310/1311.
- Rewriting outgoing protocol IDs.
- Committing proprietary maps/DAT/SPR/OTB/assets.
- A full legacy datapack for monsters/NPCs; the server datapack stays 13.10.
  Old-map tests may log 13.10-monster outfit/loot mismatches.

## Risks

| Risk | Mitigation |
| --- | --- |
| 13.10 monster/outfit IDs absent in old DAT | Placeholder outfits; document; use a matching datapack only if provided |
| Old map spawns reference 13.10 monsters | Map renders; spawn warnings are expected |
| Old OTB item IDs in server scripts/items.xml | Map/render test only; full gameplay needs a matching datapack |
| Animation fallback still too fast/slow | Tune `item-ticks-per-frame`; verify water/torch |
| Proprietary assets | Keep untracked; bootstrap from local `test_clients` |
| Asset selector UI | Settings profile first, UI after core verification |

## Commands

Default 13.10:

```powershell
build\RelWithDebInfo\tfs.exe --offline --ready-file=runtime.json --pid-file=server.pid
game_client\otclient.exe
```

Native profile:

```powershell
tools\run_legacy_profile.ps1 -Version 860
```

Client selection:

```powershell
game_client\otclient.exe --asset-version=860
```

Tests:

```powershell
ctest --test-dir build -C RelWithDebInfo --output-on-failure
python tools\offline_smoke_test.py --tfs build\RelWithDebInfo\tfs.exe --source .
```
