#!/usr/bin/env python3
"""Generate legacy client-ID mappings for the OTClient 13.10 server.

The server sends 13.10 client IDs. Each legacy DAT has its own client-ID space.
This tool maps the 13.10 client IDs used by a map to the matching legacy client
IDs by item name, falling back to placeholders in the client.

Inputs:
  - 13.10 data/items/items.otb + items.xml
  - legacy test_clients/<version>/items.otb
  - optional 10.98 reference items.xml (used for 8.0/8.6/10.98 names)
  - an OTBM map

Outputs:
  - game_client/data/things/<version>/mapping.json
  - game_client/data/things/<version>/coverage.json
"""

from __future__ import annotations

import argparse
import json
import re
import struct
import sys
from pathlib import Path
from typing import Iterable

OTBM_ITEM = 6
ITEM_ATTR_SERVERID = 0x10
ITEM_ATTR_CLIENTID = 0x11
ITEM_ATTR_NAME = 0x12


def parse_otb(path: Path) -> list[dict]:
    data = path.read_bytes()

    def parse_node(index: int):
        if data[index] != 0xFE:
            raise ValueError(f"invalid OTB node at {index}")
        node_type = data[index + 1]
        index += 2
        props = bytearray()
        while index < len(data):
            value = data[index]
            if value == 0xFD:
                props.append(data[index + 1])
                index += 2
            elif value in (0xFE, 0xFF):
                break
            else:
                props.append(value)
                index += 1
        children = []
        while index < len(data) and data[index] == 0xFE:
            child, index = parse_node(index)
            children.append(child)
        if index < len(data) and data[index] == 0xFF:
            index += 1
        return (node_type, bytes(props), children), index

    root, _ = parse_node(4)
    result = []
    for node_type, props, _children in root[2]:
        server_id = client_id = 0
        name = ""
        offset = 4  # flags
        while offset + 3 <= len(props):
            attr = props[offset]
            length = struct.unpack_from("<H", props, offset + 1)[0]
            value = props[offset + 3 : offset + 3 + length]
            offset += 3 + length
            if attr == ITEM_ATTR_SERVERID and len(value) == 2:
                server_id = struct.unpack("<H", value)[0]
            elif attr == ITEM_ATTR_CLIENTID and len(value) == 2:
                client_id = struct.unpack("<H", value)[0]
            elif attr == ITEM_ATTR_NAME:
                name = value.decode("latin-1", errors="replace").strip()
        if client_id == 0:
            client_id = server_id
        if server_id:
            result.append({"type": node_type, "server": server_id, "client": client_id, "name": name})
    return result


def parse_items_xml(path: Path) -> dict[int, str]:
    import xml.etree.ElementTree as ET

    tree = ET.parse(path)
    names: dict[int, str] = {}
    for node in tree.getroot():
        name = (node.attrib.get("name") or "").strip()
        if not name:
            continue
        item_id = node.attrib.get("id")
        if item_id:
            names[int(item_id)] = name
            continue
        from_id = node.attrib.get("fromid")
        to_id = node.attrib.get("toid")
        if from_id and to_id:
            for current in range(int(from_id), int(to_id) + 1):
                names.setdefault(current, name)
    return names


def parse_map_items(path: Path) -> set[int]:
    data = path.read_bytes()
    items: set[int] = set()

    def parse_node(index: int) -> int:
        if data[index] != 0xFE:
            raise ValueError(f"invalid OTBM node at {index}")
        node_type = data[index + 1]
        index += 2
        props = bytearray()
        while index < len(data):
            value = data[index]
            if value == 0xFD:
                props.append(data[index + 1])
                index += 2
            elif value in (0xFE, 0xFF):
                break
            else:
                props.append(value)
                index += 1
        if node_type == OTBM_ITEM and len(props) >= 2:
            items.add(struct.unpack_from("<H", props, 0)[0])
        while index < len(data) and data[index] == 0xFE:
            index = parse_node(index)
        if index < len(data) and data[index] == 0xFF:
            index += 1
        return index

    index = 4
    while index < len(data) and data[index] == 0xFE:
        index = parse_node(index)
    return items


def normalize_name(name: str) -> str:
    name = name.strip().lower()
    name = re.sub(r"\s+", " ", name)
    name = re.sub(r"^(a|an|the)\s+", "", name)
    return name


def build_name_map(entries: Iterable[dict], names: dict[int, str]) -> dict[str, int]:
    result: dict[str, int] = {}
    for entry in entries:
        name = names.get(entry["server"]) or entry["name"]
        if not name:
            continue
        normalized = normalize_name(name)
        if normalized and normalized not in result:
            result[normalized] = entry["client"]
    return result


def generate_version(
    version: int,
    legacy_root: Path,
    map_client_ids: set[int],
    client13_names: dict[int, str],
    client13_server_names: dict[int, str],
    reference_names: dict[int, str],
    reference_entries: list[dict],
) -> tuple[dict, dict]:
    otb_path = legacy_root / f"Tibia{version}" / "items.otb"
    if not otb_path.exists():
        raise FileNotFoundError(otb_path)
    entries = parse_otb(otb_path)
    legacy_clients = {entry["client"] for entry in entries}
    legacy_name_map = build_name_map(entries, {})
    if version == 740:
        legacy_name_map = build_name_map(entries, {entry["server"]: entry["name"] for entry in entries})

    reference_name_map: dict[str, int] = {}
    if version in (800, 860, 1098) and reference_entries:
        reference_name_map = build_name_map(reference_entries, reference_names)

    items: dict[str, int] = {}
    mapped = identity = placeholder = 0
    for client_id in sorted(map_client_ids):
        name = client13_names.get(client_id)
        target = 0
        if version == 740:
            if name:
                target = legacy_name_map.get(normalize_name(name), 0)
        else:
            if name:
                candidate = reference_name_map.get(normalize_name(name), 0)
                if candidate in legacy_clients:
                    target = candidate
        if target:
            items[str(client_id)] = target
            mapped += 1
        elif client_id in legacy_clients:
            identity += 1
        else:
            placeholder += 1

    mapping = {
        "assetVersion": version,
        "protocolVersion": 1310,
        "items": items,
        "outfits": {},
        "effects": {},
        "missiles": {},
        "placeholderItem": 100,
        "placeholderOutfit": 136,
        "placeholderEffect": 1,
        "placeholderMissile": 1,
    }
    coverage = {
        "version": version,
        "mapClientIds": len(map_client_ids),
        "mappedByName": mapped,
        "identityValid": identity,
        "placeholder": placeholder,
        "mappingEntries": len(items),
    }
    return mapping, coverage


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--items-xml", type=Path, default=Path("data/items/items.xml"))
    parser.add_argument("--items-otb", type=Path, default=Path("data/items/items.otb"))
    parser.add_argument("--map", type=Path, default=Path("data/world/forgotten.otbm"))
    parser.add_argument("--legacy-root", type=Path, default=Path("game_client/test_clients"))
    parser.add_argument("--reference-items-xml", type=Path, default=None)
    parser.add_argument("--output-root", type=Path, default=Path("game_client/data/things"))
    parser.add_argument("--versions", default="740,800,860,1098")
    args = parser.parse_args()

    client13_entries = parse_otb(args.items_otb)
    client13_server_to_client = {entry["server"]: entry["client"] for entry in client13_entries}
    client13_server_names = parse_items_xml(args.items_xml)
    client13_client_names = {
        entry["client"]: client13_server_names.get(entry["server"], entry["name"])
        for entry in client13_entries
    }

    map_server_ids = parse_map_items(args.map)
    map_client_ids = {client13_server_to_client[sid] for sid in map_server_ids if sid in client13_server_to_client}

    reference_entries: list[dict] = []
    reference_names: dict[int, str] = {}
    if args.reference_items_xml:
        reference_entries = parse_otb(args.legacy_root / "Tibia1098" / "items.otb")
        reference_names = parse_items_xml(args.reference_items_xml)

    print(f"map server ids: {len(map_server_ids)}, 13.10 client ids: {len(map_client_ids)}")
    for version in (int(v) for v in args.versions.split(",") if v):
        mapping, coverage = generate_version(
            version,
            args.legacy_root,
            map_client_ids,
            client13_client_names,
            client13_server_names,
            reference_names,
            reference_entries,
        )
        destination = args.output_root / str(version)
        destination.mkdir(parents=True, exist_ok=True)
        (destination / "mapping.json").write_text(json.dumps(mapping, indent=2) + "\n", encoding="utf-8")
        (destination / "coverage.json").write_text(json.dumps(coverage, indent=2) + "\n", encoding="utf-8")
        print(
            f"{version}: mapped={coverage['mappedByName']} identity={coverage['identityValid']} "
            f"placeholder={coverage['placeholder']} entries={coverage['mappingEntries']}"
        )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as error:
        print(f"mapping generation failed: {error}", file=sys.stderr)
        sys.exit(1)
