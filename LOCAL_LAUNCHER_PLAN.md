# Local Launcher Plan (Client-Driven Offline Sessions)

Status: implemented and verified end to end (Phases 0-6)  
Scope: repository reorganisation + client/server launch contract  
Server target: TFS offline SQLite build, protocol **1310/1311**  
Client target: vendored OTClient at `game_client/`  
Downstream consumer: Remere's Map Editor Redux ("Test in server")  
Related: [`OFFLINE_SERVER_PLAN.md`](OFFLINE_SERVER_PLAN.md),
[`CLIENT_LEGACY_ASSET_PLAN.md`](CLIENT_LEGACY_ASSET_PLAN.md),
[`GAME_CLIENT_INVENTORY.md`](GAME_CLIENT_INVENTORY.md)

## Goal

> Reorganise the repository into `game_server/` and `game_client/`, and turn the
> vendored OTClient into the launcher for local offline testing. The client's
> main menu stores named **sessions**. A session always carries a client
> `Tibia.dat`/`Tibia.spr` (or the folder holding them) and the path to the
> server executable; it optionally carries `items.otb`, `items.xml` and an
> `.otbm` map, which are handed to the server at launch. Pressing Login starts
> the server with those files, waits for a ready signal, then logs in. The same
> session format is written by Remere's Map Editor Redux so its "Test in server"
> button spins up server and client with the mapper's own files.

The client always speaks protocol **1310**; only the DAT/SPR layout varies
(7.40 through 13.10). This is the already-implemented design — the protocol axis
and the asset axis are separate.

## Verification

What was checked, and how.

| Item | Result |
| --- | --- |
| Server runs from `game_server/` after the move | 7.40 stack loaded, HTTP login returned 5 characters, loopback-only listeners |
| `cmake --preset offline` / `offline-tests` from `game_server/` | configure + build clean |
| `ctest --test-dir build -C Debug` | 11/11 pass, including two new ready-record cases |
| `clang-format -n --Werror game_server/src/*.{cpp,h}` | clean (19.1.7, the version CI pins) |
| `python tools/check_schema_parity.py` | schemas match, 32 tables |
| Session launch, server side | `tools/session_smoke_test.py` passes: ready token, the session's own `items.otb`/`.otbm`, 5 characters, loopback-only, watchdog self-exit |
| Startup failure reporting | a bad `--map-file` writes `"status":"error"` with the message in under a second, instead of aborting the process |
| `--parent-pid` watchdog | server shut down gracefully ~6 s after its launcher was killed |
| Windows job object | hard-killing the client took its server down with it |
| Nothing copied into the datapack | `git status -- game_server/data` shows only the moves plus the user's own pre-existing edits |
| Client Lua | every changed file syntax-checked with LuaJIT; module loads with no errors |
| Client C++ | `cmake --build --preset windows-debug` clean |

| Full flow, client included | `tools/session_smoke_test.py --with-client` passes: external 7.40 assets mounted, server started, ready token matched, logged in, `online as Druid (assets 740)` |

### The client would not show its window

Early runs stalled right after `Startup done :]` with no GUI, which first looked
like a dead event loop. A non-invasive `cdb` stack of the spinning thread showed
what it actually was:

```text
EventDispatcher::executeDeferEvents -> Event::execute
  -> UIVerticalLayout::internalUpdate -> UIWidget::setRect
  -> UIWidget::updateLayout -> UIWidget::resize -> (Lua getRect) ...
```

An endless relayout, inside `GraphicalApplication::run()`'s first `poll()` -
which runs *before* `g_window.show()`, so no window ever appeared and no further
events or timers ran. The cause was `MiniWindowContents` declared with
`fit-children: true` in `game_gmcommands/gmcommands.otui`: the MiniWindow sizes
its contents panel, so a panel that also resizes itself to its children fights
that forever. Every other module uses a plain `layout: verticalBox` there.
Dropping `fit-children` from that one panel fixed it, and the whole session flow
then worked on the first try.

It was unrelated to this plan (it reproduced with the session module disabled and
with an unmodified client binary) and unrelated to the Debug build.

Three further bugs found and fixed while getting that leg working: the progress
box has no `setMessage` (its text lives in a `content` label); the enter-game
form's account/password setters decrypt what they are given, so plain
credentials arrived empty; and `onGameStart` fires before the first position
packet, so the result record is now written a moment later.

## Definition of done

1. `game_server/` and `game_client/` are the only two source trees; CI, scripts
   and docs build and run from the new layout.
2. The server accepts `items.otb`, `items.xml`, map, spawn, house and database
   paths as arguments or via a session file, with no file copying into `data/`.
3. The server reports readiness (and startup **failure**) through a tokenised
   ready file, so a launcher never waits on a dead process.
4. The client loads DAT/SPR either from the existing
   `data/things/<assetVersion>/` convention (unchanged default) **or** from an
   arbitrary folder/file path given by a session.
5. The client's main menu lists, edits and launches sessions, with per-path
   validation before anything is started.
6. The client starts the server as a managed child that cannot outlive it, and
   logs in automatically once the server is ready.
7. `otclient.exe --session=<file>` performs the whole flow headlessly.
8. A session written by an external tool (RME) drives the same flow with no
   client-side configuration.
9. `tools/run_legacy_profile.ps1` no longer backs up or overwrites anything in
   `data/`.
10. Automated smoke test covers: session launch, ready handshake, HTTP login,
    character list, and server teardown when the parent dies.

## Current state

Verified in this checkout. These exist and must not be rebuilt:

| Capability | Where |
| --- | --- |
| Ready file + `TFS_READY` stdout line | `src/offline.cpp:153` |
| `--ready-file` `--pid-file` `--config` `--ip` `--game-port` `--status-port` `--http-port` | `src/main.cpp:30` |
| Offline SQLite bootstrap, demo account `1/1`, five characters | `src/offline.cpp:68` |
| Protocol/asset split, `g_game.setAssetVersion` | `game_client/modules/game_things/things.lua:44` |
| Native legacy DAT/SPR loading, feature gating by asset version | `game_client/modules/game_things/things.lua:57` |
| Client CLI `--autologin --server --login-port --account --password --character --asset-version --exit-after-login` | `game_client/otclient_autologin.lua` |
| `g_platform.spawnProcess` bound to Lua | `game_client/src/framework/luafunctions.cpp:117` |
| PhysFS unmount already wrapped | `game_client/src/framework/core/resourcemanager.cpp:449` |
| Legacy profile runner (copy/restore based) | `tools/run_legacy_profile.ps1` |
| Asset layout families for all 151 advertised versions | `game_client/data/asset-families.json` |

The `game_client/test_clients/<Version>/` folders are already shaped like the
bundle a map editor would hand over:

```text
Tibia740/  Tibia.dat  Tibia.spr  items.otb  Tibia74.otbm  Tibia74-spawns.xml  Tibia74-houses.xml
```

## Constraints discovered

Three findings shape the design. They are the reason this plan looks the way it
does.

### 1. The server hardcodes every asset path

```text
src/otserv.cpp:157     Item::items.loadFromOtb("data/items/items.otb")
src/items.cpp:320      loadFromOtb("data/items/items.otb")      <- reload path, easy to miss
src/items.cpp:615      data/items/items.xml
src/game.cpp:175       map.loadMap("data/world/" + filename + ".otbm")
```

There is no override, which is why `tools/run_legacy_profile.ps1` copies files
over `data/` and restores them afterwards. Real path overrides remove that
whole mechanism.

Spawn and house files need no new plumbing: when the OTBM header names them they
are resolved next to the map file (`src/iomap.cpp:196`, `:207`). Only the
*fallback* is wrong for external maps — it derives the name from
`ConfigManager::MAP_NAME` with no directory (`src/iomap.h:105`, `:122`).

### 2. The client cannot open an arbitrary filesystem path

`g_things.loadDat` and `g_sprites.loadSpr` go through PhysFS
(`thingtypemanager.cpp:98`, `spritemanager.cpp:71`). The work-dir helpers that
do use `std::ifstream` deliberately reject absolute paths and escapes
(`resourcemanager.cpp:550`).

Two routes were rejected:

- **In-memory stream.** `FileStream(name, string_view)` exists
  (`filestream.h:36`), but `SpriteManager::load()` opens **one handle per
  async-dispatcher thread** and re-opens them on reload
  (`spritemanager.cpp:56`). The read cursor lives in the stream, so each thread
  needs its own copy of a ~100 MB SPR.
- **OS-file-backed stream.** Requires a new `FileStream` variant plus loosening
  `openFile`/`fileExists`/`guessFilePath` to accept absolute paths — a hole in
  the sandbox, and a vendored-client divergence that will not rebase cleanly.

The accepted route is to stop discarding PhysFS's mountpoint argument.
`ResourceManager::addSearchPath` calls `PHYSFS_mount(path, nullptr, …)`
(`resourcemanager.cpp:420`); exposing that third argument lets any folder be
mounted **at** a chosen virtual path. `guessFilePath` already accepts a full
filename with extension (`resourcemanager.cpp:760`), so arbitrary basenames work
and `dat`/`spr` may live in different folders — PhysFS stacks mounts at one
point.

This is invisible to the session format: paths in the JSON are ordinary
absolute paths.

### 3. `spawnProcess` cannot manage a child

`Platform::spawnProcess` is `ShellExecuteW` on Windows
(`win32platform.cpp:69`) — fire and forget, no PID, no handle, no kill. Fine for
launching, useless for lifecycle.

## Architecture

### Version axes

```text
protocolVersion = 1310/1311     always; the server speaks only this
assetVersion    = 740 | 755 | 780 | 860 | 1000 | 1281 family  (DAT layout)
server stack    = items.otb + items.xml + map, matching the asset version
```

A legacy session is `map + items.otb + dat + spr` from one client version, with
1310 on the wire. No cross-version item-ID mapping, as before.

### Launch handshake

```text
   client menu / RME                     server (tfs.exe)
          |                                     |
  write session.json                            |
          |                                     |
  mount client assets                           |
  (PhysFS, /session/things)                     |
          |                                     |
  startProcess(tfs.exe,                         |
    --offline --session=<f>      ----------->   parse session
    --ready-file=<f>                            apply path overrides
    --ready-token=<nonce>                       load otb / xml / map
    --parent-pid=<pid>)                         |
          |                                     |
  poll ready file (io.open)        <-----------  write {status:"ready", token, httpPort}
  verify token matches nonce                    or {status:"error", message}
          |                                     |
  HTTP login on httpPort           ----------->  http/login.cpp
  select character                              |
          |                                     |
  on exit: terminateProcess        ----------->  (also self-exits if parent dies)
```

Why each piece:

- **Token.** A stale ready file from a previous run would otherwise be read as a
  live one. The launcher generates a nonce; only a matching token counts.
- **`status:"error"`.** `startupErrorMessage` (`src/otserv.cpp:45`) currently
  only prints. Writing a failure record turns every bad path into an immediate
  message box instead of a three-minute timeout.
- **`--parent-pid`.** Covers crashes and non-Windows, where there is no job
  object. The server exits when its launcher is gone.

### Asset resolution chain (client)

First hit wins:

1. `--client-dir=` / `--dat=` / `--spr=` on the command line
2. session `client.dir`, or explicit `client.dat` / `client.spr`
3. `g_settings` key `asset-dir` (persisted by the menu)
4. `OTCLIENT_ASSET_DIR` env (symmetry with the existing `OTCLIENT_ASSET_VERSION`)
5. **nothing** → the current `/data/things/<assetVersion>/Tibia` path

Step 5 is the existing code path, unchanged. When no external path is supplied
nothing is mounted and no line behaves differently, so plain `otclient.exe`,
`--asset-version=740` and `run_legacy_profile.ps1` carry zero regression risk.
The external branch is purely additive.

**Directory discovery.** Prefer `Tibia.dat`/`Tibia.spr`; else accept exactly one
`.dat` and one `.spr` (or `.cwm`, which `loadSpr` checks first,
`spritemanager.cpp:71`); if ambiguous, fail listing the candidates rather than
guessing. Mounted dirs are tracked and `removeSearchPath`'d before the next
mount, so switching sessions mid-run cannot leave a stale mount shadowing the
new one.

**Asset version cannot be inferred.** The loader reads `m_datSignature` but
validates nothing (`thingtypemanager.cpp:103`), `asset-families.json` maps
versions to layouts rather than signatures to versions, and
`tryLoadDatWithFallbacks` only toggles three feature flags — it cannot recover
from the wrong layout family. A 7.4 DAT read as 1310 is garbage, not an error.
So: explicit `client.assetVersion` wins; else digits in the folder name
(`Tibia740` → 740, `Tibia1098` → 1098); else hard error naming how to set it.
Never fall back to the protocol version, which is what happens today
(`things.lua:53`).

## Session contract

One file, written by the client menu or by RME. Lives at
`launch/session.schema.json` with a human-readable companion
`launch/README.md`.

```json
{
  "schema": "otlocal.session/1",
  "id": "tibia-740",
  "name": "Tibia 7.40 test",
  "protocol": 1310,

  "client": {
    "dir": "E:/clients/Tibia740",
    "dat": null,
    "spr": null,
    "assetVersion": 740,
    "sounds": null
  },

  "server": {
    "executable": "E:/Github/forgottenserver/game_server/build/RelWithDebInfo/tfs.exe",
    "workDir": "E:/Github/forgottenserver/game_server",
    "itemsOtb": "E:/clients/Tibia740/items.otb",
    "itemsXml": null,
    "map": "E:/clients/Tibia740/Tibia74.otbm",
    "spawns": null,
    "houses": null,
    "database": null,
    "config": null,
    "ports": { "game": 7172, "status": 7171, "http": 8080 },
    "extraArgs": []
  },

  "account": { "name": "1", "password": "1", "character": "Druid" },

  "launch": {
    "manageServer": true,
    "autoLogin": true,
    "readyTimeoutMs": 180000
  }
}
```

Rules:

- Required: `client.dir` **or** both `client.dat` and `client.spr`;
  `server.executable`.
- Optional: `itemsOtb`, `itemsXml`, `map`, `spawns`, `houses`. Omitted means the
  server uses its own `data/` defaults, i.e. the stock 13.10 stack.
- `spawns`/`houses` are only needed when the OTBM header does not name them.
- `database` defaults to a per-session SQLite file (`<id>.sqlite`), so switching
  maps never resurrects a character at a position that no longer exists.
- `manageServer: false` means something else already started the server; the
  client only waits for the ready file and logs in.

**Directory prefill.** Given `client.dir`, the menu and RME prefill
`server.itemsOtb`, `server.map`, `spawns` and `houses` from the same folder when
present — prefill only. The server always receives explicit resolved paths, so
no discovery logic hides inside the server process.

**RME integration.** Two supported shapes:

- *Client owns the server* — RME writes a session with `manageServer: true` and
  runs `otclient.exe --session=<file>`. This is the "Test in server" button.
- *Editor owns the server* — RME starts `tfs.exe` itself and writes a session
  with `manageServer: false` plus the ready-file path, so the map can stay
  loaded across client restarts.

## Client UI

### Entry point

The Enter Game window gains a button beside the existing server-list button
(`entergame.lua:929`):

```text
 ┌─ Enter Game ───────────────────────────────┐
 │  Acc Name:  [ 1                        ]   │
 │  Password:  [ ••••                     ]   │
 │  [x] Remember password                     │
 │  [ ] Auto login                            │
 │                                            │
 │  Server:    [ 127.0.0.1               ]    │
 │  Port:      [ 8080                    ]    │
 │  Client:    [ 1310            v ]          │
 │  [x] HTTP login                            │
 │                                            │
 │  [🖧]  [🖥 Local Server]      [Ok] [Cancel] │
 │   ^          ^                             │
 │   server     new: session launcher         │
 │   list                                     │
 └────────────────────────────────────────────┘
```

### Session list

```text
 ┌─ Local Test Sessions ─────────────────────────────────────────────┐
 │                                                                   │
 │  ┌─────────────────────────────┐  Tibia 7.40 test                 │
 │  │ ● Tibia 7.40 test      740 │  ───────────────────────────────  │
 │  │   Tibia 8.60 realmap   860 │  Assets   Tibia740/  (740)    ✔   │
 │  │   10.98 night          1098│  Server   tfs.exe             ✔   │
 │  │   13.10 default       1310 │  items    Tibia740/items.otb  ✔   │
 │  │   RME: dungeon_v3      860 │  map      Tibia74.otbm        ✔   │
 │  │                            │  ports    7172 / 7171 / 8080  ✔   │
 │  │                            │  login    1  ›  Druid             │
 │  │                            │                                   │
 │  └─────────────────────────────┘  Protocol 1310 · own database     │
 │                                                                   │
 │  [New] [Edit] [Duplicate] [Delete]        [Launch & Login] [Close]│
 └───────────────────────────────────────────────────────────────────┘
```

The right pane is a live validation summary: ✔ resolved, ✖ missing, ⚠ port busy.
`Launch & Login` is disabled while any ✖ remains, so a broken session fails in
the dialog rather than three minutes into a timeout.

### Session editor

This is the window the request is really about — every path in one place:

```text
 ┌─ Session: Tibia 7.40 test ──────────────────────────────────────────────┐
 │                                                                         │
 │  Name        [ Tibia 7.40 test                                    ]     │
 │                                                                         │
 │ ── Client ─────────────────────────────────────────────────────────────  │
 │  Client folder                                                          │
 │              [ E:/clients/Tibia740                        ] [Browse…]   │
 │              ✔ Tibia.dat   ✔ Tibia.spr                                  │
 │  Asset ver.  [ 740  v ]   from folder name · DAT layout family 740      │
 │  Protocol    [ 1310 v ]   server speaks 1310 for every asset version    │
 │                                                                         │
 │  ▾ Override individual files                                            │
 │     .dat     [ (from folder)                              ] [Browse…]   │
 │     .spr     [ (from folder)                              ] [Browse…]   │
 │     sounds   [ (none)                                     ] [Browse…]   │
 │                                                                         │
 │ ── Server ─────────────────────────────────────────────────────────────  │
 │  Executable  [ …/game_server/build/RelWithDebInfo/tfs.exe ] [Browse…] ✔ │
 │  Work dir    [ …/game_server                              ] [Browse…] ✔ │
 │                                                                         │
 │  items.otb   [ E:/clients/Tibia740/items.otb              ] [Browse…] ✔ │
 │  items.xml   [ (server default — 13.10)                   ] [Browse…]   │
 │  Map .otbm   [ E:/clients/Tibia740/Tibia74.otbm           ] [Browse…] ✔ │
 │              ↳ spawns/houses taken from the map header    ✔             │
 │  Database    [ (per-session: tibia-740.sqlite)            ] [Browse…]   │
 │                                                                         │
 │  Ports    game [ 7172 ]   status [ 7171 ]   http [ 8080 ]            ✔  │
 │                                                                         │
 │ ── Login ──────────────────────────────────────────────────────────────  │
 │  Account     [ 1          ]   Password [ •    ]                         │
 │  Character   [ Druid      v ]  (blank = first in list)                  │
 │                                                                         │
 │  [x] Start and stop the server with the client                          │
 │  [x] Log in automatically once the server is ready                      │
 │                                                                         │
 │                      [Save]  [Save & Launch]  [Cancel]                  │
 └─────────────────────────────────────────────────────────────────────────┘
```

Behaviour notes:

- Picking **Client folder** prefills `items.otb`, `Map .otbm`, and the asset
  version from the folder name, each still editable. One browse fills a profile.
- Empty optional fields render their effective default in grey — the user can
  always see that items.xml means "server's own 13.10 file".
- Three fields are advanced and collapsed by default: the individual file
  overrides, `Work dir`, and ports.
- OTClient has no file dialog anywhere in the tree, so `[Browse…]` needs a
  `g_platform.pickFile(title, filter)` binding (Phase 4). Without it this window
  is text-entry only, which is usable but poor.

### Launch progress

```text
 ┌─ Starting local server ─────────────────────┐
 │                                             │
 │  ✔ Client assets mounted      (740)         │
 │  ✔ Server started             pid 18244     │
 │  ⟳ Loading map… Tibia74.otbm                │
 │    Waiting for login…                       │
 │                                             │
 │  [███████████░░░░░░░░░░░]  12s              │
 │                                             │
 │                      [Show log]  [Cancel]   │
 └─────────────────────────────────────────────┘
```

Phase text comes from the server's stdout (`>> Loading map`, `>> Loading
items…`) when it is captured, otherwise from the ready-file state alone.
`Cancel` terminates the child. On `status:"error"` the box turns into the error
with the server's message and a `Show log` button.

## Phases

### Phase 0 — repository reorganisation

```text
game_server/   src/ data/ cmake/ CMakeLists.txt CMakePresets.json vcpkg.json
               schema.sql schema_sqlite.sql config.lua.dist key.pem vc17/ Dockerfile
game_client/   (unchanged)
launch/        session.schema.json  README.md
tools/         stays at root (cross-cutting scripts)
```

Two commits: `git mv` only, then path fixes — a move commit with no content
edits keeps `git log --follow` useful.

Fallout to fix: all nine `.github/workflows/*` (path filters, plus
`cmake --preset … -S game_server` or a `working-directory`), `start-*.bat`,
`tools/*.ps1`, `.gitignore`, the `clang-format.yml` globs, and the build
directories (`build/`, `build-mysql/`, `vcpkg_installed/`).

The server resolves `data/`, `config.lua` and `key.pem` from the working
directory, so it must now be run from `game_server/`. Side benefit: `data/`
versus `game_client/data/` stops being ambiguous in every doc and script.

*Acceptance:* `offline.yml` and `build-vcpkg.yml` green; `tfs --offline` starts
from `game_server/`; client builds unchanged.

### Phase 1 — server accepts external assets

New `ConfigManager` string keys plus CLI flags, registered in
`src/main.cpp`, `src/configmanager.{h,cpp}`, and `configKeys` in
`src/luascript.cpp` where scripts should see them:

```text
--items-otb=<file>      --items-xml=<file>    --map-file=<file.otbm>
--spawn-file=<file>     --house-file=<file>   --database=<file>
--session=<file.json>   --ready-token=<nonce> --parent-pid=<pid>
```

- `Items::loadFromOtb` / `loadFromXml` take the override. **Both** call sites:
  `src/otserv.cpp:157` and the reload path at `src/items.cpp:320`.
- `Game::loadMainMap` uses `--map-file` verbatim when set, bypassing
  `"data/world/" + name + ".otbm"`.
- Spawn/house fallback in `src/iomap.h:105`/`:122` becomes
  `<map.parent_path()>/<map.stem()>-spawn.xml` instead of `MAP_NAME`-derived.
- `--session=` parses the JSON with `boost::json`; promote `boost-json` from the
  `http` feature to a top-level `vcpkg.json` dependency so session support does
  not depend on `HTTP=ON`.
- Ready file gains `status`, `token`, `message`, `mapName`, `otbVersion`,
  `protocol`; `startupErrorMessage` (`src/otserv.cpp:45`) writes the failure
  record.
- `--parent-pid=N`: a scheduler task exits the server when that PID is gone.
- `tools/run_legacy_profile.ps1` drops its backup/restore and config-templating
  entirely.

*Acceptance:* a 7.40 OTB + map load from outside `data/` with nothing copied;
a deliberately broken path produces `status:"error"` within a second; killing
the parent stops the server.

### Phase 2 — the session contract

`launch/session.schema.json` + `launch/README.md` documenting the schema, the
handshake, both RME shapes, and the token/`status` semantics. A tiny validator
(`tools/validate_session.py`) that the smoke test and RME can both call.

*Acceptance:* a hand-written session file starts the server through
`--session=` with no client involved.

### Phase 3 — client asset resolution

- `ResourceManager::addSearchPath(path, pushFront = false, mountPoint = "")` →
  pass the mountpoint through to `PHYSFS_mount`; rebind in
  `luafunctions.cpp`.
- `things.lua`: the resolution chain above, with the external branch mounting at
  `/session/things/` and `/session/sounds/`, and `setFileName` reused for odd
  basenames (`things.lua:6`, `:95`).
- Asset-version resolution: explicit → folder-name digits → error. Remove the
  silent protocol-version fallback (`things.lua:53`).
- Session-switch unmount bookkeeping.

*Acceptance:* a folder outside the client tree renders 7.40 natively; with no
session, startup is bit-identical to today (verify `otclient.log` lines).

### Phase 4 — managed child process

Add to `Platform`: `startProcess(exe, args, workDir) -> id`,
`isProcessRunning(id)`, `terminateProcess(id)`, `getProcessId()`, and
`pickFile(title, filter)`.

- Win32: `CreateProcessW` plus a job object with
  `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`, so the server cannot outlive the client;
  `GetOpenFileNameW` for the picker.
- Unix: `fork`/`exec` + `waitpid`; picker returns empty.
- Browser/Android: stubs returning false.
- Keep the existing `spawnProcess` untouched for compatibility.

*Acceptance:* killing the client from Task Manager leaves no `tfs.exe`; Browse
returns a path on Windows and degrades to text entry elsewhere.

### Phase 5 — main menu

New module `client_localserver` (do not grow the 1127-line `entergame.lua`),
loaded like `client_serverlist`, implementing the three windows above.

- Sessions stored as individual JSON files under the user write dir
  (`otclient/sessions/*.json`), so RME can drop one in.
- Validation pass before launch: paths exist, ports free, executable present.
- Launch sequence: mount assets → `startProcess` → progress box → ready token →
  fill host/port/protocol → `EnterGame.doLogin()` → auto-select character.
- Teardown on `onGameEnd` and on client exit.
- `--session=<path>` runs the same code path headlessly, superseding most of
  `otclient_autologin.lua`'s ad-hoc flag parsing.
- Retire the `/data/things/` enumeration that populates the protocol combo box
  (`entergame.lua:211`) for session launches; it stays for manual logins.

*Acceptance:* a session created in the UI launches server and client and reaches
the game world with one click; deleting its map file produces a dialog error,
not a hang.

### Phase 6 — tests and docs

- `tools/session_smoke_test.py`: build a session from
  `game_client/test_clients/Tibia740`, launch, assert ready token, HTTP login,
  five characters, loopback-only listeners, and teardown-on-parent-exit.
- Extend `.github/workflows/offline.yml` with a `--session=` job (server-side
  only, headless).
- Rewrite `README-OFFLINE.md` and `GAME_CLIENT_INVENTORY.md` for the new layout
  and the session flow; `launch/README.md` is the RME-facing contract.

*Acceptance:* CI green; the legacy profile matrix (740/800/860/1098) passes
through sessions instead of file copying.

## Risks

| Risk | Mitigation |
| --- | --- |
| Phase 0 breaks CI broadly | Move-only commit first, then a path-fix commit; run all workflows before merging |
| Wrong `assetVersion` for an external DAT renders garbage | No inference; explicit or folder-name digits, else hard error |
| Stale ready file read as live | Nonce token per launch; mismatch is ignored |
| Server survives client crash | Job object on Windows plus `--parent-pid` everywhere |
| Legacy OTB with 13.10 `items.xml` misbehaves | `--items-xml` override; document that map rendering is the verified target |
| Port collisions between sessions | Validate before launch; per-session port block |
| Vendored client diverges from upstream | Keep changes additive (default args, new module); no framework sandbox changes |
| `boost-json` promoted to a top-level dep | It is already pulled in by the default `http` feature; verify the `HTTP=OFF` build |

## Non-goals

- Cross-version item-ID mapping, or pairing a legacy client with the 13.10
  `items.otb`.
- Changing the server protocol away from 1310/1311.
- A full legacy datapack for monsters/NPCs; the datapack stays 13.10 and old
  maps may log outfit/loot mismatches.
- Running the client and server in one process.
- Committing proprietary DAT/SPR/OTB/map assets.
- Remote or multi-user hosting. Sessions are loopback, single-user, offline.

## Commands (after this plan lands)

```powershell
# Headless, driven entirely by a session file (what RME calls)
game_client\otclient.exe --session=C:\sessions\tibia-740.json

# Server alone, same session
game_server\build\RelWithDebInfo\tfs.exe --offline --session=C:\sessions\tibia-740.json `
  --ready-file=ready.json --ready-token=abc123

# Server alone, explicit paths
game_server\build\RelWithDebInfo\tfs.exe --offline `
  --items-otb=E:\clients\Tibia740\items.otb `
  --map-file=E:\clients\Tibia740\Tibia74.otbm `
  --database=E:\sessions\tibia-740.sqlite

# Manual client launch, unchanged behaviour
game_client\otclient.exe --asset-version=740
```
