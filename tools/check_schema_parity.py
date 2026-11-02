#!/usr/bin/env python3
"""Check that the MySQL and SQLite schemas describe the same tables/columns."""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SERVER = ROOT / "game_server"

TABLE_RE = re.compile(r"^\s*CREATE TABLE (?:IF NOT EXISTS )?`?([A-Za-z0-9_]+)`?\s*\(", re.IGNORECASE)
COLUMN_RE = re.compile(r"^\s*`([A-Za-z0-9_]+)`\s+")
KEY_PREFIXES = ("PRIMARY", "UNIQUE", "FOREIGN", "KEY", "CONSTRAINT")


def parse(path: Path) -> dict[str, set[str]]:
    tables: dict[str, set[str]] = {}
    current: str | None = None
    for line in path.read_text(encoding="utf-8").splitlines():
        if current is None:
            match = TABLE_RE.match(line)
            if match:
                current = match.group(1)
                tables[current] = set()
            continue

        if line.strip().startswith(")"):
            current = None
            continue

        match = COLUMN_RE.match(line)
        if match and not line.strip().upper().startswith(KEY_PREFIXES):
            tables[current].add(match.group(1))
    return tables


def db_version(path: Path) -> str | None:
    text = path.read_text(encoding="utf-8")
    match = re.search(r"`db_version`\s*,\s*'(\d+)'", text)
    return match.group(1) if match else None


def main() -> int:
    mysql = parse(SERVER / "schema.sql")
    sqlite = parse(SERVER / "schema_sqlite.sql")

    failed = False
    mysql_version = db_version(SERVER / "schema.sql")
    sqlite_version = db_version(SERVER / "schema_sqlite.sql")
    if mysql_version != sqlite_version:
        print(f"db_version mismatch: schema.sql={mysql_version}, schema_sqlite.sql={sqlite_version}")
        failed = True

    for name in sorted(set(mysql) - set(sqlite)):
        print(f"missing table in schema_sqlite.sql: {name}")
        failed = True
    for name in sorted(set(sqlite) - set(mysql)):
        print(f"extra table in schema_sqlite.sql: {name}")
        failed = True

    for name in sorted(set(mysql) & set(sqlite)):
        for column in sorted(mysql[name] - sqlite[name]):
            print(f"missing column: {name}.{column}")
            failed = True
        for column in sorted(sqlite[name] - mysql[name]):
            print(f"extra column: {name}.{column}")
            failed = True

    if failed:
        return 1

    print(f"schemas match: {len(mysql)} tables")
    return 0


if __name__ == "__main__":
    sys.exit(main())
