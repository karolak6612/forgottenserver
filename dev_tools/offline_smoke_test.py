#!/usr/game/env python3
"""Start the offline server, verify local login/listeners, and stop it."""

from __future__ import annotations

import argparse
import json
import os
import re
import signal
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def wait_for_ready(path: Path, process: subprocess.Popen, timeout: float, log_path: Path) -> dict:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.exists():
            return json.loads(path.read_text(encoding="utf-8"))
        if process.poll() is not None:
            raise RuntimeError(f"server exited with code {process.returncode}\n{tail(log_path)}")
        time.sleep(0.1)
    raise TimeoutError(f"server did not become ready within {timeout}s\n{tail(log_path)}")


def tail(path: Path, lines: int = 80) -> str:
    try:
        return "\n".join(path.read_text(encoding="utf-8", errors="replace").splitlines()[-lines:])
    except FileNotFoundError:
        return "<no server log>"


def post_login(port: int) -> dict:
    body = json.dumps({"type": "login", "email": "1", "password": "1"}).encode()
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/",
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=10) as response:
        return json.loads(response.read().decode())


def require_listener(port: int) -> None:
    with socket.create_connection(("127.0.0.1", port), timeout=2):
        pass


def stop_server(process: subprocess.Popen) -> None:
    if process.poll() is not None:
        return

    try:
        if os.name == "nt":
            process.send_signal(signal.CTRL_BREAK_EVENT)
        else:
            process.send_signal(signal.SIGINT)
        process.wait(timeout=15)
    except (OSError, subprocess.TimeoutExpired):
        process.kill()
        process.wait(timeout=5)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--tfs", required=True, type=Path)
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--timeout", type=float, default=120.0)
    args = parser.parse_args()

    tfs = args.tfs.resolve()
    source = args.source.resolve()
    if not tfs.is_file():
        raise FileNotFoundError(tfs)

    with tempfile.TemporaryDirectory(prefix="tfs-offline-smoke-") as temp:
        temp_path = Path(temp)
        config_path = temp_path / "config.lua"
        ready_path = temp_path / "ready.json"
        pid_path = temp_path / "server.pid"
        log_path = temp_path / "server.log"
        database_path = temp_path / "offline.sqlite"

        config = (source / "config.lua.dist").read_text(encoding="utf-8")
        config = re.sub(
            r"(?m)^sqliteDatabase\s*=.*$",
            f'sqliteDatabase = "{database_path.as_posix()}"',
            config,
            count=1,
        )
        config = re.sub(r"(?m)^offlineMode\s*=.*$", "offlineMode = true", config, count=1)
        config_path.write_text(config, encoding="utf-8")

        game_port = free_port()
        status_port = free_port()
        http_port = free_port()

        command = [
            str(tfs),
            "--offline",
            f"--config={config_path}",
            f"--ready-file={ready_path}",
            f"--pid-file={pid_path}",
            f"--game-port={game_port}",
            f"--status-port={status_port}",
            f"--http-port={http_port}",
        ]

        creationflags = getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0) if os.name == "nt" else 0
        with log_path.open("w", encoding="utf-8") as log_file:
            process = subprocess.Popen(
                command,
                cwd=source,
                stdout=log_file,
                stderr=subprocess.STDOUT,
                creationflags=creationflags,
            )
            try:
                ready = wait_for_ready(ready_path, process, args.timeout, log_path)
                if ready["gamePort"] != game_port or ready["statusPort"] != status_port or ready["httpPort"] != http_port:
                    raise RuntimeError(f"ready file contains unexpected ports: {ready}")

                login = post_login(http_port)
                characters = login["playdata"]["characters"]
                names = {character["name"] for character in characters}
                if len(characters) != 5:
                    raise RuntimeError(f"expected five characters, got {len(characters)}: {names}")
                if not {"Sorcerer", "Druid", "Paladin", "Knight", "Gamemaster"} <= names:
                    raise RuntimeError(f"missing demo characters: {names}")

                for port in (game_port, status_port, http_port):
                    require_listener(port)

                if not pid_path.is_file():
                    raise RuntimeError("pid file was not written")

                if "Lua Script Error" in log_path.read_text(encoding="utf-8", errors="replace"):
                    raise RuntimeError("server logged a Lua script error")

                print(f"offline smoke test passed: http={http_port}, game={game_port}, status={status_port}")
            finally:
                stop_server(process)
                if process.returncode not in (None, 0):
                    print(tail(log_path), file=sys.stderr)

    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as error:
        print(f"offline smoke test failed: {error}", file=sys.stderr)
        sys.exit(1)
