#!/usr/bin/env python3
"""Run session_assets_test.lua against the client's own Lua modules.

Switching from one session to another has to load that session's dat/spr, and
the loader is Lua, so the sequence is testable without building or starting the
client: session_assets_test.lua stubs the loaders and drives the real
game_things module. This only locates a luajit (the one vcpkg already built for
the client) and reports it.
"""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODULES = ROOT / "src_client" / "modules"
SCRIPT = Path(__file__).with_suffix(".lua")


def find_luajit() -> Path | None:
    for candidate in sorted((ROOT / "build").glob("*/vcpkg_installed/*/tools/luajit/luajit*")):
        if candidate.is_file():
            return candidate
    return None


def main() -> int:
    luajit = find_luajit()
    if luajit is None:
        print("luajit not found under build/*/vcpkg_installed - build the client first", file=sys.stderr)
        return 77  # ctest's "skipped" convention

    result = subprocess.run([str(luajit), str(SCRIPT), MODULES.as_posix()])
    if result.returncode != 0:
        print("session assets test failed", file=sys.stderr)
        return result.returncode

    print("session assets test passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
