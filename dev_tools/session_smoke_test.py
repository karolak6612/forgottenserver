#!/usr/game/env python3
"""Launch the server from a session file and verify the launch contract.

Checks, in order:

  1. the server starts from the session's own items.otb / map, with nothing
     copied into src_server/data,
  2. it reports readiness through the ready file, with the token echoed back,
  3. the HTTP login works and lists the seeded characters,
  4. every listener is loopback-only,
  5. the server stops by itself when its launcher goes away (--parent-pid).

With --with-client it also runs the client against the same session and asserts
that it reached the game world. That half needs a desktop session the client can
render in, so it is off by default.

    python dev_tools/session_smoke_test.py                       # built-in 7.40 session
    python dev_tools/session_smoke_test.py --session my.json     # your own
    python dev_tools/session_smoke_test.py --with-client
"""

from __future__ import annotations

import argparse
import json
import os
import secrets
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCHEMA = "otlocal.session/1"

# Prefer the portable tree from dev_tools/deploy.ps1 - that is what ships, so that
# is what should be tested. Fall back to the source trees when it is absent.
DIST = ROOT / "game"
DIST_SERVER = DIST / "tfs_server"
SERVER = DIST_SERVER if (DIST_SERVER / "data").is_dir() else ROOT / "src_server"
CLIENT = DIST if (DIST / "init.lua").is_file() else ROOT / "src_client"


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def tail(path: Path, lines: int = 60) -> str:
    try:
        return "\n".join(path.read_text(encoding="utf-8", errors="replace").splitlines()[-lines:])
    except OSError:
        return "<no log>"


def default_session(work: Path) -> Path:
    """A 7.40 session built from the checked-in test client folder."""
    # Local test assets are never deployed, so they come from the source tree.
    assets = ROOT / "src_client" / "test_clients" / "Tibia740"
    missing = [
        str(path)
        for path in (assets / "Tibia.dat", assets / "Tibia.spr", assets / "items.otb", assets / "Tibia74.otbm")
        if not path.is_file()
    ]
    if missing:
        raise SystemExit(
            "the built-in 7.40 session needs the local test client assets; missing:\n  "
            + "\n  ".join(missing)
        )

    executable = next((candidate for candidate in (
        SERVER / "tfs.exe", SERVER / "tfs",
        SERVER / "game" / "tfs.exe", SERVER / "game" / "tfs",
    ) if candidate.is_file()), None)
    if executable is None:
        raise SystemExit(f"server executable not found under {SERVER}; run dev_tools/deploy.ps1 first")

    session = {
        "schema": SCHEMA,
        "id": "smoke-740",
        "name": "Session smoke test (7.40)",
        "protocol": 1310,
        "client": {"dir": assets.as_posix(), "assetVersion": 740},
        "server": {
            "executable": executable.as_posix(),
            "workDir": SERVER.as_posix(),
            "itemsOtb": (assets / "items.otb").as_posix(),
            "map": (assets / "Tibia74.otbm").as_posix(),
            "database": (work / "smoke-740.sqlite").as_posix(),
            "ports": {"game": free_port(), "status": free_port(), "http": free_port()},
        },
        "account": {"name": "1", "password": "1", "character": "Druid"},
        "launch": {"manageServer": True, "autoLogin": True, "readyTimeoutMs": 240000},
    }

    path = work / "session.json"
    path.write_text(json.dumps(session, indent=2), encoding="utf-8")
    return path


def read_session(path: Path) -> dict:
    session = json.loads(path.read_text(encoding="utf-8"))
    if session.get("schema") != SCHEMA:
        raise SystemExit(f"unsupported session schema {session.get('schema')!r}; expected {SCHEMA!r}")
    return session


def wait_for_ready(path: Path, token: str, process: subprocess.Popen, timeout: float, log: Path) -> dict:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.is_file():
            try:
                record = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                record = None

            # A record from an earlier run must not be mistaken for this one.
            if record and record.get("token") == token:
                if record.get("status") == "error":
                    raise RuntimeError(f"server reported a startup failure: {record.get('message')}")
                if record.get("status") == "ready":
                    return record

        if process.poll() is not None:
            raise RuntimeError(f"server exited with code {process.returncode}\n{tail(log)}")
        time.sleep(0.25)

    raise TimeoutError(f"server did not become ready within {timeout:.0f}s\n{tail(log)}")


def post_login(port: int) -> dict:
    body = json.dumps({"type": "login", "email": "1", "password": "1"}).encode()
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/",
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=15) as response:
        return json.loads(response.read().decode())


def require_loopback_only(ports: list[int]) -> None:
    """A non-loopback bind would expose an offline test server to the network."""
    for port in ports:
        with socket.create_connection(("127.0.0.1", port), timeout=5):
            pass

        probe = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        probe.settimeout(1.0)
        try:
            address = socket.gethostbyname(socket.gethostname())
        except OSError:
            probe.close()
            continue

        if address.startswith("127."):
            probe.close()
            continue

        try:
            probe.connect((address, port))
        except OSError:
            pass
        else:
            probe.close()
            raise RuntimeError(f"port {port} accepted a connection on {address}; expected loopback only")
        probe.close()


def run_client(session_path: Path, work: Path, timeout: float) -> dict:
    client = next((candidate for candidate in (
        CLIENT / ("otclient.exe" if os.name == "nt" else "otclient"),
        CLIENT / "game" / ("otclient.exe" if os.name == "nt" else "otclient"),
    ) if candidate.is_file()), None)
    if client is None:
        raise SystemExit(f"client executable not found under {CLIENT}; run dev_tools/deploy.ps1 first")

    result = work / "client-result.json"
    log = work / "client.log"

    with log.open("wb") as handle:
        process = subprocess.Popen(
            [
                str(client),
                f"--session={session_path}",
                f"--session-result={result}",
                "--exit-after-login",
            ],
            cwd=str(CLIENT),
            stdout=handle,
            stderr=subprocess.STDOUT,
        )

    try:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if result.is_file():
                return json.loads(result.read_text(encoding="utf-8"))
            if process.poll() is not None:
                raise RuntimeError(f"client exited with code {process.returncode}\n{tail(CLIENT / 'otclient.log')}")
            time.sleep(0.5)
        raise TimeoutError(f"client did not log in within {timeout:.0f}s\n{tail(CLIENT / 'otclient.log')}")
    finally:
        if process.poll() is None:
            process.kill()
            process.wait(timeout=10)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--session", type=Path, help="session file to use (default: built-in 7.40 session)")
    parser.add_argument("--timeout", type=float, default=240.0, help="seconds to wait for the server")
    parser.add_argument("--client-timeout", type=float, default=300.0)
    parser.add_argument("--with-client", action="store_true", help="also launch the client and assert it got in-game")
    parser.add_argument("--keep", action="store_true", help="keep the temporary files")
    args = parser.parse_args()

    work = Path(tempfile.mkdtemp(prefix="otlocal-smoke-"))
    session_path = args.session.resolve() if args.session else default_session(work)
    session = read_session(session_path)

    server = session.get("server", {})
    executable = Path(server["executable"])
    ports = server.get("ports", {})
    http_port = int(ports.get("http", 8080))

    ready_file = work / "ready.json"
    log = work / "server.log"
    token = secrets.token_hex(8)

    arguments = [
        str(executable),
        "--offline",
        f"--session={session_path}",
        f"--ready-file={ready_file}",
        f"--ready-token={token}",
        f"--parent-pid={os.getpid()}",
    ]

    print(f"session: {session_path}")
    print(f"server:  {executable}")

    with log.open("wb") as handle:
        process = subprocess.Popen(
            arguments,
            cwd=server.get("workDir") or str(SERVER),
            stdout=handle,
            stderr=subprocess.STDOUT,
        )

    failures: list[str] = []
    try:
        record = wait_for_ready(ready_file, token, process, args.timeout, log)
        print(f"ready:   port {record['httpPort']}, map {record.get('map')}")

        otb = record.get("itemsOtb", {})
        if server.get("itemsOtb") and Path(otb.get("path", "")) != Path(server["itemsOtb"]):
            failures.append(f"server loaded {otb.get('path')}, expected {server['itemsOtb']}")
        if server.get("map") and Path(record.get("map", "")) != Path(server["map"]):
            failures.append(f"server loaded map {record.get('map')}, expected {server['map']}")

        response = post_login(int(record["httpPort"]))
        characters = [entry["name"] for entry in response["playdata"]["characters"]]
        print(f"login:   {len(characters)} characters ({', '.join(characters)})")
        if "Sorcerer" not in characters or "Gamemaster" not in characters:
            failures.append(f"unexpected character list: {characters}")

        require_loopback_only([int(record["gamePort"]), int(record["statusPort"]), int(record["httpPort"])])
        print("network: loopback only")

        if args.with_client:
            # The client starts its own server from the same session, so this
            # one has to be out of the way first.
            process.kill()
            process.wait(timeout=10)

            result = run_client(session_path, work, args.client_timeout)
            print(f"client:  online as {result.get('character')} (assets {result.get('assetVersion')})")
            if not result.get("online"):
                failures.append(f"client did not get in-game: {result.get('error')}")
            if session.get("account", {}).get("character") and result.get("character") != session["account"]["character"]:
                failures.append(
                    f"client logged in as {result.get('character')}, expected {session['account']['character']}"
                )
    except Exception as error:  # noqa: BLE001 - reported as a test failure
        failures.append(str(error))
    finally:
        if process.poll() is None:
            process.kill()
            process.wait(timeout=10)

    # The watchdog cannot be checked against our own PID, so prove it separately:
    # a server told to watch a PID that is already gone must exit on its own.
    if not failures:
        dead_pid_log = work / "server-orphan.log"
        with dead_pid_log.open("wb") as handle:
            orphan = subprocess.Popen(
                [
                    str(executable),
                    "--offline",
                    f"--session={session_path}",
                    f"--ready-file={work / 'orphan-ready.json'}",
                    "--ready-token=orphan",
                    "--parent-pid=999999999",
                ],
                cwd=server.get("workDir") or str(SERVER),
                stdout=handle,
                stderr=subprocess.STDOUT,
            )
        try:
            orphan.wait(timeout=args.timeout)
            print("watchdog: server exited on its own with no launcher")
        except subprocess.TimeoutExpired:
            failures.append("server kept running with --parent-pid pointing at a dead process")
            orphan.kill()
            orphan.wait(timeout=10)

    if not args.keep:
        for path in sorted(work.rglob("*"), reverse=True):
            try:
                path.unlink()
            except OSError:
                pass
        try:
            work.rmdir()
        except OSError:
            pass
    else:
        print(f"kept:    {work}")

    if failures:
        print()
        for failure in failures:
            print(f"FAIL: {failure}")
        return 1

    print("\nsession smoke test passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
