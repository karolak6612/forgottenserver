# Launch sessions

A **session** is one JSON file describing an offline test: which client assets
to render with, and which files the server should start from. It is the contract
between three programs:

- the OTClient session menu (`src_client/`),
- the server (`src_server/`),
- an external editor such as Remere's Map Editor Redux.

Schema: [`session.schema.json`](session.schema.json) · version `otlocal.session/1`

## Minimal session

```json
{
  "schema": "otlocal.session/1",
  "id": "tibia-740",
  "name": "Tibia 7.40 test",
  "client": {
    "dir": "E:/clients/Tibia740",
    "assetVersion": 740
  },
  "server": {
    "executable": "E:/Github/forgottenserver/src_server/build/RelWithDebInfo/tfs.exe",
    "itemsOtb": "E:/clients/Tibia740/items.otb",
    "map": "E:/clients/Tibia740/Tibia74.otbm"
  },
  "account": { "name": "1", "password": "1", "character": "Druid" }
}
```

**Almost everything is optional.** The only field a launching session really
needs is `server.executable`:

- omit a `server` path and the server loads its own `data/` file;
- omit the `client` paths and the client renders with the assets it already has
  installed under `data/things/<version>/`;
- omit `server.workDir` and the datapack root is found by searching upwards from
  the executable - a build puts `tfs.exe` in `build/<config>/`, two levels below
  the `data/` and `config.lua` the server needs, so its own directory is almost
  never the right working directory.

So this is a complete, valid session - the stock 13.10 stack, started and logged
into:

```json
{
  "schema": "otlocal.session/1",
  "id": "default",
  "server": { "executable": "E:/.../src_server/build/RelWithDebInfo/tfs.exe" }
}
```

## Path resolution

| In a session | Resolves to |
| --- | --- |
| `${CLIENT}/tfs_server/tfs.exe` | the folder holding the client executable |
| `${SERVER}/data/world/x.otbm` | the folder holding the server executable |
| `${SESSION}/assets` | the session file's own folder |
| `assets/Tibia.dat` | the session file's own folder |
| `E:/clients/Tibia740/...` | used verbatim |

A bare relative path resolves against the session file, so an editor can write
a session next to the files it refers to and the whole folder stays movable.

`${CLIENT}` is what makes a deployed tree portable: the client written by
`dev_tools/deploy.ps1` keeps its sessions beside its own executable, and its
default session names the bundled server as `${CLIENT}/tfs_server/tfs.exe`, so
no drive letter is ever stored and the tree can be copied anywhere.

## The two version axes

```text
protocol     = 1310 / 1311     always; the server speaks nothing else
assetVersion = 740 | 800 | 860 | 1098 | 1310 | ...   DAT attribute layout
```

A legacy session pairs a legacy `map` + `itemsOtb` + `dat` + `spr` from one
client version, while the wire protocol stays 1310. No cross-version item-ID
mapping happens anywhere.

When the session points at its own `dat`/`spr`, `assetVersion` is **never**
inferred from the protocol: the DAT carries no usable version marker, and
parsing a 7.4 DAT with the 13.10 layout yields garbage rather than an error. Set
it explicitly, or name the client folder so it ends in the version digits
(`Tibia740`, `clients/1098`).

With no client paths at all it defaults to the protocol instead of to whatever
`asset-version` the client was last left on - otherwise a session running the
server's own 13.10 datapack can end up drawn with 7.40 sprites.

## Handshake

```text
   launcher (client menu or editor)        server (tfs)
            |                                   |
   write session.json                           |
            |                                   |
   spawn:  tfs --offline                        |
           --session=<file>      ----------->   read the server section
           --ready-file=<file>                  apply the path overrides
           --ready-token=<nonce>                load otb / xml / map
           --parent-pid=<own pid>               |
            |                                   |
   poll the ready file           <-----------   write {"status":"ready", ...}
   check token == nonce                         or {"status":"error","message":...}
            |                                   |
   HTTP login on httpPort        ----------->   |
            |                                   |
   on exit: terminate the child  ----------->   (also self-exits if the parent dies)
```

### Ready file

Written atomically (temp file + rename), so a poller never reads a half-written
record. Schema `otlocal.ready/1`:

```json
{
  "schema": "otlocal.ready/1",
  "status": "ready",
  "pid": 18244,
  "token": "4f1c9a...",
  "gamePort": 7172,
  "statusPort": 7171,
  "httpPort": 8080,
  "protocol": { "min": 1310, "max": 1311, "version": "13.10" },
  "map": "E:/clients/Tibia740/Tibia74.otbm",
  "mapName": "Tibia74",
  "itemsOtb": { "path": "E:/clients/Tibia740/items.otb", "major": 3, "minor": 8, "build": 1 },
  "session": "E:/sessions/tibia-740.json",
  "sessionName": "Tibia 7.40 test"
}
```

On a failed startup the same file is written with `"status": "error"` and a
`"message"`. **Always check `status`** — that is what turns a bad path into an
immediate error instead of a three-minute timeout.

**Always check `token`** too. A ready file left behind by a previous run is
otherwise indistinguishable from a live one; generate a fresh nonce per launch
and ignore any record whose token does not match.

## Server flags

A session file is a convenience, not a requirement — every override has a flag:

```text
--session=<file.json>    read the server section of a session
--ready-file=<file>      where to write the ready record
--ready-token=<nonce>    echoed back in that record
--parent-pid=<pid>       shut down once that process exits
--items-otb=<file>       instead of data/items/items.otb
--items-xml=<file>       instead of data/items/items.xml
--map-file=<file.otbm>   instead of data/world/<mapName>.otbm
--spawn-file=<file>      instead of the spawn file named by the map
--house-file=<file>      instead of the house file named by the map
--database=<file>        SQLite database file
```

Later arguments win, so `--session=s.json --map-file=other.otbm` loads the
session and then replaces its map.

Spawn and house files normally need no flag: when the OTBM header names them
they are resolved next to the map. The flags exist for maps whose header is
silent, and they take precedence over the header when set.

## For an editor ("Test in server")

Two supported shapes:

**1. The client owns the server** — the simple one.

```text
write session.json with launch.manageServer = true
run: otclient.exe --session=<file>
```

The client mounts the assets, starts the server, waits for the ready token, logs
in, and terminates the server when it exits. The editor needs to know nothing
about ports or the ready protocol.

**2. The editor owns the server** — for keeping a map loaded across client
restarts.

```text
write session.json with launch.manageServer = false, launch.readyFile and launch.readyToken set
run: tfs --offline --session=<file> --ready-file=<that path> --ready-token=<nonce> --parent-pid=<editor pid>
wait for status == "ready" and a matching token
run: otclient.exe --session=<file>
```

`launch.readyToken` is the nonce the editor passed with `--ready-token`: the
client waits for a ready record that echoes it, exactly like a server it started
itself.

In both shapes the editor writes exactly one file and never has to template a
`config.lua` or copy anything into the server's `data/`.

### Editor link

A server started in shape 2 also takes requests from the editor on its HTTP
port (`httpPort` in the ready record), as JSON `POST /` bodies with a `type`.
Every request carries `"token": "<the ready token>"`; the server answers only in
offline mode and only when it was started with a ready token. Errors come back
like the login API's, as `errorCode` / `errorMessage`.

```text
{"type": "editor_start_position", "token": "...", "position": [x, y, z]}
    The next character to log in appears there instead of at its saved
    position. Consumed by that one login.

{"type": "editor_map_patch", "token": "...", "positions": [[x, y, z], ...], "otbm": "<base64>"}
    otbm is an OTBM tree (identifier, root header, map data, tile areas) with
    the new state of changed tiles. Every listed position loses its map items;
    a position with a tile in the tree gets that tile's items and zone flags,
    one without stays empty. Creatures stay where they are, and players in view
    get the tile again. Answers {"replaced": n, "cleared": n, "keptItems": n},
    plus "error" (HTTP 422) when the tree or a tile cannot be read. A tree
    that cannot be read changes nothing; a single tile that cannot be read is
    left empty, and every other listed tile is applied.
    Items that refuse removal (a depot locker, a bed in a house) stay and are
    not added a second time; keptItems counts them.
```

House membership of an existing tile is not changed by a patch, and spawns,
houses, towns and waypoints are not patched: restart the session for those.
The HTTP parser takes bodies up to 1 MiB, so a large change goes in several
patches.

## Validating

```powershell
python dev_tools\validate_session.py launch\examples\tibia-740.json
```

Checks the schema version, the required client fields, that `assetVersion` is
determinable, and that every referenced path exists. Use it from an editor
before launching, or in CI.
