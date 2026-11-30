#!/usr/bin/env python3
"""Validate a launch session file (see session/README.md).

Checks the schema version, the client asset fields, that the DAT layout version
is determinable, and that every path the session names actually exists. Prints
one line per problem and exits non-zero if any were found.

    python dev_tools/validate_session.py session.json
    python dev_tools/validate_session.py session.json --json   # resolved session
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

SCHEMA = "otlocal.session/1"

ROOT = Path(__file__).resolve().parent.parent
# ${CLIENT} points at the portable tree from dev_tools/deploy.ps1 when it exists,
# and at the source tree otherwise, so a session validates either way.
DIST = ROOT / "game"
CLIENT_SOURCE = ROOT / "src_client"

# Paths under "server" that must exist when named, and the flag each maps to.
SERVER_FILES = {
    "executable": "--",
    "itemsOtb": "--items-otb",
    "itemsXml": "--items-xml",
    "map": "--map-file",
    "spawns": "--spawn-file",
    "houses": "--house-file",
    "config": "--config",
}

DAT_SUFFIXES = (".dat",)
SPR_SUFFIXES = (".spr", ".cwm")


class Problems:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def error(self, message: str) -> None:
        self.errors.append(message)

    def warn(self, message: str) -> None:
        self.warnings.append(message)


def client_anchor() -> Path:
    return DIST if (DIST / "otclient.exe").is_file() else CLIENT_SOURCE


def resolve(base: Path, value: str, server: Path | None = None) -> Path:
    """Expand a session path.

    ${CLIENT}, ${SERVER} and ${SESSION} keep a session free of drive letters, so
    a deployed tree stays movable. A bare relative path resolves against the
    session file, which is what an external editor writing one expects.
    """
    text = value.replace("${CLIENT}", client_anchor().as_posix())
    text = text.replace("${SESSION}", base.as_posix())
    if server is not None:
        text = text.replace("${SERVER}", server.as_posix())

    path = Path(text)
    if not path.is_absolute():
        path = base / path
    # Collapse ".." without requiring the file to exist yet.
    return Path(os.path.normpath(path))


def pick_asset(folder: Path, suffixes: tuple[str, ...], problems: Problems) -> Path | None:
    """Prefer Tibia.<ext>; otherwise accept exactly one candidate."""
    for suffix in suffixes:
        preferred = folder / f"Tibia{suffix}"
        if preferred.is_file():
            return preferred

    candidates = sorted(p for p in folder.iterdir() if p.suffix.lower() in suffixes)
    if not candidates:
        problems.error(f"no {'/'.join(suffixes)} file in client dir: {folder}")
        return None
    if len(candidates) > 1:
        names = ", ".join(p.name for p in candidates)
        problems.error(f"ambiguous {'/'.join(suffixes)} in {folder}; name one explicitly ({names})")
        return None
    return candidates[0]


def find_server_root(executable: Path) -> Path | None:
    """The datapack root is above the executable, not beside it."""
    markers = ("config.lua", "config.lua.dist", "data/XML/vocations.xml")
    directory = executable.parent
    for _ in range(5):
        if any((directory / marker).is_file() for marker in markers):
            return directory
        if directory.parent == directory:
            break
        directory = directory.parent
    return None


def version_from_name(folder: Path) -> int | None:
    match = re.search(r"(\d{3,4})$", folder.name)
    return int(match.group(1)) if match else None


def validate(path: Path, problems: Problems) -> dict:
    try:
        session = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        problems.error(f"session file not found: {path}")
        return {}
    except json.JSONDecodeError as exc:
        problems.error(f"{path} is not valid JSON: {exc}")
        return {}

    if not isinstance(session, dict):
        problems.error(f"{path} must contain a JSON object")
        return {}

    if session.get("schema") != SCHEMA:
        problems.error(f"unsupported schema {session.get('schema')!r}; expected {SCHEMA!r}")
        return {}

    base = path.resolve().parent
    resolved: dict = {"session": str(path.resolve()), "name": session.get("name")}

    # --- client ---
    # The whole section is optional; omitting it means "use the installed packs".
    client = session.get("client")
    if client is None:
        client = {}
    elif not isinstance(client, dict):
        problems.error("\"client\" must be an object")
        client = {}

    dat = client.get("dat")
    spr = client.get("spr")
    folder = client.get("dir")

    dat_path = resolve(base, dat) if dat else None
    spr_path = resolve(base, spr) if spr else None
    dir_path = resolve(base, folder) if folder else None

    if dir_path is not None and not dir_path.is_dir():
        problems.error(f"client dir not found: {dir_path}")
    elif dir_path is not None:
        if dat_path is None:
            dat_path = pick_asset(dir_path, DAT_SUFFIXES, problems)
        if spr_path is None:
            spr_path = pick_asset(dir_path, SPR_SUFFIXES, problems)

    # Client paths are optional: with none set the client renders with the packs
    # it already has installed under data/things/<version>/.
    uses_external_assets = any((folder, dat, spr))

    if uses_external_assets:
        if dat_path is None or spr_path is None:
            problems.error("client needs either \"dir\", or both \"dat\" and \"spr\"")
        else:
            for label, candidate in (("dat", dat_path), ("spr", spr_path)):
                if not candidate.is_file():
                    problems.error(f"client {label} not found: {candidate}")

    asset_version = client.get("assetVersion")
    if not asset_version and dir_path is not None:
        asset_version = version_from_name(dir_path)
        if asset_version:
            problems.warn(f"assetVersion not set; using {asset_version} from the folder name")

    if uses_external_assets and not asset_version:
        problems.error(
            "assetVersion is required with client paths: it selects the DAT attribute layout"
            " and cannot be inferred"
        )
    elif not uses_external_assets:
        asset_version = asset_version or session.get("protocol", 1310)
        problems.warn(f"no client paths set; the installed {asset_version} assets will be used")

    resolved["client"] = {
        "dat": str(dat_path) if dat_path else None,
        "spr": str(spr_path) if spr_path else None,
        "assetVersion": asset_version,
    }

    protocol = session.get("protocol", 1310)
    if protocol not in (1310, 1311):
        problems.error(f"protocol {protocol} is not supported by this server (1310 or 1311)")
    resolved["protocol"] = protocol

    # --- server ---
    server = session.get("server") or {}
    if not isinstance(server, dict):
        problems.error("\"server\" must be an object")
        server = {}

    resolved_server: dict = {}

    executable_path = resolve(base, server["executable"]) if server.get("executable") else None
    server_anchor = executable_path.parent if executable_path else None

    manage = (session.get("launch") or {}).get("manageServer", True)
    if manage and not server.get("executable"):
        problems.error("server.executable is required when launch.manageServer is true")

    # The server resolves data/, config.lua and key.pem against its working
    # directory, which is not where a build leaves the executable.
    if manage and server.get("executable"):
        work_dir = resolve(base, server["workDir"], server_anchor) if server.get("workDir")             else find_server_root(executable_path)
        if work_dir is None:
            problems.error(
                "could not find the server datapack (data/, config.lua) above"
                f" {executable_path} - set server.workDir"
            )
        elif not work_dir.is_dir():
            problems.error(f"server.workDir not found: {work_dir}")
        else:
            resolved_server["workDir"] = str(work_dir)

    for key in SERVER_FILES:
        value = server.get(key)
        if not value:
            continue
        candidate = resolve(base, value, server_anchor)
        if not candidate.exists():
            problems.error(f"server.{key} not found: {candidate}")
        resolved_server[key] = str(candidate)

    ports = (server.get("ports") or {})
    used: dict[int, str] = {}
    for key, default in (("game", 7172), ("status", 7171), ("http", 8080)):
        port = ports.get(key, default)
        if not isinstance(port, int) or not 1 <= port <= 65535:
            problems.error(f"server.ports.{key} is not a valid port: {port!r}")
            continue
        if port in used:
            problems.error(f"server.ports.{key} collides with {used[port]} on port {port}")
        used[port] = key
        resolved_server[f"port_{key}"] = port

    if not manage and not (session.get("launch") or {}).get("readyFile"):
        problems.error("launch.readyFile is required when launch.manageServer is false")
    if not manage and not (session.get("launch") or {}).get("readyToken"):
        problems.error("launch.readyToken is required when launch.manageServer is false")

    resolved["server"] = resolved_server
    return resolved


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("session", type=Path)
    parser.add_argument("--json", action="store_true", help="print the resolved session as JSON")
    args = parser.parse_args()

    problems = Problems()
    resolved = validate(args.session, problems)

    for warning in problems.warnings:
        print(f"warning: {warning}")
    for error in problems.errors:
        print(f"error: {error}")

    if problems.errors:
        print(f"{args.session}: {len(problems.errors)} problem(s)")
        return 1

    if args.json:
        print(json.dumps(resolved, indent=2))
    else:
        print(f"{args.session}: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
