# Vendored OTClient

This directory is a source snapshot of OTClient Redemption, vendored into the
Forgotten Server repository so client and server changes share one Git history.

- Upstream: <https://github.com/opentibiabr/otclient>
- Upstream ref: `main`
- Upstream commit: `1fcea26f23ef1d1857103ef446c0190955523ca8`
- Upstream describe: `4.1-32-g1fcea26f`
- Imported: 2026-10-30
- License: MIT (see `LICENSE`)

The import contains the files tracked by the upstream repository at that
commit. The nested `.git` directory was removed; upstream history remains
available at the URL above.

## Local modifications

- `overlay-ports/openal-soft/005-fix-msvc-ranges.patch` — build-only fix for
  OpenAL Soft 1.25.2 with MSVC 14.52 (vcpkg issue #50596). The patch replaces a
  `std::ranges` pipeline with equivalent nested loops.

## Ignored paths

`game_client/.gitignore` continues to ignore build output, vcpkg trees, and
versioned runtime assets:

- `build/`
- `vcpkg_installed/`
- `bin/`
- `data/things/<version>/`
- `data/sounds/<version>/`

The client build is generated under `game_client/build/<preset>/`. With
`TOGGLE_BIN_FOLDER=OFF` (the default), the executable is emitted as
`game_client/otclient.exe`.

## Updating

To update, diff this tree against a newer upstream commit, re-apply the overlay
port patch if the upstream dependency still needs it, and commit the result as
a normal change in this repository. Do not restore a nested `.git` directory or
move the client assets outside `data/things/<version>/` and
`data/sounds/<version>/`.

## Local divergence from upstream

- `vcpkg.json`: the `angle` dependency (Windows) is removed. Nothing in the
  client consumes it - there is no `find_package(angle)` and no EGL/GLESv2
  linkage outside the Android block - and its port cannot install here:
  `vcpkg-get-python-packages` runs get-pip 24.2 under vcpkg's bundled Python
  3.15, whose `typing` module no longer has `no_type_check_decorator`, so the
  bootstrap aborts and takes every clean client dependency install with it.
- `src/CMakeLists.txt`: the executable is written to `bin/` instead of the
  source root, so the client tree holds no build output.
- `CMakePresets.json`: build trees live in the repository-level `build/`.
